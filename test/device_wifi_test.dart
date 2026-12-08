import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/constants/device_wifi.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/models/pipe_telemetry.dart';
import 'package:tuberya/shared/widgets/device_wifi_card.dart';

import 'support/frames.dart';
import 'support/rig.dart';

const _deviceId = 'tuberya-esp32-0a1b2c3d4e5f';

Map<String, Object?> _frameMap(Rig rig, Map<String, Object?> device) {
  final map = rig.seq.nextMap();
  map['device'] = {...map['device']! as Map, ...device};
  return map;
}

MonitoringSnapshot _online({
  Map<String, Object?> device = const {
    'device_id': _deviceId,
    'wifi_ssid': 'Santos Home',
    'wifi_rssi': -58,
  },
}) {
  final rig = Rig(primed: false);
  rig.feed(PipeTelemetry.fromSnapshotValue(_frameMap(rig, device))!);
  return rig.engine.snapshot;
}

MonitoringSnapshot _offline() => (MonitoringEngine(
  config: DetectionConfig.defaults('household-1'),
  startedAt: daytime,
)..setConnection(MonitoringConnection.offline, now: daytime)).snapshot;

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  group('DeviceWifi', () {
    test('hotspot name uses the last four characters of device_id', () {
      expect(DeviceWifi.hotspotName(_deviceId), 'TuBerya-Setup-4E5F');
      expect(DeviceWifi.hotspotName(null), isNull);
      expect(DeviceWifi.hotspotName('ab'), isNull);
    });

    test('signal labels follow RSSI', () {
      expect(DeviceWifi.signalLabel(-50), 'Strong signal');
      expect(DeviceWifi.signalLabel(-65), 'Good signal');
      expect(DeviceWifi.signalLabel(-75), 'Weak signal');
      expect(DeviceWifi.signalLabel(-90), 'Very weak signal');
    });
  });

  group('PipeTelemetry device fields', () {
    test('reads device_id, wifi_ssid and wifi_rssi', () {
      final frame = PipeTelemetry.fromSnapshotValue(
        _frameMap(Rig(primed: false), {
          'device_id': _deviceId,
          'wifi_ssid': ' Santos Home ',
          'wifi_rssi': -61,
        }),
      )!;
      expect(frame.deviceId, _deviceId);
      expect(frame.wifiSsid, 'Santos Home');
      expect(frame.wifiRssi, -61);
    });

    test('older firmware without the fields reads as unknown', () {
      final frame = PipeTelemetry.fromSnapshotValue(
        Rig(primed: false).seq.nextMap(),
      )!;
      expect(frame.deviceId, isNull);
      expect(frame.wifiSsid, isNull);
      expect(frame.wifiRssi, isNull);
    });

    test('an RSSI of 0 (not connected) is ignored', () {
      final frame = PipeTelemetry.fromSnapshotValue(
        _frameMap(Rig(primed: false), {'wifi_rssi': 0, 'wifi_ssid': ''}),
      )!;
      expect(frame.wifiRssi, isNull);
      expect(frame.wifiSsid, isNull);
    });
  });

  group('DeviceWifiCard', () {
    testWidgets('online device shows its network and signal', (tester) async {
      await _pump(tester, DeviceWifiCard(snapshot: _online()));
      expect(find.text('Connected to Santos Home'), findsOneWidget);
      expect(find.text('Strong signal'), findsOneWidget);
      expect(find.text('Setup steps'), findsOneWidget);
      expect(find.text('Change network'), findsNothing);
    });

    testWidgets('offline device explains the setup hotspot', (tester) async {
      await _pump(
        tester,
        DeviceWifiCard(snapshot: _offline(), canRequestSetup: true),
      );
      expect(find.text('Device not reporting'), findsOneWidget);
      // An offline device cannot receive the request.
      expect(find.text('Change network'), findsNothing);
    });

    testWidgets('guide shows the hotspot name, password and address', (
      tester,
    ) async {
      await _pump(tester, DeviceWifiCard(snapshot: _online()));
      await tester.tap(find.text('Setup steps'));
      await tester.pumpAndSettle();
      expect(find.text('TuBerya-Setup-4E5F'), findsOneWidget);
      expect(find.text(DeviceWifi.setupPassword), findsOneWidget);
      expect(find.text(DeviceWifi.setupAddress), findsOneWidget);
    });

    testWidgets('guide without a device_id names the prefix', (tester) async {
      await _pump(tester, DeviceWifiCard(snapshot: _online(device: const {})));
      await tester.tap(find.text('Setup steps'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Join the network whose name starts with ${DeviceWifi.setupPrefix}.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('admin request asks first, then sends and shows the guide', (
      tester,
    ) async {
      var requests = 0;
      await _pump(
        tester,
        DeviceWifiCard(
          snapshot: _online(),
          canRequestSetup: true,
          onRequestSetup: () async => requests++,
        ),
      );

      await tester.tap(find.text('Change network'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(requests, 0);

      await tester.tap(find.text('Change network'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open hotspot'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(
        find.text(
          'The device opens its setup hotspot within about 10 seconds.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failed request shows an error and no guide', (tester) async {
      await _pump(
        tester,
        DeviceWifiCard(
          snapshot: _online(),
          canRequestSetup: true,
          onRequestSetup: () async => throw StateError('offline'),
        ),
      );
      await tester.tap(find.text('Change network'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open hotspot'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not reach the device. Check your connection and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Connect the device to Wi-Fi'), findsNothing);
    });
  });
}
