import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/evidence_status.dart';
import 'package:tuberya/core/detection/vibration_evidence.dart';
import 'package:tuberya/core/detection/vibration_policy.dart';
import 'package:tuberya/models/tdoa_live_state.dart';

import '../support/waveforms.dart';

final _t0 = DateTime.utc(2026, 11, 1, 2);

/// Feeds recordings 5 s apart and returns the evidence 3 s after the last
/// capture (the recording ends about 2 s after it starts).
class _Feed {
  _Feed({Map<String, Object?>? calibration})
    : feed = WaveformFeed(calibration: calibration);

  final WaveformFeed feed;
  final tracker = VibrationEvidenceTracker();
  DateTime at = _t0;

  WaveformUpdate observe({
    double? source = leakFromA,
    String? condition = rigCondition,
    String? filter = rigFilter,
    Duration after = const Duration(seconds: 5),
    int deviceOffsetMicros = 0,
  }) {
    at = at.add(after);
    return tracker.observe(
      feed.next(
        capturedAt: at,
        sourceFromA: source,
        condition: condition,
        filter: filter,
        deviceOffsetMicros: deviceOffsetMicros,
      ),
    );
  }

  VibrationEvidence evidence([Duration after = const Duration(seconds: 3)]) =>
      tracker.evidenceAt(at.add(after));

  VibrationEvidence run(int n, {double? source = leakFromA}) {
    for (var i = 0; i < n; i++) {
      observe(source: source);
    }
    return evidence();
  }
}

void main() {
  group('baselines', () {
    test('a missing baseline is reported, never filled in', () {
      final f = _Feed(calibration: rigCalibration(baselines: {}));
      final e = f.run(1);
      expect(e.vibration, EvidenceStatus.unavailable);
      expect(e.vibrationSummary, contains('no measured non-leak baseline'));
      expect(e.baseline, isNull);
    });

    test('no calibration node at all leaves V unavailable', () {
      final tracker = VibrationEvidenceTracker();
      final feed = WaveformFeed();
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: (feed..next(capturedAt: _t0))
            .state()
            .recording!
            .toContractJson(),
        calibrationValue: null,
      );
      tracker.observe(state);
      final e = tracker.evidenceAt(_t0.add(const Duration(seconds: 3)));
      expect(e.vibration, EvidenceStatus.unavailable);
      expect(e.tdoa, EvidenceStatus.unavailable);
    });

    test('a baseline for another operating condition does not apply', () {
      final f = _Feed();
      final e = (f..observe(condition: 'V3')).evidence();
      expect(e.vibration, EvidenceStatus.unavailable);
      expect(e.vibrationSummary, contains('"V3"'));
    });

    test('a recording without a declared condition cannot choose one', () {
      final f = _Feed();
      final e = (f..observe(condition: null)).evidence();
      expect(e.vibration, EvidenceStatus.unavailable);
      expect(e.vibrationSummary, contains('does not declare'));
    });

    for (final (name, entry, expected) in [
      ('filter', baselineEntry(filter: 'mpu6050_dlpf_44hz'), 'filter'),
      ('axis', baselineEntry(axis: 'x'), 'axis'),
      ('sample rate', baselineEntry(sampleRateHz: 500), 'sample rate'),
      ('window length', baselineEntry(sampleCount: 1024), 'window'),
    ]) {
      test('an incompatible $name makes the baseline unusable', () {
        final f = _Feed(
          calibration: rigCalibration(baselines: {rigCondition: entry}),
        );
        final e = f.run(1);
        expect(e.vibration, EvidenceStatus.unavailable);
        expect(e.vibrationSummary, contains(expected));
      });
    }

    test('a baseline with other processing is rejected when parsed', () {
      final setup = DetectionSetup.fromCalibrationValue(
        rigCalibration(
          baselines: {rigCondition: baselineEntry(processing: 'telemetry_rms')},
        ),
      );
      expect(setup.baselines, isEmpty);
      expect(setup.problems.single, contains('processing'));
    });

    test('pressure mean and deviation must come together', () {
      final parsed = OperatingBaseline.parse(
        rigCondition,
        baselineEntry(pressureSd: null),
      );
      expect(parsed.baseline, isNull);
      expect(parsed.problems.single, contains('together'));
    });

    test('a baseline without pressure still supports V', () {
      final f = _Feed(
        calibration: rigCalibration(
          baselines: {
            rigCondition: baselineEntry(pressureMean: null, pressureSd: null),
          },
        ),
      );
      final e = f.run(1);
      expect(e.vibration, EvidenceStatus.present);
      expect(e.baseline!.hasPressure, isFalse);
    });
  });

  group('policy', () {
    test('the proposed starting points are the documented values', () {
      const p = VibrationLeakPolicy.proposed;
      expect(p.minCorrelationScore, 0.60);
      expect(p.maxSecondaryPeakRatio, 0.80);
      expect(p.requiredRecordings, 3);
      expect(p.flowMinImbalanceLpm, 0.3);
      expect(p.flowMinImbalanceFraction, 0.10);
      expect(p.pressureMinDropPsi, 0.30);
      expect(p.pressureStdDevMultiplier, 3.0);
      expect(p.leakConfirmation, const Duration(seconds: 30));
      expect(p.corroboratedLeakConfirmation, const Duration(seconds: 15));
      expect(p.valveSettling, const Duration(seconds: 10));
      expect(p.acquisitionContinuityLimit, const Duration(seconds: 6));
      expect(p.isProvisional, isTrue);
      expect(p.validate(), isNull);
    });

    test('the location tolerance follows the rig resolution v / (2·fs)', () {
      // 500 m/s at 1 kHz: one sample moves the estimate 0.25 m.
      expect(
        VibrationLeakPolicy.proposed.locationToleranceMeters(1000, 500),
        closeTo(0.5, 1e-12),
      );
      const floor = VibrationLeakPolicy(locationToleranceMinMeters: 0.8);
      expect(floor.locationToleranceMeters(1000, 500), 0.8);
    });

    test('an invalid override falls back to the proposed policy', () {
      final setup = DetectionSetup.fromCalibrationValue(
        rigCalibration(policy: {'valve_settling_s': 2}),
      );
      expect(setup.policy.valveSettling, const Duration(seconds: 10));
      expect(setup.problems.join(), contains('valve_settling_s'));
    });

    test('a valid override is applied and stays provisional', () {
      final setup = DetectionSetup.fromCalibrationValue(
        rigCalibration(policy: {'min_correlation_score': 0.7}),
      );
      expect(setup.policy.minCorrelationScore, 0.7);
      expect(setup.policy.isProvisional, isTrue);
    });
  });

  group('V: abnormal vibration against each sensor\'s own P99', () {
    test('a correlated leak-like source exceeds both baselines', () {
      final e = _Feed().run(1);
      expect(e.vibration, EvidenceStatus.present);
      expect(e.exceedsA && e.exceedsB, isTrue);
      expect(e.recording!.recordingId, 'rec-1');
      expect(e.operatingCondition, rigCondition);
      expect(e.baseline!.baselineId, 'bl-v2-test');
    });

    test('noise only stays within the baseline', () {
      final e = _Feed().run(1, source: null);
      expect(e.vibration, EvidenceStatus.absent);
      expect(e.rmsA, lessThan(0.02));
    });

    test('one sensor above its own P99 is enough for V', () {
      final f = _Feed(
        calibration: rigCalibration(
          baselines: {rigCondition: baselineEntry(p99B: 5.0)},
        ),
      );
      final e = f.run(1);
      expect(e.vibration, EvidenceStatus.present);
      expect(e.exceedsA, isTrue);
      expect(e.exceedsB, isFalse);
    });

    test('an RMS equal to the P99 does not exceed it', () {
      final probe = _Feed().run(1, source: null);
      final f = _Feed(
        calibration: rigCalibration(
          baselines: {
            rigCondition: baselineEntry(p99A: probe.rmsA!, p99B: probe.rmsB!),
          },
        ),
      );
      expect(f.run(1, source: null).vibration, EvidenceStatus.absent);
      final above = _Feed(
        calibration: rigCalibration(
          baselines: {
            rigCondition: baselineEntry(
              p99A: probe.rmsA! * (1 - 1e-9),
              p99B: probe.rmsB!,
            ),
          },
        ),
      );
      expect(above.run(1, source: null).vibration, EvidenceStatus.present);
    });
  });

  group('T: reliable, confirmed TDOA', () {
    test('three consecutive consistent recordings confirm T', () {
      final f = _Feed();
      expect(f.run(1).tdoa, EvidenceStatus.absent);
      expect(f.run(1).tdoa, EvidenceStatus.absent);
      final e = f.run(1);
      expect(e.tdoa, EvidenceStatus.present);
      expect(e.tdoaRecordings.map((r) => r.recordingId), [
        'rec-1',
        'rec-2',
        'rec-3',
      ]);
      expect(e.locationFromAMeters, closeTo(leakFromA, 0.1));
      expect(e.locationSpreadMeters, lessThanOrEqualTo(0.5));
      expect(e.tdoaValidation, TdoaValidationStatus.awaitingHardwareValidation);
      expect(e.tdoaSummary, contains('not leak probability'));
    });

    test('a repeated recording or refresh never advances T', () {
      final f = _Feed();
      f.observe();
      for (var i = 0; i < 5; i++) {
        final update = f.tracker.observe(f.feed.state());
        expect(update.newRecording, isFalse);
      }
      expect(f.evidence().tdoaRecordings, hasLength(1));
      expect(f.evidence().tdoa, EvidenceStatus.absent);
    });

    test('an overlapping recording is not independent evidence', () {
      final f = _Feed()..run(2);
      // Captured 1 s after the previous start: the 2 s windows overlap.
      f.observe(after: const Duration(seconds: 1));
      final e = f.evidence();
      expect(e.vibration, EvidenceStatus.unavailable);
      expect(e.vibrationSummary, contains('overlaps'));
      expect(f.run(1).tdoa, EvidenceStatus.absent);
    });

    test('recordings too far apart are not consecutive', () {
      final f = _Feed()..run(2);
      f.observe(after: const Duration(seconds: 40));
      final e = f.evidence();
      expect(e.tdoa, EvidenceStatus.absent);
      expect(e.tdoaRecordings, hasLength(1));
      expect(e.diagnostics.join(), contains('not consecutive'));
    });

    test('a device clock restart breaks the sequence', () {
      final f = _Feed()..run(2);
      f.observe(deviceOffsetMicros: -60000000);
      final e = f.evidence();
      expect(e.tdoaRecordings, hasLength(1));
      expect(e.diagnostics.join(), contains('clock restarted'));
    });

    test('estimates that disagree restart confirmation', () {
      final f = _Feed()..run(2);
      final moved = f.run(1, source: 7.6);
      expect(moved.tdoa, EvidenceStatus.absent);
      expect(moved.tdoaRecordings, hasLength(1));
      expect(moved.diagnostics.join(), contains('consistency tolerance'));
    });

    test('a rejected recording clears the sequence', () {
      final f = _Feed()..run(2);
      final quiet = f.run(1, source: null);
      expect(quiet.tdoa, EvidenceStatus.absent);
      expect(quiet.tdoaSummary, contains('Low correlation'));
      expect(f.run(2).tdoa, EvidenceStatus.absent);
      expect(f.run(1).tdoa, EvidenceStatus.present);
    });

    test('the policy correlation minimum applies on top of the processor', () {
      final f = _Feed(
        calibration: rigCalibration(policy: {'min_correlation_score': 0.99}),
      );
      final e = f.run(3);
      expect(e.tdoa, EvidenceStatus.absent);
      expect(e.tdoaSummary, contains('below the 0.99 minimum'));
    });

    test('without calibration T is unavailable but V is still evaluated', () {
      final f = _Feed(calibration: rigCalibration(calibrated: false));
      final e = f.run(3);
      expect(e.tdoa, EvidenceStatus.unavailable);
      expect(e.tdoaSummary, contains('calibration required'));
      expect(e.vibration, EvidenceStatus.present);
      expect(e.locationFromAMeters, isNull);
    });
  });

  group('freshness, settling and setup changes', () {
    test('a stale recording is unavailable for a later reading', () {
      final f = _Feed()..run(3);
      final e = f.evidence(const Duration(seconds: 40));
      expect(e.vibration, EvidenceStatus.unavailable);
      expect(e.tdoa, EvidenceStatus.unavailable);
      expect(e.vibrationSummary, contains('freshness'));
    });

    test('a recording far ahead of the reading is not fresh either', () {
      final f = _Feed()..run(1);
      final e = f.tracker.evidenceAt(f.at.subtract(const Duration(minutes: 1)));
      expect(e.vibration, EvidenceStatus.unavailable);
    });

    test('a declared condition change settles for 10 s and restarts', () {
      final f = _Feed(
        calibration: rigCalibration(
          baselines: {
            rigCondition: baselineEntry(),
            'V3': baselineEntry(id: 'bl-v3-test', condition: 'V3'),
          },
        ),
      )..run(3);
      final update = f.observe(condition: 'V3');
      expect(update.restart, isTrue);
      final e = f.evidence();
      expect(
        e.settlingUntil!.isAtSameMomentAs(
          f.at.add(const Duration(seconds: 10)),
        ),
        isTrue,
      );
      expect(e.baseline!.baselineId, 'bl-v3-test');
      expect(e.tdoaRecordings, hasLength(1));
    });

    test('a calibration change restarts and never reuses a recording', () {
      final f = _Feed()..run(3);
      f.feed.calibration = rigCalibration(
        baselines: {rigCondition: baselineEntry(p99A: 0.021)},
      );
      final update = f.tracker.observe(f.feed.state());
      expect(update.restart, isTrue);
      expect(update.newRecording, isFalse);
      expect(f.evidence().vibration, EvidenceStatus.unavailable);
      expect(f.run(1).tdoaRecordings, hasLength(1));
    });

    test('an interruption drops evidence but remembers seen recordings', () {
      final f = _Feed()..run(3);
      f.tracker.interrupt();
      expect(f.evidence().vibration, EvidenceStatus.unavailable);
      expect(f.tracker.observe(f.feed.state()).newRecording, isFalse);
    });

    test('incompatible uploads interrupt the sequence', () {
      final f = _Feed()..run(2);
      f.tracker.observe(
        TdoaLiveState.fromSnapshots(
          recordingValue: {'schema_version': 1},
          calibrationValue: rigCalibration(),
        ),
      );
      expect(f.evidence().vibration, EvidenceStatus.unavailable);
      expect(f.run(1).tdoaRecordings, hasLength(1));
    });
  });
}
