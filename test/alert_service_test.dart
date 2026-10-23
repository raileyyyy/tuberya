import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/services/alert_service.dart';

import 'support/alert_fixture.dart';

void main() {
  group('AlertService.fromDocuments', () {
    final older = alertRow(
      triggeredAt: Timestamp.fromDate(DateTime(2026, 10, 1)),
    );
    final newer = alertRow(
      triggeredAt: Timestamp.fromDate(DateTime(2026, 10, 20)),
      status: 'resolved',
    );
    final newest = alertRow(
      triggeredAt: Timestamp.fromDate(DateTime(2026, 10, 22)),
      severity: 'leak_detected',
    );
    final docs = [
      ('older', older),
      ('newest', newest),
      ('broken', <String, dynamic>{'severity': 'suspect'}),
      ('newer', newer),
    ];

    test('sorts newest first and skips malformed rows', () {
      expect(AlertService.fromDocuments(docs).map((a) => a.id), [
        'newest',
        'newer',
        'older',
      ]);
    });

    test('filters by status', () {
      expect(
        AlertService.fromDocuments(
          docs,
          status: LeakAlert.statusActive,
        ).map((a) => a.id),
        ['newest', 'older'],
      );
      expect(
        AlertService.fromDocuments(
          docs,
          status: LeakAlert.statusResolved,
        ).map((a) => a.id),
        ['newer'],
      );
    });
  });

  group('without a database', () {
    test('watching alerts reports an error instead of an empty list', () {
      expect(
        AlertService.instance.watchAlerts(householdId: 'household-1'),
        emitsError(isA<AlertException>()),
      );
    });

    test('resolving an alert fails with a readable message', () async {
      await expectLater(
        AlertService.instance.resolveAlert('a1'),
        throwsA(
          isA<AlertException>().having((e) => e.message, 'message', isNotEmpty),
        ),
      );
    });
  });
}
