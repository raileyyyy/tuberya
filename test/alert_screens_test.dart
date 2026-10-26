import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/features/resident/screens/alert_history_screen.dart';
import 'package:tuberya/features/resident/screens/alerts_screen.dart';

Future<void> _mount(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: screen),
    ),
  );
  await tester.pump();
}

void main() {
  group('alert screens without a database', () {
    testWidgets('active alerts say they could not load, not that all is '
        'normal', (tester) async {
      await _mount(tester, const AlertsScreen());

      expect(find.textContaining('could not be loaded'), findsOneWidget);
      expect(find.textContaining('currently normal'), findsNothing);
      expect(find.text('Alerts unavailable'), findsOneWidget);
    });

    testWidgets('alert history says it could not load', (tester) async {
      await _mount(tester, const AlertHistoryScreen());

      expect(find.textContaining('could not be loaded'), findsOneWidget);
      expect(find.textContaining('No system activity'), findsNothing);
    });
  });
}
