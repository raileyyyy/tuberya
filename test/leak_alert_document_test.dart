import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/models/leak_alert.dart';

import 'support/alert_fixture.dart';

void main() {
  group('LeakAlert.fromDocument', () {
    test('reads the document the Cloud Function writes', () {
      final alert = LeakAlert.fromDocument('a1', functionAlertFixture())!;

      expect(alert.id, 'a1');
      expect(alert.severity, 'leak_detected');
      expect(alert.isLeakDetected, isTrue);
      expect(alert.isActive, isTrue);
      expect(alert.pipeSegmentId, 'segment-1');
      expect(alert.segmentLabel, 'Main Line (Sensor A - Sensor B)');
      expect(
        alert.triggeredAt,
        DateTime.fromMillisecondsSinceEpoch(1792692000000),
      );
      expect(alert.explanation, startsWith('Leak-level readings'));
      expect(alert.suggestedAction, contains('Shut off the main valve'));
      expect(alert.createdBy, 'system');
      expect(alert.resolvedAt, isNull);
      expect(alert.tdoaLagMs, isNull);
    });

    test('reads Firestore timestamps', () {
      final resolvedAt = DateTime(2026, 10, 23, 8, 15);
      final alert = LeakAlert.fromDocument('a2', {
        ...alertRow(status: 'resolved'),
        'resolved_at': Timestamp.fromDate(resolvedAt),
        'resolved_by': 'admin-1',
      })!;

      expect(alert.triggeredAt, DateTime(2026, 10, 23, 2));
      expect(alert.isResolved, isTrue);
      expect(alert.resolvedAt, resolvedAt);
      expect(alert.resolvedBy, 'admin-1');
    });

    test('skips a document without a trigger time', () {
      expect(
        LeakAlert.fromDocument(
          'bad',
          {...functionAlertFixture()}..remove('triggered_at'),
        ),
        isNull,
      );
      expect(
        LeakAlert.fromDocument('bad', alertRow(triggeredAt: 'yesterday')),
        isNull,
      );
    });

    test('never overstates an unknown severity or hides an unknown status', () {
      final alert = LeakAlert.fromDocument(
        'odd',
        alertRow(severity: 'catastrophic', status: 'snoozed'),
      )!;
      expect(alert.severity, 'suspect');
      expect(alert.isActive, isTrue);
    });

    test('reads the sensor readings stored with the alert', () {
      final readings = LeakAlert.fromDocument(
        'a3',
        functionAlertFixture(),
      )!.readings!;

      expect(readings.flowInLpm, 6);
      expect(readings.flowOutLpm, 0);
      expect(readings.pressurePsi, 68);
      expect(readings.vibrationARms, 1.2);
      expect(readings.vibrationBRms, 0.3);
    });

    test('leaves readings null when none were stored', () {
      final missing = {...functionAlertFixture()}..remove('readings');
      expect(LeakAlert.fromDocument('a4', missing)!.readings, isNull);

      final partial = LeakAlert.fromDocument('a5', {
        ...functionAlertFixture(),
        'readings': {'flow_in_lpm': 3.5, 'pressure_psi': null},
      })!.readings!;
      expect(partial.flowInLpm, 3.5);
      expect(partial.pressurePsi, isNull);
    });
  });
}
