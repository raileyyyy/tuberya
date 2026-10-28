import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/detection/flow_interval.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/core/monitoring/frame_gate.dart';
import 'package:tuberya/core/monitoring/incident_policy.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/models/detection_settings.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

import '../support/frames.dart';

final _defaults = DetectionConfig.defaults('household-1');

/// Feeds frames to an engine and applies its incident decisions the way
/// MonitoringService does, so tests see one open incident per segment.
class _Harness {
  _Harness({DetectionConfig? config, bool armed = true, DateTime? start})
    : seq = FrameSequence(start: start),
      engine = MonitoringEngine(
        config: config ?? _defaults,
        source: TelemetrySource.live,
        startedAt: start ?? daytime,
        armed: armed,
      );

  final FrameSequence seq;
  MonitoringEngine engine;
  OpenIncidentRef? open;
  int created = 0;
  final decisions = <IncidentDecision>[];

  int count(IncidentAction action) =>
      decisions.where((d) => d.action == action).length;

  int get notifications => decisions.where((d) => d.notifies).length;

  EngineResult feed(PipeTelemetry frame, {DateTime? now}) {
    final result = engine.ingest(
      frame,
      now: now ?? frame.recordedAt!,
      openIncident: open,
    );
    final d = result.decision;
    decisions.add(d);
    final at = frame.recordedAt ?? now ?? daytime;
    switch (d.action) {
      case IncidentAction.create:
        created++;
        open = OpenIncidentRef(
          id: 'i$created',
          isLeak: d.isLeak,
          lastObservedAt: at,
        );
      case IncidentAction.escalate:
        open = OpenIncidentRef(id: open!.id, isLeak: true, lastObservedAt: at);
      case IncidentAction.recur:
      case IncidentAction.touch:
        open = OpenIncidentRef(
          id: open!.id,
          isLeak: open!.isLeak,
          lastObservedAt: at,
        );
      case IncidentAction.none:
        break;
    }
    return result;
  }

  List<EngineResult> run(
    int frames, {
    double inlet = 5,
    double outlet = 5,
    double? pressurePsi = 68,
    double? vibrationA = 0.2,
    Duration step = const Duration(seconds: 5),
  }) => [
    for (var i = 0; i < frames; i++)
      feed(
        seq.next(
          inlet: inlet,
          outlet: outlet,
          pressurePsi: pressurePsi,
          vibrationA: vibrationA,
          step: step,
        ),
      ),
  ];

  List<EngineResult> leak(int frames) =>
      run(frames, inlet: 6, outlet: 4, pressurePsi: 55, vibrationA: 1.2);
  List<EngineResult> suspect(int frames) => run(frames, inlet: 6, outlet: 4);
  List<EngineResult> normal(int frames) => run(frames);

  /// An administrator resolves the open incident.
  void resolve() => open = null;
}

void main() {
  group('sustained conditions', () {
    test(
      'sustained imbalance with corroboration opens one Leak Detected incident',
      () {
        final h = _Harness();
        // The first frame has no interval to average and normal pressure and
        // vibration, so it is Insufficient Data. The 30 s streak starts on the
        // second frame; the edge comes 30 s later, on the eighth.
        h.normal(1);
        final results = h.leak(7);
        expect(
          results
              .take(6)
              .every((r) => r.decision.action == IncidentAction.none),
          isTrue,
        );
        expect(results.last.decision.action, IncidentAction.create);
        expect(results.last.decision.isLeak, isTrue);
        expect(results.last.snapshot.display, MonitoringDisplay.leakDetected);
        h.leak(20);
        expect(h.created, 1, reason: 'one incident per segment');
        expect(h.notifications, 1);
      },
    );

    test('a transient mismatch is shown as being checked and never raises', () {
      final h = _Harness();
      h.normal(2);
      final transient = h.suspect(3);
      expect(transient.last.snapshot.display, MonitoringDisplay.confirming);
      final after = h.normal(10);
      expect(after.last.snapshot.display, MonitoringDisplay.normal);
      expect(h.created, 0);
    });

    test('matched high consumption stays normal for as long as it lasts', () {
      final h = _Harness();
      final results = h.run(60, inlet: 16, outlet: 15.6);
      expect(results.last.snapshot.display, MonitoringDisplay.normal);
      expect(h.created, 0);
    });

    test('near-zero flow over a long idle period stays normal', () {
      final h = _Harness(start: nighttime);
      h.run(60, inlet: 0.1, outlet: 0);
      expect(h.created, 0);
    });

    test(
      'a suspect incident escalates to Leak Detected without duplication',
      () {
        final h = _Harness();
        h.suspect(8);
        expect(h.created, 1);
        expect(h.open!.isLeak, isFalse);
        h.leak(8);
        expect(h.count(IncidentAction.escalate), 1);
        expect(h.created, 1);
        expect(h.open!.isLeak, isTrue);
        expect(h.notifications, 2);
      },
    );

    test(
      'pressure and vibration before the first flow interval start as Suspect',
      () {
        final h = _Harness();
        // Frame 1 has no flow interval, but pressure drop and vibration are
        // both present, so it is Suspect; Leak Detected needs flow balance.
        final results = h.leak(8);
        expect(results.first.classification!.level, MonitoringLevel.suspect);
        expect(results[6].decision.action, IncidentAction.create);
        expect(results[6].decision.isLeak, isFalse);
        expect(results[7].decision.action, IncidentAction.escalate);
        expect(h.created, 1);
      },
    );

    test('daytime leak detection works outside inactive hours', () {
      final h = _Harness(start: daytime);
      final results = h.leak(8);
      expect(results.last.classification!.inactiveHours, isFalse);
      expect(h.created, 1);
    });
  });

  group('delivery robustness (carried over from the backend review)', () {
    test('replaying one abnormal frame does not count as three readings', () {
      final h = _Harness();
      final frame = h.seq.next(inlet: 6, outlet: 4);
      expect(h.feed(frame).verdict, FrameVerdict.accepted);
      expect(h.feed(frame).verdict, FrameVerdict.duplicate);
      expect(h.feed(frame).verdict, FrameVerdict.duplicate);
      expect(h.engine.snapshot.acceptedFrames, 1);
      expect(h.created, 0);
    });

    test('a late older frame does not erase newer progress', () {
      final h = _Harness();
      final old = h.seq.next(inlet: 5, outlet: 5);
      h.suspect(4); // the first has no interval; the streak starts on the 2nd
      expect(h.feed(old).verdict, FrameVerdict.outOfOrder);
      h.suspect(4);
      expect(h.created, 1, reason: '30 s of newer consecutive abnormal frames');
    });

    test('a long telemetry outage breaks a sustained streak', () {
      final h = _Harness();
      h.suspect(5);
      final late = h.run(
        1,
        inlet: 6,
        outlet: 4,
        step: const Duration(hours: 1),
      );
      expect(late.single.flow!.status, FlowIntervalStatus.gap);
      h.suspect(3);
      expect(h.created, 0, reason: 'an hour apart is not sustained');
    });

    test('an empty object is not a healthy normal frame', () {
      final h = _Harness();
      final result = h.feed(
        PipeTelemetry.fromSnapshotValue(<String, Object?>{})!,
        now: daytime,
      );
      expect(result.verdict, FrameVerdict.undated);
      expect(result.classification, isNull);
      expect(result.snapshot.display, MonitoringDisplay.waiting);
    });

    test('stale frames are shown as stale and never classified', () {
      final h = _Harness();
      final frame = h.seq.next(inlet: 6, outlet: 4);
      final result = h.feed(
        frame,
        now: frame.recordedAt!.add(const Duration(minutes: 5)),
      );
      expect(result.verdict, FrameVerdict.stale);
      expect(result.snapshot.display, MonitoringDisplay.stale);
      expect(result.classification, isNull);
    });

    test('a board reboot breaks the streak and the counters restart', () {
      final h = _Harness();
      h.suspect(5);
      h.seq.reboot();
      final rebooted = h.suspect(1).single;
      expect(rebooted.flow!.status, FlowIntervalStatus.reboot);
      h.suspect(4);
      expect(h.created, 0);
      h.suspect(4);
      expect(h.created, 1, reason: 'sustained again after the reboot');
    });
  });

  group('refresh, restart and configuration', () {
    test('refreshing never advances a sustained streak', () {
      final h = _Harness();
      final results = h.suspect(3);
      final last = results.last.snapshot;
      var now = h.seq.at;
      for (var i = 0; i < 100; i++) {
        now = now.add(const Duration(seconds: 1));
        h.engine.refresh(now);
      }
      expect(h.engine.snapshot.abnormalFor, last.abnormalFor);
      expect(h.engine.snapshot.display, MonitoringDisplay.stale);
      expect(h.created, 0);
    });

    test('a restart does not continue an interrupted streak', () {
      final h = _Harness();
      h.suspect(6); // 25 s of a 30 s streak
      h.engine = MonitoringEngine(
        config: _defaults,
        source: TelemetrySource.live,
        startedAt: h.seq.at,
        armed: h.engine.armed,
      );
      h.suspect(3);
      expect(h.created, 0);
      h.suspect(5);
      expect(h.created, 1);
    });

    test('a configuration change restarts the streak', () {
      final h = _Harness();
      h.suspect(6);
      h.engine.updateConfig(
        _defaults.copyWith(
          settings: DetectionSettings.defaults.copyWith(
            flowAbsoluteToleranceLpm: 0.4,
          ),
        ),
        h.seq.at,
      );
      h.suspect(3);
      expect(h.created, 0);
    });

    test('an unchanged configuration does not restart the streak', () {
      final h = _Harness();
      h.suspect(6);
      h.engine.updateConfig(DetectionConfig.defaults('household-1'), h.seq.at);
      h.suspect(2);
      expect(h.created, 1);
    });

    test('the settling window shows readings without counting them', () {
      final h = _Harness(
        config: _defaults.copyWith(
          settings: DetectionSettings.defaults.copyWith(
            settlingWindow: const Duration(seconds: 20),
          ),
        ),
      );
      final early = h.suspect(3);
      expect(early.last.snapshot.settling, isTrue);
      expect(early.last.classification!.level, MonitoringLevel.suspect);
      h.suspect(6);
      expect(h.created, 0, reason: 'only 25 s counted after settling');
      h.suspect(2);
      expect(h.created, 1);
    });

    test('pausing and resuming interrupts the streak', () {
      final h = _Harness();
      h.suspect(6);
      h.engine.interrupt(h.seq.at, connection: MonitoringConnection.paused);
      expect(h.engine.snapshot.display, MonitoringDisplay.paused);
      h.suspect(3);
      expect(h.created, 0);
    });
  });

  group('resolution, recovery and rearm', () {
    test('resolving during an unchanged condition does not re-alert', () {
      final h = _Harness();
      h.suspect(8);
      expect(h.created, 1);
      h.resolve();
      h.suspect(30);
      expect(h.created, 1);
    });

    test('a brief recovery is not enough to rearm', () {
      final h = _Harness();
      h.suspect(8);
      h.resolve();
      h.normal(6); // 30 s < 60 s rearm
      h.suspect(8);
      expect(h.created, 1);
    });

    test('after a full recovery the condition may raise a new incident', () {
      final h = _Harness();
      h.suspect(8);
      h.resolve();
      h.normal(14); // > 60 s of normal readings
      h.suspect(8);
      expect(h.created, 2);
    });

    test('a return after recovery while still open is one recurrence', () {
      final h = _Harness();
      h.suspect(8);
      h.normal(14);
      h.suspect(8);
      expect(h.created, 1);
      expect(h.count(IncidentAction.recur), 1);
      h.suspect(20);
      expect(h.count(IncidentAction.recur), 1);
      expect(h.notifications, 2);
    });

    test('a return without recovery only refreshes the open incident', () {
      final h = _Harness();
      h.suspect(8);
      h.normal(3);
      h.suspect(8);
      expect(h.count(IncidentAction.recur), 0);
      expect(h.count(IncidentAction.touch), greaterThan(0));
      expect(h.notifications, 1);
    });

    test(
      'worsening to Leak Detected after a resolved suspect opens a new incident',
      () {
        final h = _Harness();
        h.suspect(8);
        h.resolve();
        h.leak(8);
        expect(h.created, 2);
        expect(h.open!.isLeak, isTrue);
      },
    );

    test('telemetry loss never resolves an open incident', () {
      final h = _Harness();
      h.leak(8);
      final open = h.open;
      h.run(1, inlet: 6, outlet: 4, step: const Duration(hours: 2));
      h.engine.refresh(h.seq.at.add(const Duration(hours: 1)));
      expect(h.open, isNotNull);
      expect(h.open!.id, open!.id);
      expect(h.engine.snapshot.display, MonitoringDisplay.stale);
    });

    test('touch updates are throttled to avoid a write per frame', () {
      final h = _Harness();
      h.suspect(8);
      h.suspect(24); // two minutes more
      expect(h.count(IncidentAction.touch), inInclusiveRange(1, 2));
    });
  });
}
