/// A reporting period in the household's time zone. [end] is exclusive.
class AnalyticsRange {
  const AnalyticsRange({
    required this.start,
    required this.end,
    required this.label,
  });

  final DateTime start;
  final DateTime end;
  final String label;

  Duration get length => end.difference(start);

  bool contains(DateTime instant) =>
      !instant.isBefore(start) && instant.isBefore(end);

  /// The equally long period immediately before this one.
  AnalyticsRange get previous => AnalyticsRange(
    start: start.subtract(length),
    end: start,
    label: 'previous period',
  );
}

class AnalyticsBucket {
  const AnalyticsBucket({
    required this.start,
    required this.end,
    required this.count,
  });

  final DateTime start;
  final DateTime end;
  final int count;
}

class PressurePoint {
  const PressurePoint(this.at, this.meanPsi, this.frames);

  final DateTime at;
  final double meanPsi;
  final int frames;
}

/// Figures for the admin Analysis screen, all computed from the same
/// incident list and period.
class AnalyticsSummary {
  const AnalyticsSummary({
    required this.range,
    required this.totalIncidents,
    required this.resolvedIncidents,
    required this.openIncidents,
    required this.leakIncidents,
    required this.suspectIncidents,
    required this.previousPeriodIncidents,
    required this.buckets,
    required this.pressureTrend,
    required this.excludedSimulated,
    this.averageResolution,
  });

  final AnalyticsRange range;

  /// Incidents detected within the period.
  final int totalIncidents;

  /// Of those, how many are resolved now.
  final int resolvedIncidents;
  final int openIncidents;
  final int leakIncidents;
  final int suspectIncidents;

  /// Incidents detected in the equally long period before.
  final int previousPeriodIncidents;
  final List<AnalyticsBucket> buckets;

  /// Mean pressure of accepted frames recorded on this device.
  final List<PressurePoint> pressureTrend;

  /// Simulated incidents in the period that were left out.
  final int excludedSimulated;
  final Duration? averageResolution;

  bool get isEmpty => totalIncidents == 0;

  /// Null when there are no incidents, rather than a misleading 0 %.
  double? get resolutionRate =>
      totalIncidents == 0 ? null : resolvedIncidents / totalIncidents;

  int get changeFromPrevious => totalIncidents - previousPeriodIncidents;
}
