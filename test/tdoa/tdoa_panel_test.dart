import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/models/sensor_node.dart';
import 'package:tuberya/models/tdoa_live_state.dart';
import 'package:tuberya/shared/widgets/tdoa_localization_panel.dart';

import '../support/tdoa_simulation.dart';

final _now = DateTime(2026, 10, 23, 9, 30);

List<SensorNode> _vibrationNodes({bool aOnline = true, bool bOnline = false}) =>
    [
      SensorNode(
        id: 'vibration-a',
        householdId: 'household-1',
        type: SensorNode.typeVibration,
        position: 'a',
        label: 'Vibration Sensor A',
        lastValue: 0.3,
        unit: 'm/s²',
        lastUpdated: _now,
        isOnline: aOnline,
      ),
      SensorNode(
        id: 'vibration-b',
        householdId: 'household-1',
        type: SensorNode.typeVibration,
        position: 'b',
        label: 'Vibration Sensor B',
        lastValue: 0.0,
        unit: 'm/s²',
        lastUpdated: _now,
        isOnline: bOnline,
      ),
    ];

/// A synthetic recording delivered the way a live one arrives from the
/// database.
TdoaLiveState _processedLive([
  TdoaSimulationScenario scenario = TdoaSimulationScenario.sourceNearB,
]) {
  final recording = TdoaSimulation.build(scenario, measuredAt: _now).recording;
  final wire =
      jsonDecode(jsonEncode(recording.toContractJson()))
          as Map<Object?, Object?>;
  return TdoaLiveState.fromSnapshots(
    recordingValue: wire,
    calibrationValue: <Object?, Object?>{
      'sensor_spacing_m': 10.0,
      'propagation_speed_m_s': 500.0,
    },
  );
}

Future<void> _mount(
  WidgetTester tester, {
  required TdoaLiveState live,
  Stream<TdoaLiveState>? liveStates,
  List<SensorNode>? sensors,
  double scale = 1,
  bool dark = false,
  Size size = const Size(390, 1600),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: TdoaLocalizationPanel(
            liveStates: liveStates ?? const Stream.empty(),
            initialLive: live,
            sensorNodes: const Stream.empty(),
            initialSensorNodes: sensors ?? _vibrationNodes(),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    final poppins = FontLoader('Poppins')
      ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
    await Future.wait([inter.load(), poppins.load()]);
  });

  group('live mode', () {
    testWidgets('waits for compatible recordings while the firmware sends '
        'only RMS and peak values', (tester) async {
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: null,
        calibrationValue: null,
      );
      await _mount(tester, live: state);

      expect(find.text('Waiting for compatible sensor recordings'), findsOne);
      expect(find.textContaining('RMS, peak'), findsOne);
      expect(find.text('Location estimated'), findsNothing);
      expect(find.textContaining('Simulated'), findsNothing);
      // Sensor availability comes from the existing telemetry nodes.
      expect(find.textContaining('Online · 09:30 AM'), findsOne);
      expect(find.textContaining('Offline'), findsOne);
      expect(find.textContaining('Not received'), findsOne);
    });

    testWidgets('says live data is unavailable without a database', (
      tester,
    ) async {
      await _mount(tester, live: const TdoaLiveState.unavailable());

      expect(find.text('Live measurements unavailable'), findsOne);
      expect(find.textContaining('Simulat'), findsNothing);
      expect(find.text('Location estimated'), findsNothing);
    });

    testWidgets('asks for calibration instead of inventing values', (
      tester,
    ) async {
      final recording = TdoaSimulation.build(
        TdoaSimulationScenario.sourceNearA,
        measuredAt: _now,
      ).recording;
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: jsonDecode(jsonEncode(recording.toContractJson())),
        calibrationValue: null,
      );
      await _mount(tester, live: state);

      expect(find.text('Calibration required'), findsOne);
      expect(find.text('From Sensor A'), findsNothing);
    });

    testWidgets('labels a processed live result as awaiting hardware '
        'validation, with units and measurement time', (tester) async {
      await _mount(tester, live: _processedLive());

      expect(find.text('Live measurement'), findsOne);
      expect(find.text('Awaiting hardware validation'), findsOne);
      expect(find.text('Location estimated'), findsOne);
      expect(find.text('Simulated result'), findsNothing);
      expect(find.text('ms'), findsOne);
      expect(find.text('m'), findsNWidgets(2));
      expect(find.textContaining('Oct 23, 2026 • 09:30 AM'), findsWidgets);
      expect(find.textContaining('Measured'), findsOne);
    });

    testWidgets('follows the live stream', (tester) async {
      final states = StreamController<TdoaLiveState>();
      addTearDown(states.close);
      await _mount(
        tester,
        live: const TdoaLiveState.connecting(),
        liveStates: states.stream,
      );
      expect(find.text('Checking for sensor recordings…'), findsOne);

      states.add(_processedLive());
      // The event is delivered after the first frame; the rebuild needs one more.
      await tester.pumpAndSettle();
      expect(find.text('Live measurement'), findsOne);
    });
  });

  group('live results', () {
    testWidgets('offers no simulation mode or generated results', (
      tester,
    ) async {
      await _mount(tester, live: _processedLive());

      expect(find.text('Simulation'), findsNothing);
      expect(find.text('Live sensors'), findsNothing);
      expect(find.text('SCENARIO'), findsNothing);
      expect(find.textContaining('Simulat'), findsNothing);
      expect(find.textContaining('(simulated)'), findsNothing);
    });

    testWidgets('shows the estimated position from Sensor A', (tester) async {
      await _mount(
        tester,
        live: _processedLive(TdoaSimulationScenario.sourceNearA),
      );

      expect(find.text('Location estimated'), findsOne);
      expect(find.text('From Sensor A'), findsOne);
      expect(find.text('2.69'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows why a recording is rejected', (tester) async {
      await _mount(
        tester,
        live: _processedLive(TdoaSimulationScenario.uncorrelatedNoise),
      );

      expect(find.text('Rejected'), findsOne);
      expect(find.text('Location estimated'), findsNothing);
      expect(find.text('From Sensor A'), findsNothing);
      expect(find.textContaining('Low correlation.'), findsOne);
      expect(find.textContaining('Correlation score at the best'), findsOne);
    });

    testWidgets('never calls the correlation score a leak probability', (
      tester,
    ) async {
      await _mount(tester, live: _processedLive());

      expect(
        find.textContaining('It is not the probability that a leak exists'),
        findsOne,
      );
      expect(find.textContaining('%'), findsNothing);
    });
  });

  group('layout', () {
    for (final dark in [false, true]) {
      final theme = dark ? 'dark' : 'light';
      for (final scenario in [
        TdoaSimulationScenario.sourceNearA,
        TdoaSimulationScenario.misalignedTiming,
      ]) {
        testWidgets('${scenario.label} fits 320px at 2x text ($theme)', (
          tester,
        ) async {
          await _mount(
            tester,
            live: _processedLive(scenario),
            scale: 2,
            dark: dark,
            size: const Size(320, 4000),
          );
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('live results fit 320px at 2x text ($theme)', (tester) async {
        await _mount(
          tester,
          live: _processedLive(),
          scale: 2,
          dark: dark,
          size: const Size(320, 4000),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('waiting state fits 320px at 2x text ($theme)', (
        tester,
      ) async {
        await _mount(
          tester,
          live: TdoaLiveState.fromSnapshots(
            recordingValue: <Object?, Object?>{'unexpected': true},
            calibrationValue: null,
          ),
          scale: 2,
          dark: dark,
          size: const Size(320, 4000),
        );
        expect(find.text('Waiting for compatible sensor recordings'), findsOne);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('shows capture flags and gives no location for them', (
    tester,
  ) async {
    final recording = TdoaSimulation.build(
      TdoaSimulationScenario.sourceNearA,
      measuredAt: _now,
    ).recording;
    final wire =
        jsonDecode(jsonEncode(recording.toContractJson()))
            as Map<String, Object?>;
    wire['capture_flags'] = [
      "the two sensors' clocks drifted 3400 µs apart over the window",
    ];
    final state = TdoaLiveState.fromSnapshots(
      recordingValue: wire,
      calibrationValue: <Object?, Object?>{
        'sensor_spacing_m': 10.0,
        'propagation_speed_m_s': 500.0,
      },
    );
    expect(state.recording!.captureFlags, hasLength(1));
    expect(state.result!.isValid, isFalse);
    await _mount(tester, live: state);
    expect(find.text('Location estimated'), findsNothing);
    expect(find.textContaining('Flagged at capture'), findsWidgets);
  });

  test('capture_flags must be a list of strings', () {
    final recording = TdoaSimulation.build(
      TdoaSimulationScenario.sourceNearA,
      measuredAt: _now,
    ).recording;
    final wire =
        jsonDecode(jsonEncode(recording.toContractJson()))
            as Map<String, Object?>;
    wire['capture_flags'] = 'drift';
    expect(
      TdoaLiveState.fromSnapshots(
        recordingValue: wire,
        calibrationValue: null,
      ).status,
      TdoaLiveStatus.incompatibleRecording,
    );
  });
}
