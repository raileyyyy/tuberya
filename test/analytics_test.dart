import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/analytics/incident_analytics.dart';
import 'package:tuberya/core/detection/household_time.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/services/local_monitoring_store.dart';

const _zone = HouseholdTimeZone.manila;

/// Local Manila wall time as an instant.
DateTime _local(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 10, day, hour, minute).subtract(_zone.utcOffset);

LeakAlert _incident(
  String id,
  DateTime at, {
  bool leak = false,
  DateTime? resolvedAt,
  bool simulated = false,
  AlertOrigin origin = AlertOrigin.device,
}) => LeakAlert(
  id: id,
  pipeSegmentId: 'segment-1',
  segmentLabel: 'Main Line',
  severity: leak ? 'leak_detected' : 'suspect',
  triggeredAt: at,
  status: resolvedAt == null ? 'active' : 'resolved',
  resolvedAt: resolvedAt,
  explanation: '',
  suggestedAction: '',
  origin: origin,
  source: simulated ? TelemetrySource.simulation : TelemetrySource.live,
);

void main() {
  final now = _local(29, 15); // 29 Oct, 15:00 Manila

  group('periods', () {
    test('Today starts at household midnight', () {
      final range = IncidentAnalytics.rangeFor(
        AnalyticsPeriod.today,
        now: now,
        zone: _zone,
      );
      expect(range.start, _local(29, 0));
      expect(range.contains(_local(28, 23, 59)), isFalse);
      expect(range.contains(_local(29, 0)), isTrue);
      expect(range.contains(now), isTrue);
    });

    test('7 Days covers seven calendar days including today', () {
      final range = IncidentAnalytics.rangeFor(
        AnalyticsPeriod.last7Days,
        now: now,
        zone: _zone,
      );
      expect(range.start, _local(23, 0));
    });

    test('a custom range covers whole local days and is clipped to now', () {
      final range = IncidentAnalytics.rangeFor(
        AnalyticsPeriod.custom,
        now: now,
        zone: _zone,
        customStart: DateTime(2026, 10, 10),
        customEnd: DateTime(2026, 10, 12),
      );
      expect(range.start, _local(10, 0));
      expect(range.end, _local(13, 0));
      final clipped = IncidentAnalytics.rangeFor(
        AnalyticsPeriod.custom,
        now: now,
        zone: _zone,
        customStart: DateTime(2026, 10, 28),
        customEnd: DateTime(2026, 10, 29),
      );
      expect(clipped.end.isAfter(now), isTrue);
      expect(clipped.end.difference(now), lessThan(const Duration(seconds: 1)));
    });
  });

  group('summary', () {
    final range = IncidentAnalytics.rangeFor(
      AnalyticsPeriod.last7Days,
      now: now,
      zone: _zone,
    );

    test(
      'counts, resolution rate and buckets come from the same incidents',
      () {
        final summary = IncidentAnalytics.summarize(
          incidents: [
            _incident(
              'a',
              _local(24, 9),
              leak: true,
              resolvedAt: _local(24, 11),
            ),
            _incident('b', _local(27, 2)),
            _incident('c', _local(29, 8), resolvedAt: _local(29, 9)),
            _incident('old', _local(20, 9)),
          ],
          range: range,
        );
        expect(summary.totalIncidents, 3);
        expect(summary.resolvedIncidents, 2);
        expect(summary.openIncidents, 1);
        expect(summary.leakIncidents, 1);
        expect(summary.resolutionRate, closeTo(2 / 3, 1e-9));
        expect(summary.buckets, hasLength(7));
        expect(summary.buckets.fold<int>(0, (s, b) => s + b.count), 3);
        expect(summary.previousPeriodIncidents, 1);
        expect(
          summary.averageResolution,
          const Duration(hours: 1, minutes: 30),
        );
      },
    );

    test('an empty period is reported as empty, not as 0 % resolved', () {
      final summary = IncidentAnalytics.summarize(
        incidents: const [],
        range: range,
      );
      expect(summary.isEmpty, isTrue);
      expect(summary.resolutionRate, isNull);
      expect(summary.buckets.every((b) => b.count == 0), isTrue);
    });

    test(
      'simulated incidents are excluded by default and counted as excluded',
      () {
        final incidents = [
          _incident('live', _local(28, 9)),
          _incident('sim', _local(28, 10), simulated: true),
        ];
        final live = IncidentAnalytics.summarize(
          incidents: incidents,
          range: range,
        );
        expect(live.totalIncidents, 1);
        expect(live.excludedSimulated, 1);
        final all = IncidentAnalytics.summarize(
          incidents: incidents,
          range: range,
          includeSimulated: true,
        );
        expect(all.totalIncidents, 2);
      },
    );

    test('the same record listed twice is counted once', () {
      final incident = _incident('dup', _local(28, 9));
      final summary = IncidentAnalytics.summarize(
        incidents: [incident, incident],
        range: range,
      );
      expect(summary.totalIncidents, 1);
    });

    test('server and device records with the same id stay distinct', () {
      final summary = IncidentAnalytics.summarize(
        incidents: [
          _incident('x', _local(28, 9)),
          _incident('x', _local(28, 9), origin: AlertOrigin.server),
        ],
        range: range,
      );
      expect(summary.totalIncidents, 2);
    });

    test('pressure trend uses stored hourly aggregates within the period', () {
      HourlyObservation hour(DateTime at, double psi) => HourlyObservation(at)
        ..frames = 10
        ..pressureSum = psi * 10
        ..pressureCount = 10;
      final summary = IncidentAnalytics.summarize(
        incidents: const [],
        range: IncidentAnalytics.rangeFor(
          AnalyticsPeriod.today,
          now: now,
          zone: _zone,
        ),
        observations: [
          hour(_local(28, 23), 40),
          hour(_local(29, 1), 60),
          hour(_local(29, 2), 62),
        ],
      );
      expect(summary.pressureTrend.map((p) => p.meanPsi), [60, 62]);
    });
  });
}
