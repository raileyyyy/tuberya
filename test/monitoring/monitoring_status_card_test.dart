import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/shared/widgets/dashboard_alert_list.dart';
import 'package:tuberya/shared/widgets/monitoring_status_card.dart';

import '../support/dashboard_preview.dart';
import '../support/frames.dart';
import '../support/rig.dart';
import '../support/waveforms.dart';

/// Builds real snapshots by running the engine on firmware-shaped frames
/// and test-only paired recordings.
MonitoringSnapshot _snapshot(String state) {
  switch (state) {
    case 'waiting':
      return Rig(primed: false).engine.snapshot;
    case 'normal':
      return (Rig()..normal(3)).engine.snapshot;
    case 'confirming':
      return (Rig()..suspect(2)).engine.snapshot;
    case 'suspect':
      return (Rig()..suspect(7)).engine.snapshot;
    case 'leak':
      return (Rig()..corroborated(4)).engine.snapshot;
    case 'hydraulic':
      return (Rig()..run(7, source: null, pressure: rigPressureDrop))
          .engine
          .snapshot;
    case 'anomaly':
      return (Rig(
        calibration: rigCalibration(calibrated: false),
      )..run(7)).engine.snapshot;
    case 'insufficient':
      return (Rig(primed: false)..run(3, wave: false)).engine.snapshot;
    case 'stale':
      final rig = Rig()..normal(3);
      return rig.engine.refresh(rig.seq.at.add(const Duration(minutes: 5)));
    case 'offline':
      final engine = MonitoringEngine(
        config: DetectionConfig.defaults('household-1'),
        startedAt: daytime,
      )..setConnection(MonitoringConnection.offline, now: daytime);
      return engine.snapshot;
  }
  throw ArgumentError(state);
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
    'suspect': 'Suspected Leak',
    'leak': 'Leak Detected',
    'hydraulic': 'Hydraulic Warning',
    'anomaly': 'Vibration Anomaly',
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
    expect(find.textContaining('Abnormal vibration: A'), findsOneWidget);
    expect(find.textContaining('Reliable TDOA'), findsOneWidget);
    expect(find.textContaining('Flow imbalance: inlet'), findsOneWidget);
    expect(find.textContaining('Pressure drop: baseline'), findsOneWidget);
    expect(find.textContaining('Rule V+T+F+P'), findsOneWidget);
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

  testWidgets('names the live device as the only source', (tester) async {
    await _mount(tester, MonitoringStatusCard(snapshot: _snapshot('normal')));
    expect(find.textContaining('Live device'), findsOneWidget);
    expect(find.textContaining('Simulat'), findsNothing);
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
    expect(find.text('Suspected Leak'), findsOneWidget);
    expect(find.text('Inlet flow'), findsOneWidget);
    expect(find.text('Outlet flow'), findsOneWidget);
    expect(find.text('Flow difference (in − out)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('advisory states say that no incident is opened', (tester) async {
    for (final state in ['hydraulic', 'anomaly']) {
      await _mount(tester, MonitoringStatusCard(snapshot: _snapshot(state)));
      expect(
        find.textContaining('no incident is opened'),
        findsOneWidget,
        reason: state,
      );
      expect(find.text('Normal'), findsNothing, reason: state);
    }
  });
}
