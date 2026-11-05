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
import '../support/rig.dart';
import '../support/waveforms.dart';

/// Index of the first result with [action], or -1.
int _first(List<EngineResult> results, IncidentAction action) =>
    results.indexWhere((r) => r.decision.action == action);

void main() {
  group('vibration-led rules', () {
    test('V + T + F + P confirms Leak Detected after 15 s', () {
      final h = Rig();
      final results = h.corroborated(6);
      // Frames 0–3 span 15 s of acquisition time; the edge is on frame 3.
      expect(_first(results, IncidentAction.create), 3);
      expect(results[3].decision.isLeak, isTrue);
      expect(results[3].step!.leakRule, LeakRule.hydraulicCorroborated);
      expect(results[3].snapshot.display, MonitoringDisplay.leakDetected);
      expect(results[2].snapshot.display, MonitoringDisplay.confirming);
      expect(results[2].snapshot.requiredDuration, const Duration(seconds: 15));
      h.corroborated(20);
      expect(h.created, 1, reason: 'one incident per segment');
      expect(h.notifications, 1);
    });

    test('V + T + F confirms Leak Detected after 30 s, not 15 s', () {
      final h = Rig();
      final results = h.flowLeak(8);
      expect(_first(results, IncidentAction.create), 6);
      expect(results[6].decision.isLeak, isTrue);
      expect(results[6].step!.leakRule, LeakRule.flowSupported);
      expect(results[3].snapshot.display, MonitoringDisplay.confirming);
      expect(results[3].snapshot.requiredDuration, const Duration(seconds: 30));
    });

    test('switching to the 15 s rule does not reuse time without P', () {
      final h = Rig();
      h.flowLeak(2); // 5 s of V + T + F
      final corroborated = h.corroborated(5);
      // Pressure support starts here, so 15 s more are needed: frame 3.
      // Reusing the earlier time would have confirmed on frame 1.
      expect(_first(corroborated, IncidentAction.create), 3);
      expect(corroborated[3].step!.leakRule, LeakRule.hydraulicCorroborated);
    });

    test('V + T sustained is a Suspected Leak that escalates with F', () {
      final h = Rig();
      final suspect = h.suspect(8);
      expect(_first(suspect, IncidentAction.create), 6);
      expect(suspect[6].decision.isLeak, isFalse);
      expect(suspect[6].snapshot.display, MonitoringDisplay.suspect);
      final leak = h.corroborated(5);
      expect(h.count(IncidentAction.escalate), 1);
      expect(_first(leak, IncidentAction.escalate), 3);
      expect(h.created, 1);
      expect(h.open!.isLeak, isTrue);
    });

    test('V + T + P stays a Suspected Leak however long it lasts', () {
      final h = Rig();
      final results = h.pressureSupported(40);
      expect(h.created, 1);
      expect(h.open!.isLeak, isFalse);
      expect(results.last.classification!.outcome.rule, 'V+T+P');
      expect(h.count(IncidentAction.escalate), 0);
    });

    test('abnormal vibration without TDOA is an advisory, no incident', () {
      final h = Rig(calibration: rigCalibration(calibrated: false));
      final results = h.run(10);
      expect(results.last.snapshot.display, MonitoringDisplay.vibrationAnomaly);
      expect(
        results.last.classification!.headline,
        contains('localization unavailable'),
      );
      expect(h.created, 0);
    });

    test('sustained flow loss is a Suspected Leak that never escalates', () {
      final h = Rig();
      final results = h.hydraulic(8);
      expect(_first(results, IncidentAction.create), 6);
      expect(results[6].decision.isLeak, isFalse);
      expect(results[6].classification!.outcome.rule, 'F');
      expect(results[6].snapshot.display, MonitoringDisplay.suspect);
      h.hydraulic(30);
      expect(h.created, 1);
      expect(h.count(IncidentAction.escalate), 0);
    });

    test('without waveforms the leak pipe is a Suspected Leak by flow', () {
      final h = Rig(primed: false);
      final results = h.run(12, wave: false, inlet: 6, outlet: 4);
      expect(results.last.snapshot.display, MonitoringDisplay.suspect);
      expect(
        results.last.classification!.missingEvidence.join(),
        contains('no paired waveform recording'),
      );
      expect(h.created, 1);
      expect(h.open!.isLeak, isFalse);
    });

    test('pressure drop alone is a hydraulic warning, no incident', () {
      final h = Rig();
      final results = h.run(10, source: null, pressure: rigPressureDrop);
      expect(results.last.snapshot.display, MonitoringDisplay.hydraulicWarning);
      expect(h.created, 0);
    });

    test('without waveforms the non-leak pipe is Insufficient Data', () {
      final h = Rig(primed: false);
      final results = h.run(6, wave: false);
      expect(results.last.snapshot.display, MonitoringDisplay.insufficientData);
    });

    test('a high telemetry RMS summary alone raises nothing', () {
      final h = Rig(primed: false);
      for (var i = 0; i < 10; i++) {
        h.feed(h.seq.next(inlet: 5, outlet: 5, vibrationA: 9.0));
      }
      expect(h.engine.snapshot.display, MonitoringDisplay.insufficientData);
      expect(h.created, 0);
    });
  });

  group('timer interruptions', () {
    test('a stale recording interrupts confirmation', () {
      final h = Rig();
      h.corroborated(2);
      // Frames keep arriving but no new recording is uploaded.
      final stale = h.run(5, wave: false, inlet: 6, outlet: 4, pressure: 0.5);
      expect(
        stale.last.classification!.vibration.vibration,
        EvidenceStatus.unavailable,
      );
      expect(
        stale.last.snapshot.display,
        isNot(MonitoringDisplay.leakDetected),
      );
      expect(h.decisions.where((d) => d.isLeak), isEmpty);
    });

    test('a repeated recording does not advance TDOA confirmation', () {
      final h = Rig(primed: false);
      h.step(wave: false);
      final first = h.waves.next(
        capturedAt: h.seq.at.add(const Duration(seconds: 2)),
      );
      for (var i = 0; i < 2; i++) {
        h.engine.observeWaveforms(first, now: h.seq.at);
        h.feed(h.seq.next(inlet: 6, outlet: 4, pressurePsi: 0.5));
        final c = h.engine.snapshot.classification!;
        expect(c.vibration.tdoa, EvidenceStatus.absent);
        expect(c.vibration.tdoaRecordings, hasLength(1));
      }
      h.engine.observeWaveforms(first, now: h.seq.at);
      h.feed(h.seq.next(inlet: 6, outlet: 4, pressurePsi: 0.5));
      expect(
        h.engine.snapshot.classification!.vibration.vibration,
        EvidenceStatus.unavailable,
        reason: 'one recording is not fresh for long',
      );
      expect(h.created, 0);
    });

    test('an acquisition gap above 6 s breaks the streak', () {
      final h = Rig();
      h.corroborated(2);
      // One missed frame: the board uptime jumps 10 s.
      final gap = h.corroborated(1).single;
      expect(gap.flow!.status, FlowIntervalStatus.derived);
      final late = h
          .run(
            1,
            inlet: 6,
            outlet: 4,
            pressure: 0.5,
            step: const Duration(seconds: 10),
          )
          .single;
      expect(late.flow!.status, FlowIntervalStatus.gap);
      final after = h.corroborated(3);
      expect(h.created, 0, reason: 'only 10 s since the gap');
      expect(after.last.step!.corroboratedFor, const Duration(seconds: 10));
    });

    test('confirmation is measured on acquisition time, not upload time', () {
      final h = Rig();
      // Uploads arrive late and bunched; the board's uptime advances 5 s
      // per frame. 15 s of acquisition confirms the corroborated rule.
      final base = h.seq.at;
      final arrivals = [9, 11, 12, 20];
      EngineResult? last;
      for (var i = 0; i < arrivals.length; i++) {
        final captured = base.add(Duration(seconds: 5 * i + 2));
        h.engine.observeWaveforms(
          h.waves.next(capturedAt: captured),
          now: captured.add(const Duration(seconds: 3)),
        );
        final map = h.seq.nextMap(inlet: 6, outlet: 4, pressurePsi: 0.5);
        map['timestamp'] = base
            .add(Duration(seconds: arrivals[i]))
            .millisecondsSinceEpoch;
        last = h.feed(PipeTelemetry.fromSnapshotValue(map)!);
      }
      expect(last!.step!.corroboratedFor, const Duration(seconds: 15));
      expect(h.created, 1);
    });

    test('a board reboot breaks the streak and the counters restart', () {
      final h = Rig();
      h.corroborated(3);
      h.seq.reboot();
      final rebooted = h.corroborated(1).single;
      expect(rebooted.flow!.status, FlowIntervalStatus.reboot);
      expect(h.created, 0);
      h.corroborated(4);
      expect(h.created, 1, reason: 'sustained again after the reboot');
    });

    test('a changed baseline restarts confirmation', () {
      final h = Rig();
      h.corroborated(3);
      h.waves.calibration = rigCalibration(
        baselines: {rigCondition: baselineEntry(id: 'bl-v2-remeasured')},
      );
      h.engine.observeWaveforms(h.waves.state(), now: h.seq.at);
      final after = h.corroborated(3);
      expect(h.created, 0);
      expect(
        after.last.classification!.vibration.baseline!.baselineId,
        'bl-v2-remeasured',
      );
    });

    test('a declared valve movement settles 10 s before counting', () {
      final h = Rig(
        calibration: rigCalibration(
          baselines: {
            rigCondition: baselineEntry(),
            'V3': baselineEntry(id: 'bl-v3', condition: 'V3'),
          },
        ),
      );
      h.corroborated(2);
      final moved = [
        for (var i = 0; i < 3; i++)
          h.step(inlet: 6, outlet: 4, pressure: 0.5, condition: 'V3'),
      ];
      expect(moved.first.snapshot.settling, isTrue);
      expect(moved.first.step, isNull, reason: 'not counted');
      expect(moved[2].snapshot.settling, isFalse);
      expect(h.created, 0);
    });
  });

  group('delivery robustness', () {
    test('replaying one frame does not count as three readings', () {
      final h = Rig();
      final frame = h.seq.next(inlet: 6, outlet: 4);
      expect(h.feed(frame).verdict, FrameVerdict.accepted);
      expect(h.feed(frame).verdict, FrameVerdict.duplicate);
      expect(h.feed(frame).verdict, FrameVerdict.duplicate);
      expect(h.engine.snapshot.acceptedFrames, 2, reason: 'plus the primer');
      expect(h.created, 0);
    });

    test('a late older frame does not erase newer progress', () {
      final h = Rig();
      final old = h.seq.next(inlet: 5, outlet: 5);
      h.feed(old);
      final late = PipeTelemetry.fromSnapshotValue(
        firmwareFrame(
          at: old.recordedAt!.subtract(const Duration(seconds: 1)),
          uptimeMs: 1000,
          inletTotal: 0,
          outletTotal: 0,
        ),
      )!;
      h.suspect(3);
      expect(h.feed(late).verdict, FrameVerdict.outOfOrder);
      h.suspect(4);
      expect(h.created, 1);
    });

    test('an empty object is not a healthy normal frame', () {
      final h = Rig();
      final result = h.feed(
        PipeTelemetry.fromSnapshotValue(<String, Object?>{})!,
        now: daytime,
      );
      expect(result.verdict, FrameVerdict.undated);
      expect(result.classification, isNull);
    });

    test('stale frames are shown as stale and never classified', () {
      final h = Rig();
      final frame = h.seq.next(inlet: 6, outlet: 4);
      final result = h.feed(
        frame,
        now: frame.recordedAt!.add(const Duration(minutes: 5)),
      );
      expect(result.verdict, FrameVerdict.stale);
      expect(result.snapshot.display, MonitoringDisplay.stale);
      expect(result.classification, isNull);
    });

    test('a long telemetry outage breaks a sustained streak', () {
      final h = Rig();
      h.suspect(5);
      final late = h.run(1, step: const Duration(hours: 1)).single;
      expect(late.flow!.status, FlowIntervalStatus.gap);
      h.suspect(3);
      expect(h.created, 0, reason: 'an hour apart is not sustained');
    });
  });

  group('refresh, restart and configuration', () {
    test('refreshing never advances a sustained streak', () {
      final h = Rig();
      final last = h.suspect(3).last.snapshot;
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
      final h = Rig();
      h.suspect(5); // 20 s of a 30 s streak
      h.engine = MonitoringEngine(
        config: rigDefaults,
        startedAt: h.seq.at,
        armed: h.engine.armed,
      );
      h.suspect(4);
      expect(h.created, 0, reason: 'a new engine needs three recordings');
    });

    test('a configuration change restarts the streak', () {
      final h = Rig();
      h.suspect(5);
      h.engine.updateConfig(
        rigDefaults.copyWith(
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
      final h = Rig();
      h.suspect(5);
      h.engine.updateConfig(DetectionConfig.defaults('household-1'), h.seq.at);
      h.suspect(2);
      expect(h.created, 1);
    });

    test('the settling window shows readings without counting them', () {
      final h = Rig(
        config: rigDefaults.copyWith(
          settings: DetectionSettings.defaults.copyWith(
            settlingWindow: const Duration(seconds: 25),
          ),
        ),
      );
      final early = h.suspect(2);
      expect(early.last.snapshot.settling, isTrue);
      expect(early.last.classification!.level, MonitoringLevel.suspect);
      h.suspect(6);
      expect(h.created, 0, reason: 'only 20 s counted after settling');
      h.suspect(2);
      expect(h.created, 1);
    });

    test('pausing and resuming interrupts the streak', () {
      final h = Rig();
      h.suspect(5);
      h.engine.interrupt(h.seq.at, connection: MonitoringConnection.paused);
      expect(h.engine.snapshot.display, MonitoringDisplay.paused);
      h.suspect(3);
      expect(h.created, 0);
    });
  });

  group('resolution, recovery and rearm', () {
    test('resolving during an unchanged condition does not re-alert', () {
      final h = Rig();
      h.suspect(7);
      expect(h.created, 1);
      h.resolve();
      h.suspect(30);
      expect(h.created, 1);
    });

    test('a brief recovery is not enough to rearm', () {
      final h = Rig();
      h.suspect(7);
      h.resolve();
      h.normal(6); // 30 s < 60 s rearm
      h.suspect(9); // two frames to rebuild three TDOA recordings
      expect(h.created, 1);
    });

    test('after a full recovery the condition may raise a new incident', () {
      final h = Rig();
      h.suspect(7);
      h.resolve();
      h.normal(14); // > 60 s of normal readings
      h.suspect(9); // two frames to rebuild three TDOA recordings
      expect(h.created, 2);
    });

    test('advisory readings are not a recovery', () {
      final h = Rig();
      h.suspect(7);
      h.resolve();
      h.hydraulic(20);
      h.suspect(9); // two frames to rebuild three TDOA recordings
      expect(h.created, 1);
    });

    test('a return after recovery while still open is one recurrence', () {
      final h = Rig();
      h.suspect(7);
      h.normal(14);
      h.suspect(9); // two frames to rebuild three TDOA recordings
      expect(h.created, 1);
      expect(h.count(IncidentAction.recur), 1);
      h.suspect(20);
      expect(h.count(IncidentAction.recur), 1);
      expect(h.notifications, 2);
    });

    test('a return without recovery only refreshes the open incident', () {
      final h = Rig();
      h.suspect(7);
      h.normal(3);
      h.suspect(15);
      expect(h.count(IncidentAction.recur), 0);
      expect(h.count(IncidentAction.touch), greaterThan(0));
      expect(h.notifications, 1);
    });

    test('worsening to Leak Detected after a resolved suspect opens anew', () {
      final h = Rig();
      h.suspect(7);
      h.resolve();
      h.corroborated(5);
      expect(h.created, 2);
      expect(h.open!.isLeak, isTrue);
    });

    test('telemetry loss and valve closure never resolve an incident', () {
      final h = Rig();
      h.corroborated(5);
      final open = h.open;
      // The valve closes: no flow, no vibration source.
      h.normal(30);
      h.run(1, wave: false, step: const Duration(hours: 2));
      h.engine.refresh(h.seq.at.add(const Duration(hours: 1)));
      expect(h.open!.id, open!.id);
      expect(h.engine.snapshot.display, MonitoringDisplay.stale);
    });

    test('touch updates are throttled to avoid a write per frame', () {
      final h = Rig();
      h.suspect(7);
      h.suspect(24); // two minutes more
      expect(h.count(IncidentAction.touch), inInclusiveRange(1, 2));
    });
  });
}
