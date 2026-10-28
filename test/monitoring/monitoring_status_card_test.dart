import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/shared/widgets/dashboard_alert_list.dart';
import 'package:tuberya/shared/widgets/monitoring_status_card.dart';

import '../support/dashboard_preview.dart';
import '../support/frames.dart';

/// Builds real snapshots by running the engine on firmware-shaped frames.
MonitoringSnapshot _snapshot(
  String state, {
  TelemetrySource source = TelemetrySource.live,
}) {
  final seq = FrameSequence();
  final engine = MonitoringEngine(
    config: DetectionConfig.defaults('household-1'),
    source: source,
    startedAt: daytime,
  );
  void feed(
    int n, {
    double inlet = 5,
    double outlet = 5,
    double? p = 68,
    double? v = 0.2,
    bool outletOk = true,
  }) {
    for (var i = 0; i < n; i++) {
      final frame = seq.next(
        inlet: inlet,
        outlet: outlet,
        pressurePsi: p,
        vibrationA: v,
        includeOutlet: outletOk,
      );
      engine.ingest(frame, now: frame.recordedAt!);
    }
  }

  switch (state) {
    case 'waiting':
      break;
    case 'normal':
      feed(3);
    case 'confirming':
      feed(1);
      feed(2, inlet: 6, outlet: 4);
    case 'suspect':
      feed(1);
      feed(8, inlet: 6, outlet: 4);
    case 'leak':
      feed(1);
      feed(8, inlet: 6, outlet: 4, p: 55, v: 1.2);
    case 'insufficient':
      feed(3, outletOk: false);
    case 'stale':
      feed(3);
      engine.refresh(seq.at.add(const Duration(minutes: 5)));
    case 'offline':
      engine.setConnection(MonitoringConnection.offline, now: daytime);
  }
  return engine.snapshot;
}

Future<void> _mount(
  WidgetTester tester,
  Widget child, {
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: c!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

final _openIncident = LeakAlert(
  id: 'open-1',
  pipeSegmentId: 'segment-1',
  segmentLabel: 'Main Line (Sensor A - Sensor B)',
  severity: 'suspect',
  triggeredAt: DateTime(2026, 10, 29, 9),
  status: LeakAlert.statusActive,
  explanation: '',
  suggestedAction: '',
  origin: AlertOrigin.device,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final poppins = FontLoader('Poppins')
      ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'));
    await poppins.load();
  });

  final expected = {
    'waiting': 'Waiting for readings',
    'normal': 'Normal',
    'confirming': 'Checking unusual reading',
    'suspect': 'Suspect',
    'leak': 'Leak Detected',
    'insufficient': 'Insufficient Data',
    'stale': 'Stale',
    'offline': 'Offline',
  };
  for (final entry in expected.entries) {
    testWidgets('shows ${entry.value} and fits 320 px at 2x text', (
      tester,
    ) async {
      await _mount(
        tester,
        MonitoringStatusCard(snapshot: _snapshot(entry.key)),
        scale: 2,
      );
      expect(find.text(entry.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('connection problems are never presented as Normal', (
    tester,
  ) async {
    for (final state in ['waiting', 'stale', 'offline', 'insufficient']) {
      await _mount(tester, MonitoringStatusCard(snapshot: _snapshot(state)));
      expect(find.text('Normal'), findsNothing, reason: state);
    }
  });

  testWidgets('explains why a condition was classified', (tester) async {
    await _mount(tester, MonitoringStatusCard(snapshot: _snapshot('leak')));
    await tester.tap(find.text('Why this condition?'));
    await tester.pump();
    expect(find.textContaining('Flow imbalance: inlet'), findsOneWidget);
    expect(find.textContaining('Pressure drop: baseline'), findsOneWidget);
    expect(find.textContaining('Vibration elevated'), findsOneWidget);
    expect(find.textContaining('not an independently verified'), findsWidgets);
  });

  testWidgets('keeps an open incident separate from the current condition', (
    tester,
  ) async {
    await _mount(
      tester,
      MonitoringStatusCard(
        snapshot: _snapshot('normal'),
        openIncidents: [_openIncident],
        onOpenIncident: (_) {},
      ),
    );
    expect(find.text('Normal'), findsOneWidget);
    expect(find.textContaining('An incident remains open'), findsOneWidget);
  });

  testWidgets('labels simulated monitoring', (tester) async {
    await _mount(
      tester,
      MonitoringStatusCard(
        snapshot: _snapshot('normal', source: TelemetrySource.simulation),
      ),
    );
    expect(find.text('SIMULATION'), findsOneWidget);
    expect(find.textContaining('Simulated data'), findsOneWidget);
  });

  testWidgets('an empty alert list never claims the pipe is normal', (
    tester,
  ) async {
    await _mount(tester, DashboardAlertList(alerts: const [], onOpen: (_) {}));
    expect(find.text('No open incidents recorded'), findsOneWidget);
    expect(
      find.textContaining('does not by itself mean the pipe is normal'),
      findsOneWidget,
    );
  });

  testWidgets('the full dashboard shows status, dual flow and difference', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: DashboardPreview(monitoring: _snapshot('suspect'), alerts: true),
      ),
    );
    await tester.pump();
    expect(find.text('Suspect'), findsOneWidget);
    expect(find.text('Inlet flow'), findsOneWidget);
    expect(find.text('Outlet flow'), findsOneWidget);
    expect(find.text('Flow difference (in − out)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
