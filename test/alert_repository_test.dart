import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/features/resident/screens/alert_detail_screen.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/services/alert_repository.dart';
import 'package:tuberya/services/alert_service.dart';

import 'support/alert_fixture.dart';

LeakAlert _alert(
  String id, {
  AlertOrigin origin = AlertOrigin.server,
  String status = 'active',
  bool simulated = false,
  int minute = 0,
}) => LeakAlert(
  id: id,
  pipeSegmentId: 'segment-1',
  segmentLabel: 'Main Line',
  severity: 'suspect',
  triggeredAt: DateTime(2026, 10, 29, 10, minute),
  status: status,
  explanation: '',
  suggestedAction: '',
  origin: origin,
  source: simulated ? TelemetrySource.simulation : TelemetrySource.live,
);

void main() {
  group('combined alert feed', () {
    test('lists server and device records once each, newest first', () async {
      final feed = await combineAlertFeed(
        server: Stream.value([_alert('a', minute: 1), _alert('a', minute: 1)]),
        device: Stream.value([
          _alert('a', origin: AlertOrigin.device, minute: 2),
        ]),
      ).firstWhere((f) => !f.serverLoading);
      expect(feed.alerts.map((a) => a.key), ['device:a', 'server:a']);
    });

    test(
      'a server failure still shows device incidents and is reported',
      () async {
        final feed = await combineAlertFeed(
          server: Stream.error(const AlertException('unavailable', 'x')),
          device: Stream.value([_alert('d', origin: AlertOrigin.device)]),
        ).firstWhere((f) => !f.serverLoading);
        expect(feed.serverUnavailable, isTrue);
        expect(feed.alerts.single.key, 'device:d');
      },
    );

    test('filters by status and can exclude simulated records', () async {
      final feed = await combineAlertFeed(
        server: Stream.value([_alert('r', status: 'resolved')]),
        device: Stream.value([
          _alert('live', origin: AlertOrigin.device),
          _alert('sim', origin: AlertOrigin.device, simulated: true),
        ]),
        status: 'active',
        includeSimulated: false,
      ).firstWhere((f) => !f.serverLoading);
      expect(feed.alerts.map((a) => a.id), ['live']);
    });

    test(
      'device records stay visible while the server is still loading',
      () async {
        final server = StreamController<List<LeakAlert>>();
        final first = await combineAlertFeed(
          server: server.stream,
          device: Stream.value([_alert('d', origin: AlertOrigin.device)]),
        ).first;
        expect(first.serverLoading, isTrue);
        expect(first.alerts, hasLength(1));
        await server.close();
      },
    );
  });

  group('review regressions (tool/alert_review_test.dart)', () {
    test('one malformed string field does not hide the valid alert list', () {
      final rows = [
        ('valid', alertRow()),
        ('malformed', {...alertRow(), 'segment_label': 123, 'explanation': 4}),
      ];
      // ignore: invalid_use_of_visible_for_testing_member
      final alerts = AlertService.fromDocuments(rows);
      expect(alerts, hasLength(2));
      final malformed = alerts.firstWhere((a) => a.id == 'malformed');
      expect(malformed.segmentLabel, 'Monitored segment');
      expect(malformed.explanation, '');
    });

    testWidgets('an open detail view reflects an updated alert', (
      tester,
    ) async {
      final suspect = LeakAlert.fromDocument('a1', alertRow())!;
      Widget screen(LeakAlert alert) =>
          MaterialApp(home: AlertDetailScreen(alert: alert));
      await tester.pumpWidget(screen(suspect));
      expect(find.text('Suspect Condition'), findsOneWidget);
      await tester.pumpWidget(
        screen(suspect.copyWith(severity: 'leak_detected')),
      );
      await tester.pump();
      expect(find.text('Leak Detected'), findsOneWidget);
      expect(find.text('Suspect Condition'), findsNothing);
    });

    testWidgets('the detail view separates segment identity from TDOA', (
      tester,
    ) async {
      final alert = LeakAlert.fromDocument('a2', alertRow())!;
      await tester.pumpWidget(
        MaterialApp(home: AlertDetailScreen(alert: alert)),
      );
      expect(find.text('Monitored Segment'), findsOneWidget);
      expect(find.text('Localization (TDOA)'), findsOneWidget);
      expect(
        find.textContaining('TDOA localization unavailable'),
        findsOneWidget,
      );
    });
  });

  group('segment-only localization', () {
    test(
      'an alert without a compatible recording says TDOA is unavailable',
      () {
        final alert = _alert('x');
        expect(alert.hasTdoaEstimate, isFalse);
        expect(alert.locationDescription, startsWith('Monitored segment'));
        expect(alert.localizationDescription, contains('unavailable'));
      },
    );

    test('an unvalidated TDOA estimate is never presented as validated', () {
      final alert = _alert('x').copyWith(distanceFromAMeters: 0.42);
      expect(
        alert.localizationDescription,
        contains('Awaiting hardware validation'),
      );
      expect(alert.locationDescription, startsWith('Monitored segment'));
    });
  });
}
