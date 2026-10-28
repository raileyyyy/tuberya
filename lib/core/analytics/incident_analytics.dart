import '../../models/analytics_summary.dart';
import '../../models/leak_alert.dart';
import '../../services/local_monitoring_store.dart';
import '../detection/household_time.dart';

enum AnalyticsPeriod { today, last7Days, last30Days, custom }

extension AnalyticsPeriodLabel on AnalyticsPeriod {
  String get label => switch (this) {
    AnalyticsPeriod.today => 'Today',
    AnalyticsPeriod.last7Days => '7 Days',
    AnalyticsPeriod.last30Days => '30 Days',
    AnalyticsPeriod.custom => 'Custom',
  };
}

/// Incident analytics from persisted records only: server alerts and
/// incidents stored on this device. Nothing is seeded or scaled.
class IncidentAnalytics {
  IncidentAnalytics._();

  /// The period as an exact range of instants. Day boundaries are household
  /// midnights. A custom range covers whole local days from [customStart]
  /// to [customEnd] inclusive, clipped to [now].
  static AnalyticsRange rangeFor(
    AnalyticsPeriod period, {
    required DateTime now,
    required HouseholdTimeZone zone,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final today = zone.startOfDay(now);
    final end = now.add(const Duration(milliseconds: 1));
    switch (period) {
      case AnalyticsPeriod.today:
        return AnalyticsRange(start: today, end: end, label: 'Today');
      case AnalyticsPeriod.last7Days:
        return AnalyticsRange(
          start: today.subtract(const Duration(days: 6)),
          end: end,
          label: 'Last 7 days',
        );
      case AnalyticsPeriod.last30Days:
        return AnalyticsRange(
          start: today.subtract(const Duration(days: 29)),
          end: end,
          label: 'Last 30 days',
        );
      case AnalyticsPeriod.custom:
        final first = customStart ?? now;
        final last = customEnd ?? first;
        final start = zone.startOfDate(first.year, first.month, first.day);
        var stop = zone
            .startOfDate(last.year, last.month, last.day)
            .add(const Duration(days: 1));
        if (stop.isAfter(end)) stop = end;
        return AnalyticsRange(
          start: start,
          end: stop.isAfter(start) ? stop : start.add(const Duration(days: 1)),
          label: 'Custom',
        );
    }
  }

  /// Bucket width for a range: 2 h up to a day, 4 h up to two days, a day
  /// up to 31 days, otherwise a week.
  static Duration bucketWidth(Duration span) {
    if (span <= const Duration(days: 1, minutes: 1)) {
      return const Duration(hours: 2);
    }
    if (span <= const Duration(days: 2, minutes: 1)) {
      return const Duration(hours: 4);
    }
    if (span <= const Duration(days: 31, minutes: 1)) {
      return const Duration(days: 1);
    }
    return const Duration(days: 7);
  }

  static AnalyticsSummary summarize({
    required Iterable<LeakAlert> incidents,
    required AnalyticsRange range,
    bool includeSimulated = false,
    Iterable<HourlyObservation> observations = const [],
  }) {
    final seen = <String>{};
    final unique = [
      for (final incident in incidents)
        if (seen.add(incident.key)) incident,
    ];
    final eligible = [
      for (final i in unique)
        if (includeSimulated || !i.isSimulated) i,
    ];
    final inRange = [
      for (final i in eligible)
        if (range.contains(i.triggeredAt)) i,
    ];
    final excluded = includeSimulated
        ? 0
        : unique
              .where((i) => i.isSimulated && range.contains(i.triggeredAt))
              .length;
    final previous = range.previous;

    final width = bucketWidth(range.length);
    final buckets = <AnalyticsBucket>[];
    for (
      var start = range.start;
      start.isBefore(range.end);
      start = start.add(width)
    ) {
      final end = start.add(width).isAfter(range.end)
          ? range.end
          : start.add(width);
      buckets.add(
        AnalyticsBucket(
          start: start,
          end: end,
          count: inRange
              .where(
                (i) =>
                    !i.triggeredAt.isBefore(start) &&
                    i.triggeredAt.isBefore(end),
              )
              .length,
        ),
      );
    }

    final resolveTimes = [
      for (final i in inRange)
        if (i.isResolved && i.resolvedAt != null)
          i.resolvedAt!.difference(i.triggeredAt),
    ];

    final pressure = <PressurePoint>[];
    final dayLevel = range.length > const Duration(days: 2, minutes: 1);
    final grouped = <DateTime, ({double sum, int count})>{};
    for (final o in observations) {
      if (!range.contains(o.hourStart) || o.pressureCount == 0) continue;
      final key = dayLevel
          ? DateTime.fromMillisecondsSinceEpoch(
              o.hourStart.millisecondsSinceEpoch -
                  (o.hourStart.millisecondsSinceEpoch -
                          range.start.millisecondsSinceEpoch) %
                      const Duration(days: 1).inMilliseconds,
            )
          : o.hourStart;
      final current = grouped[key] ?? (sum: 0.0, count: 0);
      grouped[key] = (
        sum: current.sum + o.pressureSum,
        count: current.count + o.pressureCount,
      );
    }
    final keys = grouped.keys.toList()..sort();
    for (final key in keys) {
      final value = grouped[key]!;
      pressure.add(PressurePoint(key, value.sum / value.count, value.count));
    }

    return AnalyticsSummary(
      range: range,
      totalIncidents: inRange.length,
      resolvedIncidents: inRange.where((i) => i.isResolved).length,
      openIncidents: inRange.where((i) => i.isActive).length,
      leakIncidents: inRange.where((i) => i.isLeakDetected).length,
      suspectIncidents: inRange.where((i) => !i.isLeakDetected).length,
      previousPeriodIncidents: eligible
          .where((i) => previous.contains(i.triggeredAt))
          .length,
      buckets: buckets,
      pressureTrend: pressure,
      excludedSimulated: excluded,
      averageResolution: resolveTimes.isEmpty
          ? null
          : resolveTimes.reduce((a, b) => a + b) ~/ resolveTimes.length,
    );
  }
}
