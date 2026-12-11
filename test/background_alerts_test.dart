import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/models/app_user.dart';
import 'package:tuberya/models/pipe_telemetry.dart';
import 'package:tuberya/models/tdoa_live_state.dart';
import 'package:tuberya/services/background_monitor.dart';
import 'package:tuberya/services/leak_alert_notifications.dart';
import 'package:tuberya/services/local_monitoring_store.dart';
import 'package:tuberya/services/monitoring_service.dart';

import 'support/frames.dart';
import 'support/waveforms.dart';

const _resident = AppUser(
  id: 'resident-1',
  name: 'Resident',
  role: 'user',
  requestedRole: 'user',
  status: 'approved',
  householdId: 'household-1',
);

const _scope = StorageScope(
  accountId: 'resident-1',
  householdId: 'household-1',
);

/// The app's monitor and the background monitor, fed the same telemetry
/// and keeping records in the same store, as on a phone.
class _Phone {
  final frames = StreamController<PipeTelemetry?>.broadcast();
  final waveforms = StreamController<TdoaLiveState>.broadcast();
  final seq = FrameSequence();
  final waves = WaveformFeed();
  DateTime now = daytime;
  int frameListeners = 0;

  late final app = _monitor();
  late final background = _monitor();
  final appNotices = <LocalNotice>[];
  final backgroundNotices = <LocalNotice>[];

  MonitoringService _monitor() => MonitoringService(
    liveFrames: () {
      frameListeners++;
      return frames.stream;
    },
    waveforms: () => waveforms.stream,
    configs: (household) => Stream.value(DetectionConfig.defaults(household)),
    authChanges: () => const Stream.empty(),
    currentUser: () => _resident,
    preferences: SharedPreferences.getInstance,
    clock: () => now,
    refreshInterval: const Duration(hours: 1),
  );

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
      await app.idle;
      await background.idle;
    }
  }

  Future<void> start() async {
    app.notices.listen(appNotices.add);
    background.notices.listen(backgroundNotices.add);
    await app.start();
    await background.start(paused: true);
    await settle();
  }

  /// V + T + F + P frames: Leak Detected once sustained.
  Future<void> leak(int count) async {
    for (var i = 0; i < count; i++) {
      final captured = seq.at.add(const Duration(seconds: 2));
      now = captured.add(const Duration(seconds: 3));
      waveforms.add(waves.next(capturedAt: captured));
      await settle();
      final frame = seq.next(inlet: 6, outlet: 4, pressurePsi: 0.5);
      now = frame.recordedAt!;
      frames.add(frame);
      await settle();
    }
  }

  /// The handover main.dart and the background monitor perform.
  Future<void> hideApp() async {
    app.pause();
    await app.idle;
    await background.reloadFromStore();
    background.resume();
    await settle();
  }

  Future<void> showApp() async {
    background.pause();
    await background.idle;
    await app.reloadFromStore();
    app.resume();
    await settle();
  }

  Future<void> dispose() async {
    await app.dispose();
    await background.dispose();
    await frames.close();
    await waveforms.close();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MonitorRole', () {
    test('the background monitor waits while the app is on screen', () {
      final role = MonitorRole(appVisible: true, now: daytime);
      expect(role.backgroundShouldMonitor(daytime), isFalse);
      role.appHidden();
      expect(role.backgroundShouldMonitor(daytime), isTrue);
      role.appShown(daytime);
      expect(role.backgroundShouldMonitor(daytime), isFalse);
    });

    test('a system start (reboot, update) monitors at once', () {
      final role = MonitorRole(appVisible: false, now: daytime);
      expect(role.backgroundShouldMonitor(daytime), isTrue);
    });

    test('takes over when the app stops sending heartbeats', () {
      final role = MonitorRole(appVisible: true, now: daytime);
      final later = daytime.add(const Duration(seconds: 61));
      expect(
        role.backgroundShouldMonitor(daytime.add(const Duration(seconds: 59))),
        isFalse,
      );
      expect(role.backgroundShouldMonitor(later), isTrue);
      role.heartbeat(later);
      expect(role.backgroundShouldMonitor(later), isFalse);
    });
  });

  group('LeakAlertContent', () {
    const notice = LocalNotice(
      title: 'Leak Detected',
      detailBody: 'Between Sensor A and Sensor B. Flow loss.',
      genericBody: 'A monitoring condition needs attention.',
      incidentId: 'dev-live-segment-1-1730000000000',
    );

    test('shows the condition only when details are allowed', () {
      final detailed = LeakAlertContent.from(notice, details: true);
      expect(detailed.title, 'Leak Detected');
      expect(detailed.body, notice.detailBody);

      final generic = LeakAlertContent.from(notice, details: false);
      expect(generic.title, 'TuBerya');
      expect(generic.body, notice.genericBody);
      expect(generic.body, isNot(contains('Leak')));
    });

    test('one notification per incident, stable across runs', () {
      final first = LeakAlertContent.from(notice, details: true);
      const escalated = LocalNotice(
        title: 'Escalated to Leak Detected',
        detailBody: '…',
        genericBody: '…',
        incidentId: 'dev-live-segment-1-1730000000000',
      );
      expect(LeakAlertContent.from(escalated, details: true).id, first.id);
      expect(first.id, LeakAlertContent.stableId(notice.incidentId));
      expect(first.id, isNonNegative);
      expect(
        LeakAlertContent.stableId('a'),
        isNot(LeakAlertContent.stableId('b')),
      );
      expect(first.payload, 'incident:${notice.incidentId}');
    });
  });

  group('handover between the app and the background monitor', () {
    test('a paused start reads nothing until resumed', () async {
      final phone = _Phone();
      await phone.background.start(paused: true);
      await phone.settle();
      expect(phone.frameListeners, 0);
      phone.background.resume();
      await phone.settle();
      expect(phone.frameListeners, 1);
      await phone.dispose();
    });

    test(
      'a leak found while hidden is announced once, by the background',
      () async {
        final phone = _Phone();
        await phone.start();
        await phone.leak(2);
        await phone.hideApp();
        await phone.leak(9);

        final incidents = phone.background.store!.incidents(_scope);
        expect(incidents, hasLength(1));
        expect(incidents.single.isLeakDetected, isTrue);
        expect(phone.appNotices, isEmpty);
        expect(phone.backgroundNotices, hasLength(1));

        // Back on screen, the app sees the incident and does not repeat it.
        await phone.showApp();
        expect(await phone.app.watchDeviceIncidents().first, hasLength(1));
        await phone.leak(9);
        expect(phone.app.store!.incidents(_scope), hasLength(1));
        expect(phone.appNotices, isEmpty);
        expect(phone.backgroundNotices, hasLength(1));
        await phone.dispose();
      },
    );

    test('a leak found on screen is not repeated after hiding', () async {
      final phone = _Phone();
      await phone.start();
      await phone.leak(9);
      expect(phone.appNotices, hasLength(1));

      await phone.hideApp();
      await phone.leak(9);
      expect(phone.background.store!.incidents(_scope), hasLength(1));
      expect(phone.backgroundNotices, isEmpty);
      await phone.dispose();
    });
  });

  test('reloading the store refreshes open watchers', () async {
    final store = LocalMonitoringStore(await SharedPreferences.getInstance());
    final updates = <int>[];
    final sub = store
        .watchIncidents(_scope)
        .listen((l) => updates.add(l.length));
    await Future<void>.delayed(Duration.zero);
    await store.reload();
    await Future<void>.delayed(Duration.zero);
    expect(updates, [0, 0]);
    await sub.cancel();
  });
}
