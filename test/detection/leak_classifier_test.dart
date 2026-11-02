import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/detection/flow_interval.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/core/detection/vibration_evidence.dart';
import 'package:tuberya/core/detection/vibration_policy.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

import '../support/frames.dart';

final _config = DetectionConfig.defaults('household-1');

/// Pressure values chosen to be exact in binary: mean 1.5 PSI, σ 0.125 PSI,
/// so the threshold is max(0.30, 3 × 0.125) = 0.375 PSI.
OperatingBaseline _baseline({double? mean = 1.5, double? sd = 0.125}) =>
    OperatingBaseline(
      baselineId: 'bl-test',
      operatingCondition: 'V2',
      deviceId: 'simulator',
      sensorAId: 'a',
      sensorBId: 'b',
      axis: 'z',
      sampleRateHz: 1000,
      sampleCount: 2048,
      accelFilter: 'f',
      rmsP99A: 0.02,
      rmsP99B: 0.02,
      recordingCount: 30,
      pressureMeanPsi: mean,
      pressureStdDevPsi: sd,
    );

const _p = EvidenceStatus.present;
const _a = EvidenceStatus.absent;
const _u = EvidenceStatus.unavailable;

VibrationEvidence _waves({
  EvidenceStatus v = _p,
  EvidenceStatus t = _p,
  OperatingBaseline? baseline,
  bool noBaseline = false,
  String? condition = 'V2',
}) => VibrationEvidence(
  vibration: v,
  vibrationSummary: 'V: $v',
  tdoa: t,
  tdoaSummary: 'T: $t',
  policy: VibrationLeakPolicy.proposed,
  baseline: noBaseline ? null : baseline ?? _baseline(),
  operatingCondition: condition,
  setupVersion: 'vib-test',
);

/// Two frames exactly one minute apart, so interval averages equal the
/// cumulative-total deltas with no rounding.
Classification _classify({
  double inlet = 5,
  double outlet = 5,
  double? pressurePsi = 1.5,
  bool pressureAvailable = true,
  double? vibrationA = 0.2,
  VibrationEvidence? waves,
  bool firstFrame = false,
  DateTime? at,
}) {
  final end = at ?? daytime;
  final start = end.subtract(const Duration(minutes: 1));
  PipeTelemetry frame(DateTime t, int uptime, double inTotal, double out) =>
      PipeTelemetry.fromSnapshotValue(
        firmwareFrame(
          at: t,
          uptimeMs: uptime,
          inletTotal: inTotal,
          outletTotal: out,
          pressurePsi: pressurePsi,
          pressureAvailable: pressureAvailable,
          vibrationA: vibrationA,
        ),
      )!;
  final first = frame(start, 60000, 100, 100);
  final second = frame(end, 120000, 100 + inlet, 100 + outlet);
  final flow = firstFrame
      ? const FlowInterval.unavailable(FlowIntervalStatus.firstFrame)
      : FlowInterval.derive(
          first,
          second,
          maxInterval: const Duration(minutes: 2),
        );
  return LeakClassifier.classify(
    frame: second,
    flow: flow,
    config: _config,
    observedAt: second.recordedAt!,
    vibration: waves ?? _waves(),
  );
}

EvidenceStatus _status(Classification c, EvidenceModality m) =>
    c.finding(m).status;

void main() {
  group('factor combinations', () {
    // inlet 6 / outlet 4 is flow loss; 5 / 5 is balanced. 1.0 PSI is a
    // 0.5 PSI drop below the 1.5 PSI baseline; 1.5 PSI is none.
    final cases =
        <
          (
            String,
            EvidenceStatus,
            EvidenceStatus,
            bool,
            bool,
            DetectionOutcome,
            MonitoringLevel,
          )
        >[
          (
            'V+T+F+P',
            _p,
            _p,
            true,
            true,
            DetectionOutcome.leakCorroborated,
            MonitoringLevel.leakDetected,
          ),
          (
            'V+T+F',
            _p,
            _p,
            true,
            false,
            DetectionOutcome.leakFlowSupported,
            MonitoringLevel.leakDetected,
          ),
          (
            'V+T+P',
            _p,
            _p,
            false,
            true,
            DetectionOutcome.suspectPressureSupported,
            MonitoringLevel.suspect,
          ),
          (
            'V+T',
            _p,
            _p,
            false,
            false,
            DetectionOutcome.suspectVibrationTdoa,
            MonitoringLevel.suspect,
          ),
          (
            'V, T rejected, F+P',
            _p,
            _a,
            true,
            true,
            DetectionOutcome.suspectFlowLoss,
            MonitoringLevel.suspect,
          ),
          (
            'V, T unavailable',
            _p,
            _u,
            false,
            false,
            DetectionOutcome.vibrationAnomaly,
            MonitoringLevel.vibrationAnomaly,
          ),
          (
            'F only',
            _a,
            _a,
            true,
            false,
            DetectionOutcome.suspectFlowLoss,
            MonitoringLevel.suspect,
          ),
          (
            'P only',
            _a,
            _a,
            false,
            true,
            DetectionOutcome.hydraulicWarning,
            MonitoringLevel.hydraulicWarning,
          ),
          (
            'T without V',
            _a,
            _p,
            false,
            false,
            DetectionOutcome.normal,
            MonitoringLevel.normal,
          ),
          (
            'nothing abnormal',
            _a,
            _a,
            false,
            false,
            DetectionOutcome.normal,
            MonitoringLevel.normal,
          ),
        ];
    for (final (name, v, t, flowLoss, drop, outcome, level) in cases) {
      test('$name → ${outcome.rule}', () {
        final c = _classify(
          inlet: flowLoss ? 6 : 5,
          outlet: flowLoss ? 4 : 5,
          pressurePsi: drop ? 1.0 : 1.5,
          waves: _waves(v: v, t: t),
        );
        expect(c.outcome, outcome);
        expect(c.level, level);
      });
    }

    test('the corroborated rule is the 15 s rule, the flow rule 30 s', () {
      expect(
        _classify(inlet: 6, outlet: 4, pressurePsi: 1.0).leakRule,
        LeakRule.hydraulicCorroborated,
      );
      expect(_classify(inlet: 6, outlet: 4).leakRule, LeakRule.flowSupported);
      expect(_classify(pressurePsi: 1.0).leakRule, LeakRule.none);
    });

    test('no waveforms with flow loss is a Suspected Leak, never more', () {
      final c = _classify(
        inlet: 6,
        outlet: 4,
        pressurePsi: 1.0,
        waves: VibrationEvidence.unavailable('no recording.'),
      );
      expect(c.level, MonitoringLevel.suspect);
      expect(c.outcome.rule, 'F');
      expect(c.leakRule, LeakRule.none);
      expect(c.headline, contains('not Leak Detected'));
    });

    test('pressure drop alone stays a hydraulic warning', () {
      final c = _classify(
        pressurePsi: 1.0,
        waves: _waves(v: _a, t: _a),
      );
      expect(c.level, MonitoringLevel.hydraulicWarning);
      expect(c.level.isAdvisory, isTrue);
    });

    test('no waveforms and no hydraulic anomaly is Insufficient Data', () {
      final c = _classify(
        waves: VibrationEvidence.unavailable('no recording.'),
      );
      expect(c.level, MonitoringLevel.insufficientData);
      expect(c.availability, DataAvailability.insufficient);
      expect(c.missingEvidence.join(), contains('no recording'));
    });

    test('V + T before the first flow interval is Suspected, not a leak', () {
      final c = _classify(inlet: 6, outlet: 4, firstFrame: true);
      expect(_status(c, EvidenceModality.flowBalance), _u);
      expect(c.level, MonitoringLevel.suspect);
    });
  });

  group('F: flow imbalance', () {
    test('the 0.3 L/min floor applies at low flow', () {
      // 1.5 − 1.25 = 0.25: above 10 % of inlet (0.15) but under 0.3.
      final c = _classify(
        inlet: 1.5,
        outlet: 1.25,
        waves: _waves(v: _a, t: _a),
      );
      expect(_status(c, EvidenceModality.flowBalance), _a);
      final over = _classify(inlet: 1.5, outlet: 1.125, waves: _waves(v: _a));
      expect(_status(over, EvidenceModality.flowBalance), _p);
    });

    test('exactly 10 % of inlet is not more than 10 %', () {
      // 10 − 9 = 1.0 = 10 % of 10: above 0.3 L/min but not above 10 %.
      final c = _classify(inlet: 10, outlet: 9);
      expect(_status(c, EvidenceModality.flowBalance), _a);
      final over = _classify(inlet: 10, outlet: 8.875);
      expect(_status(over, EvidenceModality.flowBalance), _p);
      expect(over.finding(EvidenceModality.flowBalance).threshold, 1.0);
    });

    test('the 10 % term uses inlet flow', () {
      // 20 − 18 = 2 L/min: 10 % of inlet is 2.0, so it is not exceeded.
      final c = _classify(inlet: 20, outlet: 18);
      expect(_status(c, EvidenceModality.flowBalance), _a);
    });

    test('flows are interval averages on the board uptime clock', () {
      final c = _classify(inlet: 6, outlet: 4);
      expect(c.readings.flowBasis, contains('board uptime'));
      expect(c.readings.inletLpm, 6);
      expect(c.readings.outletLpm, 4);
    });

    test('outlet zero while the inlet flows is reported as ambiguous', () {
      final c = _classify(inlet: 6, outlet: 0);
      expect(
        _status(c, EvidenceModality.flowBalance),
        EvidenceStatus.ambiguous,
      );
      expect(c.diagnostics.join(), contains('disconnected outlet sensor'));
      expect(c.level, MonitoringLevel.suspect, reason: 'not promoted');
      final noV = _classify(
        inlet: 6,
        outlet: 0,
        waves: _waves(v: _a, t: _a),
      );
      expect(noV.level, MonitoringLevel.hydraulicWarning);
    });

    test('outlet exceeding inlet is a sensor or calibration warning', () {
      final c = _classify(
        inlet: 4,
        outlet: 6,
        waves: _waves(v: _a, t: _a),
      );
      expect(
        _status(c, EvidenceModality.flowBalance),
        EvidenceStatus.inconsistent,
      );
      expect(c.diagnostics.join(), contains('sensor or calibration warning'));
      expect(c.level, MonitoringLevel.normal);
    });

    test('inactive hours do not loosen the vibration-led thresholds', () {
      // 0.5 L/min is exactly 10 % of inlet: not above 10 %, which inactive
      // hours do not halve.
      final night = _classify(at: nighttime, inlet: 5, outlet: 4.5);
      expect(night.inactiveHours, isTrue);
      expect(_status(night, EvidenceModality.flowBalance), _a);
    });
  });

  group('P: pressure drop against the condition baseline', () {
    test('3σ sets the threshold when it is above 0.30 PSI', () {
      final at = _classify(pressurePsi: 1.125);
      expect(_status(at, EvidenceModality.pressureDrop), _a);
      expect(at.finding(EvidenceModality.pressureDrop).threshold, 0.375);
      final over = _classify(pressurePsi: 1.0);
      expect(_status(over, EvidenceModality.pressureDrop), _p);
    });

    test('0.30 PSI sets the threshold when 3σ is smaller', () {
      final waves = _waves(baseline: _baseline(sd: 0.0625));
      final c = _classify(pressurePsi: 1.25, waves: waves);
      expect(c.finding(EvidenceModality.pressureDrop).threshold, 0.30);
      expect(_status(c, EvidenceModality.pressureDrop), _a);
      expect(
        _status(
          _classify(pressurePsi: 1.0, waves: waves),
          EvidenceModality.pressureDrop,
        ),
        _p,
      );
    });

    test('without a baseline pressure is unavailable evidence', () {
      final c = _classify(
        pressurePsi: 0.5,
        waves: _waves(noBaseline: true, condition: null),
      );
      expect(_status(c, EvidenceModality.pressureDrop), _u);
      expect(
        c.missingEvidence.join(),
        contains('operating condition is unknown'),
      );
    });

    test('a baseline without measured pressure is unavailable evidence', () {
      final c = _classify(
        pressurePsi: 0.5,
        waves: _waves(baseline: _baseline(mean: null, sd: null)),
      );
      expect(_status(c, EvidenceModality.pressureDrop), _u);
    });

    test('the legacy 70 PSI placeholder is never used', () {
      final c = _classify(
        pressurePsi: 50,
        waves: _waves(v: _a, t: _a, noBaseline: true),
      );
      expect(_status(c, EvidenceModality.pressureDrop), _u);
      expect(c.level, MonitoringLevel.normal);
      expect(c.readings.pressureDropPsi, isNull);
    });

    test('zero at the transmitter clamp floor is ambiguous', () {
      final c = _classify(pressurePsi: 0);
      expect(
        _status(c, EvidenceModality.pressureDrop),
        EvidenceStatus.ambiguous,
      );
      expect(c.diagnostics.join(), contains('clamp floor'));
      expect(c.level, MonitoringLevel.suspect, reason: 'V + T only');
    });

    test('a pressure sensor reported unavailable is unavailable', () {
      final c = _classify(pressureAvailable: false);
      expect(_status(c, EvidenceModality.pressureDrop), _u);
    });
  });

  group('telemetry RMS is never vibration evidence', () {
    test('a high 5 s summary RMS without waveforms is not V', () {
      final c = _classify(
        vibrationA: 5.0,
        waves: VibrationEvidence.unavailable('no recording.'),
      );
      expect(_status(c, EvidenceModality.vibration), _u);
      expect(c.level, MonitoringLevel.insufficientData);
      expect(c.readings.vibrationARmsMs2, 5.0, reason: 'kept for display');
    });
  });

  group('provenance', () {
    test('records versions, factors and every threshold used', () {
      final c = _classify(inlet: 6, outlet: 4, pressurePsi: 1.0);
      expect(c.algorithmVersion, 'vibration-tdoa-v1');
      expect(c.configVersion, startsWith('cfg-'));
      expect(c.policyVersion, 'vib-test');
      expect(c.evidence.map((e) => e.modality), EvidenceModality.values);
      expect(c.factorThresholds, containsPair('flow_min_imbalance_lpm', 0.3));
      expect(
        c.factorThresholds,
        containsPair('pressure_drop_threshold_psi', 0.375),
      );
      expect(c.factorThresholds, containsPair('waveform_rms_p99_a_m_s2', 0.02));
      expect(c.factorThresholds, containsPair('min_correlation_score', 0.6));
      expect(
        c.factorThresholds,
        containsPair('corroborated_leak_confirmation_s', 15),
      );
      expect(c.reasons.last, contains('not values validated on the rig'));
      expect(c.availability, DataAvailability.complete);
    });
  });
}
