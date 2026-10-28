import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tuberya/core/constants/monitoring_defaults.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/features/auth/auth_service.dart';
import 'package:tuberya/models/app_user.dart';
import 'package:tuberya/models/pipe_telemetry.dart';
import 'package:tuberya/services/local_monitoring_store.dart';
import 'package:tuberya/services/monitoring_service.dart';

import '../support/frames.dart';

const _admin = AppUser(
  id: 'admin-1',
  name: 'Admin',
  role: 'admin',
  requestedRole: 'admin',
  status: 'approved',
  householdId: 'household-1',
);
const _resident = AppUser(
  id: 'resident-1',
  name: 'Resident',
  role: 'user',
  requestedRole: 'user',
  status: 'approved',
  householdId: 'household-1',
);
const _pending = AppUser(
  id: 'pending-1',
  name: 'Pending',
  role: 'user',
  requestedRole: 'user',
  status: 'pending',
);

/// A MonitoringService wired to fakes. Frames are pushed through [frames];
/// the clock follows the frames' server time.
class _Rig {
  _Rig({AppUser? user}) : _user = user;

  AppUser? _user;
  DateTime now = daytime;
  int listens = 0;
  int cancels = 0;
  final auth = StreamController<AppUser?>.broadcast();
  late final StreamController<PipeTelemetry?> frames =
      StreamController<PipeTelemetry?>.broadcast(
        onListen: () => listens++,
        onCancel: () => cancels++,
      );
  final seq = FrameSequence();
  late final service = MonitoringService(
    liveFrames: () => frames.stream,
    configs: (household) => Stream.value(DetectionConfig.defaults(household)),
    authChanges: () => auth.stream,
    currentUser: () => _user,
    preferences: SharedPreferences.getInstance,
    clock: () => now,
    simulationInterval: const Duration(hours: 1),
    refreshInterval: const Duration(hours: 1),
  );

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
      await service.idle;
    }
  }

  Future<void> signIn(AppUser? user) async {
    _user = user;
    auth.add(user);
    await settle();
  }

  Future<void> push(PipeTelemetry frame) async {
    now = frame.recordedAt!;
    frames.add(frame);
    await settle();
  }

  Future<void> leak(int count) async {
    for (var i = 0; i < count; i++) {
      await push(
        seq.next(inlet: 6, outlet: 4, pressurePsi: 55, vibrationA: 1.2),
      );
    }
  }

  Future<void> suspect(int count) async {
    for (var i = 0; i < count; i++) {
      await push(seq.next(inlet: 6, outlet: 4));
    }
  }

  StorageScope scope(
    String account, [
    TelemetrySource source = TelemetrySource.live,
  ]) => StorageScope(
    accountId: account,
    householdId: 'household-1',
    source: source,
  );

  Future<void> dispose() async {
    await service.dispose();
    await auth.close();
    await frames.close();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a sustained leak becomes a persisted incident with evidence', () async {
    final rig = _Rig(user: _admin);
    await rig.service.start();
    await rig.leak(9);
    final store = rig.service.store!;
    final incidents = store.incidents(rig.scope('admin-1'));
    expect(incidents, hasLength(1));
    final incident = incidents.single;
    expect(incident.isLeakDetected, isTrue);
    expect(incident.isDeviceIncident, isTrue);
    expect(incident.source, TelemetrySource.live);
    expect(incident.pipeSegmentId, MonitoringDefaults.segmentId);
    expect(incident.evidence!.configVersion, startsWith('cfg-'));
    expect(incident.readings!.flowDifferenceLpm, closeTo(2, 1e-6));
    expect(incident.lastObservedAt, isNotNull);
    expect(incident.suggestedAction, isNotEmpty);
    expect(rig.service.current.display, MonitoringDisplay.leakDetected);
    await rig.dispose();
  });

  test('records are isolated by account and survive switching back', () async {
    final rig = _Rig(user: _admin);
    await rig.service.start();
    await rig.leak(9);
    expect(rig.service.store!.incidents(rig.scope('admin-1')), hasLength(1));

    await rig.signIn(_resident);
    expect(rig.service.scope!.accountId, 'resident-1');
    expect(rig.service.store!.incidents(rig.scope('resident-1')), isEmpty);
    expect(rig.service.store!.inbox(rig.scope('resident-1')), isEmpty);
    final residentView = await rig.service.watchDeviceIncidents().first;
    expect(residentView, isEmpty, reason: 'another account sees nothing');
    expect(
      rig.service.current.latestFrame,
      isNull,
      reason: 'the previous account\'s readings are cleared',
    );

    await rig.signIn(_admin);
    expect(await rig.service.watchDeviceIncidents().first, hasLength(1));
    await rig.dispose();
  });

  test(
    'signing out cancels the telemetry subscription and clears readings',
    () async {
      final rig = _Rig(user: _admin);
      await rig.service.start();
      await rig.suspect(3);
      expect(rig.listens, 1);
      expect(rig.service.sensorNodes().where((s) => s.hasValue), isNotEmpty);

      await rig.signIn(null);
      expect(rig.cancels, 1);
      expect(rig.service.scope, isNull);
      expect(rig.service.current.connection, MonitoringConnection.idle);
      expect(rig.service.sensorNodes().where((s) => s.hasValue), isEmpty);
      await rig.dispose();
    },
  );

  test('pending accounts are never monitored', () async {
    final rig = _Rig(user: _pending);
    await rig.service.start();
    expect(rig.listens, 0);
    expect(rig.service.scope, isNull);
    await rig.dispose();
  });

  test(
    'simulation mode is labelled and stored apart from live records',
    () async {
      final rig = _Rig(user: _admin);
      await rig.service.start();
      await rig.leak(9);
      await rig.service.setSimulationEnabled(true);
      await rig.settle();
      expect(rig.cancels, 1, reason: 'live telemetry stops in simulation');
      expect(rig.service.scope!.source, TelemetrySource.simulation);
      expect(rig.service.current.isSimulated, isTrue);
      expect(
        rig.service.current.classification?.source,
        TelemetrySource.simulation,
      );
      final store = rig.service.store!;
      expect(store.incidents(rig.scope('admin-1')), hasLength(1));
      expect(
        store.incidents(rig.scope('admin-1', TelemetrySource.simulation)),
        isEmpty,
      );
      expect(
        store.hourly(rig.scope('admin-1', TelemetrySource.simulation)),
        isEmpty,
        reason: 'simulated frames never enter live observation history',
      );

      await rig.service.setSimulationEnabled(false);
      await rig.settle();
      expect(rig.service.scope!.source, TelemetrySource.live);
      expect(rig.listens, 2);
      await rig.dispose();
    },
  );

  test(
    'a restart keeps incidents but does not continue an interrupted streak',
    () async {
      final first = _Rig(user: _admin);
      await first.service.start();
      await first.suspect(6); // 25 s of a 30 s streak
      await first.dispose();

      final second = _Rig(user: _admin)..seq.at = first.seq.at;
      second.seq
        ..uptimeMs = first.seq.uptimeMs
        ..inletTotal = first.seq.inletTotal
        ..outletTotal = first.seq.outletTotal;
      await second.service.start();
      await second.suspect(2);
      expect(second.service.store!.incidents(second.scope('admin-1')), isEmpty);
      await second.suspect(6);
      expect(
        second.service.store!.incidents(second.scope('admin-1')),
        hasLength(1),
      );
      await second.dispose();

      final third = _Rig(user: _admin);
      await third.service.start();
      final kept = third.service.store!.incidents(third.scope('admin-1'));
      expect(
        kept.single.isActive,
        isTrue,
        reason: 'never resolved by a restart',
      );
      await third.dispose();
    },
  );

  test('inbox entries are created once per event and deduplicated', () async {
    final rig = _Rig(user: _admin);
    final notices = <LocalNotice>[];
    await rig.service.start();
    final sub = rig.service.notices.listen(notices.add);
    await rig.suspect(8);
    await rig.suspect(20);
    final inbox = rig.service.store!.inbox(rig.scope('admin-1'));
    expect(inbox, hasLength(1));
    expect(inbox.single.isDeviceEntry, isTrue);
    expect(notices, hasLength(1));
    final again = await rig.service.store!.addInboxEntry(
      rig.scope('admin-1'),
      inbox.single,
    );
    expect(again, isFalse);

    await rig.service.markDeviceNotificationRead(inbox.single);
    expect(
      rig.service.store!.inbox(rig.scope('admin-1')).single.isRead,
      isTrue,
    );
    await sub.cancel();
    await rig.dispose();
  });

  test('generic previews reveal no readings or location', () async {
    final rig = _Rig(user: _admin);
    final notices = <LocalNotice>[];
    await rig.service.start();
    final sub = rig.service.notices.listen(notices.add);
    await rig.leak(9);
    final notice = notices.first;
    expect(notice.detailBody, contains('L/min'));
    expect(notice.genericBody, isNot(contains('L/min')));
    expect(notice.genericBody, isNot(contains('Sensor A')));
    expect(
      notice.genericBody,
      isNot(contains(MonitoringDefaults.segmentLabel)),
    );
    await sub.cancel();
    await rig.dispose();
  });

  test(
    'only an approved administrator can resolve a device incident',
    () async {
      final rig = _Rig(user: _resident);
      await rig.service.start();
      await rig.leak(9);
      final incident = rig.service.store!
          .incidents(rig.scope('resident-1'))
          .single;
      await expectLater(
        rig.service.resolveIncident(incident),
        throwsA(isA<AuthException>()),
      );
      expect(
        rig.service.store!.incidents(rig.scope('resident-1')).single.isActive,
        isTrue,
      );
      await rig.dispose();

      final admin = _Rig(user: _admin);
      await admin.service.start();
      await admin.leak(9);
      final own = admin.service.store!.incidents(admin.scope('admin-1')).single;
      await admin.service.resolveIncident(own);
      final resolved = admin.service.store!
          .incidents(admin.scope('admin-1'))
          .single;
      expect(resolved.isResolved, isTrue);
      expect(resolved.resolvedBy, 'admin-1');
      await admin.dispose();
    },
  );

  test(
    'accepted frames build hourly history; duplicates and stale frames do not',
    () async {
      final rig = _Rig(user: _admin);
      await rig.service.start();
      final frame = rig.seq.next(inlet: 5, outlet: 5);
      await rig.push(frame);
      await rig.push(frame); // duplicate
      rig.now = frame.recordedAt!.add(const Duration(minutes: 10));
      rig.frames.add(
        rig.seq.next(inlet: 5, outlet: 5, step: const Duration(seconds: 1)),
      );
      await rig.settle(); // stale relative to the clock
      final hours = rig.service.hourlyObservations();
      expect(hours, hasLength(1));
      expect(hours.single.frames, 1);
      await rig.dispose();
    },
  );
}
