// Independent review checks; run with flutter test tool/alert_review_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/features/resident/screens/alert_detail_screen.dart';
import 'package:tuberya/services/alert_service.dart';

import '../test/support/alert_fixture.dart';
import 'package:tuberya/models/leak_alert.dart';

void main() {
  test('one malformed string field does not hide the valid alert list', () {
    final rows = [
      ('valid', alertRow()),
      ('malformed', {...alertRow(), 'segment_label': 123}),
    ];
    expect(
      // This is a Flutter test kept outside test/ to isolate known failures.
      // ignore: invalid_use_of_visible_for_testing_member
      () => AlertService.fromDocuments(rows),
      returnsNormally,
      reason: 'The service promises to skip malformed rows.',
    );
  });

  testWidgets('an open detail view reflects an updated alert', (tester) async {
    final suspect = LeakAlert.fromDocument('a1', alertRow())!;
    Widget screen(LeakAlert alert) => MaterialApp(
      home: AlertDetailScreen(alert: alert),
    );
    await tester.pumpWidget(screen(suspect));
    expect(find.text('Suspect Condition'), findsOneWidget);
    await tester.pumpWidget(screen(suspect.copyWith(severity: 'leak_detected')));
    await tester.pump();
    expect(find.text('Leak Detected'), findsOneWidget);
    expect(find.text('Suspect Condition'), findsNothing);
  });
}
