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
import 'package:tuberya/models/tdoa_live_state.dart';
import 'package:tuberya/services/local_monitoring_store.dart';
import 'package:tuberya/services/monitoring_service.dart';

import '../support/frames.dart';
import '../support/waveforms.dart';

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

/// A MonitoringService wired to fakes. Frames are pushed through [frames]
/// and paired recordings through [waveforms]; the clock follows the
/// frames' server time.
class _Rig {
  _Rig({AppUser? user, this.withWaveforms = true}) : _user = user;

  final bool withWaveforms;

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
  final waves = WaveformFeed();
  int waveformListens = 0;
  int waveformCancels = 0;
  late final StreamController<TdoaLiveState> waveforms =
      StreamController<TdoaLiveState>.broadcast(
        onListen: () => waveformListens++,
        onCancel: () => waveformCancels++,
      );
  late final service = MonitoringService(
    liveFrames: () => frames.stream,
    waveforms: withWaveforms ? () => waveforms.stream : null,
    configs: (household) => Stream.value(DetectionConfig.defaults(household)),
    authChanges: () => auth.stream,
    currentUser: () => _user,
    preferences: SharedPreferences.getInstance,
    clock: () => now,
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

  /// Uploads a leak-source recording captured 3 s before the next frame.
  Future<void> record() async {
    final captured = seq.at.add(const Duration(seconds: 2));
    now = captured.add(const Duration(seconds: 3));
    waveforms.add(waves.next(capturedAt: captured));
    await settle();
  }

  /// V + T + F + P. The first three frames build TDOA confirmation, so the
  /// 15 s rule is met on the sixth.
  Future<void> leak(int count) async {
    for (var i = 0; i < count; i++) {
      if (withWaveforms) await record();
      await push(seq.next(inlet: 6, outlet: 4, pressurePsi: 0.5));
    }
  }

  /// V + T: a Suspected Leak once sustained for 30 s (from the third frame).
  Future<void> suspect(int count) async {
    for (var i = 0; i < count; i++) {
      if (withWaveforms) await record();
      await push(seq.next(inlet: 5, outlet: 5, pressurePsi: 1.0));
    }
  }

  StorageScope scope(String account) =>
      StorageScope(accountId: account, householdId: 'household-1');

  Future<void> dispose() async {
    await service.dispose();
    await auth.close();
    await frames.close();
    await waveforms.close();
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
    expect(incident.pipeSegmentId, MonitoringDefaults.segmentId);
    expect(incident.evidence!.configVersion, startsWith('cfg-'));
    expect(incident.readings!.flowDifferenceLpm, closeTo(2, 1e-6));
    final evidence = incident.evidence!;
    expect(evidence.algorithmVersion, 'vibration-tdoa-v1');
    expect(evidence.rule, 'V+T+F+P');
    expect(evidence.triggeredRule, 'V+T+F+P');
    expect(evidence.policyVersion, startsWith('vib-'));
    expect(evidence.thresholds['min_correlation_score'], 0.6);
    expect(evidence.thresholds['pressure_drop_threshold_psi'], 0.3);
    final waveforms = evidence.factors['waveforms'] as Map;
    expect((waveforms['baseline'] as Map)['baseline_id'], 'bl-v2-test');
    expect(waveforms['tdoa_validation'], 'awaitingHardwareValidation');
    expect(
      [for (final r in waveforms['tdoa_recordings'] as List) r['recording_id']],
      ['rec-4', 'rec-5', 'rec-6'],
    );
    expect((waveforms['recording'] as Map)['captured_at_ms'], isA<int>());
    expect((evidence.factors['pressureDrop'] as Map)['status'], 'present');
    expect(incident.distanceFromAMeters, closeTo(leakFromA, 0.1));
    expect(incident.locationHardwareValidated, isFalse);
    expect(incident.localizationDescription, contains('Awaiting hardware'));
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
      expect(rig.waveformListens, 1);
      expect(rig.service.sensorNodes().where((s) => s.hasValue), isNotEmpty);

      await rig.signIn(null);
      expect(rig.cancels, 1);
      expect(rig.waveformCancels, 1);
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
    'start removes retired simulation data and keeps live records',
    () async {
      const live = 'tuberya.v1/admin-1/household-1/live';
      const simulated = 'tuberya.v1/admin-1/household-1/simulation';
      SharedPreferences.setMockInitialValues({
        'tuberya.v1/admin-1/simulation': true,
        'tuberya.v1/admin-1/simulation_scenario': 'sustainedLeak',
        '$simulated/incidents': '[]',
        '$simulated/inbox': '[]',
        '$simulated/hourly': '[]',
        '$simulated/armed/segment-1': false,
        '$live/armed/segment-1': false,
        'theme': 'dark',
      });
      final rig = _Rig(user: _admin);
      await rig.service.start();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), {'$live/armed/segment-1', 'theme'});
      expect(rig.scope('admin-1').prefix, live);
      expect(
        rig.service.store!.armed(rig.scope('admin-1'), 'segment-1'),
        isFalse,
        reason: 'records stored before the change stay readable',
      );
      expect(rig.listens, 1, reason: 'live telemetry is always the source');
      await rig.dispose();
    },
  );

  test('only retired simulation keys are recognised', () {
    bool retired(String key) =>
        LocalMonitoringStore.isRetiredSimulationKey(key);
    expect(retired('tuberya.v1/a/simulation'), isTrue);
    expect(retired('tuberya.v1/a/simulation_scenario'), isTrue);
    expect(retired('tuberya.v1/a/h/simulation/incidents'), isTrue);
    expect(retired('tuberya.v1/a/h/simulation/armed/segment-1'), isTrue);
    expect(retired('tuberya.v1/a/h/live/incidents'), isFalse);
    expect(retired('tuberya.v1/a/simulation/live/incidents'), isFalse);
    expect(retired('tuberya.v1/simulation/h/live/inbox'), isFalse);
    expect(retired('other/a/simulation'), isFalse);
  });

  test(
    'a restart keeps incidents but does not continue an interrupted streak',
    () async {
      final first = _Rig(user: _admin);
      await first.service.start();
      await first.suspect(6); // 15 s of a 30 s streak
      await first.dispose();

      final second = _Rig(user: _admin)..seq.at = first.seq.at;
      second.seq
        ..uptimeMs = first.seq.uptimeMs
        ..inletTotal = first.seq.inletTotal
        ..outletTotal = first.seq.outletTotal;
      await second.service.start();
      await second.suspect(2);
      expect(second.service.store!.incidents(second.scope('admin-1')), isEmpty);
      await second.suspect(7);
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

  test(
    'without waveforms the leak pipe raises a flow-based Suspected Leak',
    () async {
      final rig = _Rig(user: _admin, withWaveforms: false);
      await rig.service.start();
      await rig.leak(12);
      expect(rig.service.current.display, MonitoringDisplay.suspect);
      final incident = rig.service.store!
          .incidents(rig.scope('admin-1'))
          .single;
      expect(incident.isLeakDetected, isFalse);
      expect(incident.evidence!.rule, 'F');
      expect(rig.service.store!.inbox(rig.scope('admin-1')), hasLength(1));
      expect(
        rig.service.current.classification!
            .finding(EvidenceModality.vibration)
            .status,
        EvidenceStatus.unavailable,
      );
      await rig.dispose();
    },
  );

  test('a failed waveform stream reports vibration unavailable', () async {
    final rig = _Rig(user: _admin);
    await rig.service.start();
    await rig.leak(3);
    rig.waveforms.addError(StateError('permission denied'));
    await rig.settle();
    await rig.push(rig.seq.next(inlet: 6, outlet: 4, pressurePsi: 0.5));
    final c = rig.service.current.classification!;
    expect(c.vibration.vibration, EvidenceStatus.unavailable);
    expect(c.missingEvidence.join(), contains('cannot be read'));
    await rig.dispose();
  });

  test('re-delivered recordings never advance confirmation', () async {
    final rig = _Rig(user: _admin);
    await rig.service.start();
    await rig.record();
    final repeated = rig.waves.state();
    for (var i = 0; i < 2; i++) {
      rig.waveforms.add(repeated);
      await rig.settle();
      await rig.push(rig.seq.next(inlet: 6, outlet: 4, pressurePsi: 0.5));
    }
    expect(
      rig.service.current.classification!.vibration.tdoaRecordings,
      hasLength(1),
    );
    expect(rig.service.store!.incidents(rig.scope('admin-1')), isEmpty);
    await rig.dispose();
  });
}
