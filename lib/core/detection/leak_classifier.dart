import 'dart:math' as math;

import '../../models/pipe_telemetry.dart';
import 'detection_config.dart';
import 'evidence_status.dart';
import 'flow_interval.dart';
import 'measurement.dart';
import 'vibration_evidence.dart';
import 'vibration_policy.dart';

export 'evidence_status.dart';

/// The classification of one reading.
///
/// [suspect] and [leakDetected] can open incidents. [hydraulicWarning] and
/// [vibrationAnomaly] are advisory: they are shown but never open, escalate
/// or resolve an incident.
enum MonitoringLevel {
  normal,
  hydraulicWarning,
  vibrationAnomaly,
  suspect,
  leakDetected,
  insufficientData,
}

extension MonitoringLevelLabel on MonitoringLevel {
  String get label => switch (this) {
    MonitoringLevel.normal => 'Normal',
    MonitoringLevel.hydraulicWarning => 'Hydraulic Warning',
    MonitoringLevel.vibrationAnomaly => 'Vibration Anomaly',
    MonitoringLevel.suspect => 'Suspected Leak',
    MonitoringLevel.leakDetected => 'Leak Detected',
    MonitoringLevel.insufficientData => 'Insufficient Data',
  };

  /// A level that can open or escalate an incident.
  bool get isAbnormal =>
      this == MonitoringLevel.suspect || this == MonitoringLevel.leakDetected;

  /// A shown-but-not-incident level.
  bool get isAdvisory =>
      this == MonitoringLevel.hydraulicWarning ||
      this == MonitoringLevel.vibrationAnomaly;
}

/// Which combination of factors produced a reading's level.
enum DetectionOutcome {
  /// V + T + F + P: Leak Detected with hydraulic corroboration (15 s rule).
  leakCorroborated('V+T+F+P'),

  /// V + T + F: Leak Detected (30 s rule).
  leakFlowSupported('V+T+F'),

  /// V + T + P without flow loss: Suspected Leak, not promoted.
  suspectPressureSupported('V+T+P'),

  /// V + T without hydraulic support: Suspected Leak.
  suspectVibrationTdoa('V+T'),

  /// Flow loss without reliable V + T (team decision, 1 Nov 2026): Suspected
  /// Leak, never promoted to Leak Detected.
  suspectFlowLoss('F'),

  /// V without reliable TDOA or flow loss: localization unavailable.
  vibrationAnomaly('V'),

  /// A pressure drop or an ambiguous zero-outlet flow reading, without V
  /// or flow loss.
  hydraulicWarning('F/P'),
  normal('none'),
  insufficientData('unavailable');

  const DetectionOutcome(this.rule);

  /// The factor rule, recorded with incidents.
  final String rule;
}

/// The leak rule a Leak Detected reading satisfies, which decides how long
/// it must be sustained.
enum LeakRule {
  none,

  /// V + T + F: [VibrationLeakPolicy.leakConfirmation].
  flowSupported,

  /// V + T + F + P: [VibrationLeakPolicy.corroboratedLeakConfirmation].
  hydraulicCorroborated,
}

/// The four factors. The two vibration sensors feed V and T together.
enum EvidenceModality { vibration, tdoa, flowBalance, pressureDrop }

extension EvidenceModalityLabel on EvidenceModality {
  String get label => switch (this) {
    EvidenceModality.vibration => 'V — Abnormal vibration (waveforms)',
    EvidenceModality.tdoa => 'T — Reliable TDOA',
    EvidenceModality.flowBalance => 'F — Flow imbalance (inlet − outlet)',
    EvidenceModality.pressureDrop => 'P — Pressure drop',
  };
}

enum DataAvailability {
  /// All four factors evaluated.
  complete,

  /// Classified, but some factors were unavailable.
  partial,

  /// Not enough evidence to classify.
  insufficient,
}

class EvidenceFinding {
  const EvidenceFinding({
    required this.modality,
    required this.status,
    required this.summary,
    this.value,
    this.threshold,
    this.unit = '',
  });

  final EvidenceModality modality;
  final EvidenceStatus status;

  /// The compared quantity: signed Qin − Qout, or the pressure drop below
  /// the condition's baseline mean.
  final double? value;

  /// The effective threshold it was compared with.
  final double? threshold;
  final String unit;
  final String summary;

  bool get isEvaluated => status.isEvaluated;
}

/// The values the classifier evaluated, kept with every result and incident.
class EvaluatedReadings {
  const EvaluatedReadings({
    required this.observedAt,
    required this.timestampSource,
    this.inletLpm,
    this.outletLpm,
    this.differenceLpm,
    this.flowBasis,
    this.flowIntervalSeconds,
    this.instantaneousInletLpm,
    this.instantaneousOutletLpm,
    this.inletTotalLiters,
    this.outletTotalLiters,
    this.pressurePsi,
    this.pressureDropPsi,
    this.vibrationARmsMs2,
    this.vibrationBRmsMs2,
    this.uptimeMs,
  });

  final DateTime observedAt;
  final TimestampSource timestampSource;

  /// Interval-average flows the classifier used, L/min.
  final double? inletLpm;
  final double? outletLpm;

  /// Signed Qin − Qout, L/min.
  final double? differenceLpm;
  final String? flowBasis;
  final double? flowIntervalSeconds;

  /// The firmware's short-window rates, kept for traceability only.
  final double? instantaneousInletLpm;
  final double? instantaneousOutletLpm;
  final double? inletTotalLiters;
  final double? outletTotalLiters;
  final double? pressurePsi;

  /// Drop below the current condition's measured baseline mean, when one
  /// exists.
  final double? pressureDropPsi;

  /// The firmware's 5 s telemetry RMS summaries. Kept for display and
  /// traceability only; never used as vibration evidence.
  final double? vibrationARmsMs2;
  final double? vibrationBRmsMs2;
  final int? uptimeMs;

  Map<String, Object?> toJson() => {
    'observed_at': observedAt.millisecondsSinceEpoch,
    'timestamp_source': timestampSource.name,
    'inlet_lpm': inletLpm,
    'outlet_lpm': outletLpm,
    'difference_lpm': differenceLpm,
    'flow_basis': flowBasis,
    'flow_interval_s': flowIntervalSeconds,
    'instantaneous_inlet_lpm': instantaneousInletLpm,
    'instantaneous_outlet_lpm': instantaneousOutletLpm,
    'inlet_total_l': inletTotalLiters,
    'outlet_total_l': outletTotalLiters,
    'pressure_psi': pressurePsi,
    'pressure_drop_psi': pressureDropPsi,
    'vibration_a_rms_m_s2': vibrationARmsMs2,
    'vibration_b_rms_m_s2': vibrationBRmsMs2,
    'uptime_ms': uptimeMs,
  };

  static EvaluatedReadings? fromJson(Object? value) {
    if (value is! Map) return null;
    final observed = value['observed_at'];
    if (observed is! int) return null;
    double? number(String key) {
      final v = value[key];
      return v is num && v.isFinite ? v.toDouble() : null;
    }

    return EvaluatedReadings(
      observedAt: DateTime.fromMillisecondsSinceEpoch(observed),
      timestampSource: TimestampSource.values.firstWhere(
        (s) => s.name == value['timestamp_source'],
        orElse: () => TimestampSource.none,
      ),
      inletLpm: number('inlet_lpm'),
      outletLpm: number('outlet_lpm'),
      differenceLpm: number('difference_lpm'),
      flowBasis: value['flow_basis'] is String
          ? value['flow_basis'] as String
          : null,
      flowIntervalSeconds: number('flow_interval_s'),
      instantaneousInletLpm: number('instantaneous_inlet_lpm'),
      instantaneousOutletLpm: number('instantaneous_outlet_lpm'),
      inletTotalLiters: number('inlet_total_l'),
      outletTotalLiters: number('outlet_total_l'),
      pressurePsi: number('pressure_psi'),
      pressureDropPsi: number('pressure_drop_psi'),
      vibrationARmsMs2: number('vibration_a_rms_m_s2'),
      vibrationBRmsMs2: number('vibration_b_rms_m_s2'),
      uptimeMs: value['uptime_ms'] is int ? value['uptime_ms'] as int : null,
    );
  }
}

/// The result of classifying one reading.
class Classification {
  const Classification({
    required this.level,
    required this.outcome,
    required this.leakRule,
    required this.availability,
    required this.evidence,
    required this.readings,
    required this.thresholds,
    required this.factorThresholds,
    required this.vibration,
    required this.headline,
    required this.reasons,
    required this.missingEvidence,
    required this.diagnostics,
    required this.observedAt,
    required this.configVersion,
    required this.policyVersion,
    this.algorithmVersion = LeakClassifier.algorithmVersion,
  });

  final MonitoringLevel level;
  final DetectionOutcome outcome;
  final LeakRule leakRule;
  final DataAvailability availability;

  /// V, T, F and P, in that order.
  final List<EvidenceFinding> evidence;
  final EvaluatedReadings readings;

  /// The household configuration's thresholds (inactive hours, flow
  /// consistency tolerance).
  final EffectiveThresholds thresholds;

  /// Every threshold the factor rules used, for incident evidence.
  final Map<String, double> factorThresholds;

  /// The waveform evidence behind V and T.
  final VibrationEvidence vibration;

  /// One sentence explaining the level.
  final String headline;

  /// One line per factor.
  final List<String> reasons;

  /// What could not be evaluated, and why.
  final List<String> missingEvidence;

  /// Sensor or data inconsistencies worth checking.
  final List<String> diagnostics;
  final DateTime observedAt;
  final String algorithmVersion;
  final String configVersion;

  /// The vibration policy, baselines and calibration in force.
  final String policyVersion;

  EvidenceFinding finding(EvidenceModality modality) =>
      evidence.firstWhere((e) => e.modality == modality);

  bool get inactiveHours => thresholds.inactiveHours;
}

/// Deterministic, provisional vibration-led leak classifier for one
/// monitored segment.
///
/// Factors (docs/detection_policy.md):
///
/// * **V** abnormal vibration: either sensor's processed waveform RMS
///   exceeds that sensor's own non-leak P99 for the declared operating
///   condition. Paired raw recordings only; never the 5 s telemetry RMS.
/// * **T** reliable TDOA: the TDOA processor accepts the recording, the
///   correlation is at least the policy minimum, the secondary-peak ratio is
///   at most the policy maximum, and enough consecutive recordings agree on
///   the location.
/// * **F** flow loss: `Qin − Qout > a` and `> r × Qin`, from matched
///   interval averages on the board's uptime clock.
/// * **P** pressure drop: `mean − P > max(d, k × σ)` against the condition's
///   measured baseline.
///
/// | Factors       | Level            | Sustained for                  |
/// |---------------|------------------|--------------------------------|
/// | V + T + F + P | Leak Detected    | 15 s (only time with P counts) |
/// | V + T + F     | Leak Detected    | 30 s                           |
/// | V + T + P     | Suspected Leak   | sustained duration             |
/// | V + T         | Suspected Leak   | sustained duration             |
/// | F, no V + T   | Suspected Leak   | sustained duration             |
/// | V only        | Vibration Anomaly (advisory)                      |
/// | P only        | Hydraulic Warning (advisory)                      |
///
/// A correlated vibration source is not necessarily a leak, and the result
/// is an application classification, not an independently verified leak.
class LeakClassifier {
  LeakClassifier._();

  static const String algorithmVersion = 'vibration-tdoa-v1';

  static Classification classify({
    required PipeTelemetry frame,
    required FlowInterval flow,
    required DetectionConfig config,
    required DateTime observedAt,
    VibrationEvidence? vibration,
  }) {
    final v =
        vibration ??
        VibrationEvidence.unavailable(
          'no paired waveform evidence was supplied.',
        );
    final policy = v.policy;
    final thresholds = config.thresholdsAt(observedAt);
    final missing = <String>[...v.missing];
    final diagnostics = <String>[...v.diagnostics];

    final vFinding = EvidenceFinding(
      modality: EvidenceModality.vibration,
      status: v.vibration,
      summary: v.vibrationSummary,
      unit: 'm/s²',
    );
    final tFinding = EvidenceFinding(
      modality: EvidenceModality.tdoa,
      status: v.tdoa,
      summary: v.tdoaSummary,
    );
    final fFinding = _flow(flow, policy, thresholds, missing, diagnostics);
    final pressure = _pressure(frame, v, policy, missing, diagnostics);
    final pFinding = pressure.finding;

    final vPresent = v.vibration == EvidenceStatus.present;
    final tPresent = v.tdoa == EvidenceStatus.present;
    final fPresent = fFinding.status == EvidenceStatus.present;
    final pPresent = pFinding.status == EvidenceStatus.present;
    final flowAmbiguous = fFinding.status == EvidenceStatus.ambiguous;

    final DetectionOutcome outcome;
    if (vPresent && tPresent && fPresent && pPresent) {
      outcome = DetectionOutcome.leakCorroborated;
    } else if (vPresent && tPresent && fPresent) {
      outcome = DetectionOutcome.leakFlowSupported;
    } else if (vPresent && tPresent && pPresent) {
      outcome = DetectionOutcome.suspectPressureSupported;
    } else if (vPresent && tPresent) {
      outcome = DetectionOutcome.suspectVibrationTdoa;
    } else if (fPresent) {
      outcome = DetectionOutcome.suspectFlowLoss;
    } else if (vPresent) {
      outcome = DetectionOutcome.vibrationAnomaly;
    } else if (pPresent || flowAmbiguous) {
      outcome = DetectionOutcome.hydraulicWarning;
    } else if (v.vibration == EvidenceStatus.unavailable) {
      outcome = DetectionOutcome.insufficientData;
    } else {
      outcome = DetectionOutcome.normal;
    }

    final level = switch (outcome) {
      DetectionOutcome.leakCorroborated ||
      DetectionOutcome.leakFlowSupported => MonitoringLevel.leakDetected,
      DetectionOutcome.suspectPressureSupported ||
      DetectionOutcome.suspectVibrationTdoa ||
      DetectionOutcome.suspectFlowLoss => MonitoringLevel.suspect,
      DetectionOutcome.vibrationAnomaly => MonitoringLevel.vibrationAnomaly,
      DetectionOutcome.hydraulicWarning => MonitoringLevel.hydraulicWarning,
      DetectionOutcome.normal => MonitoringLevel.normal,
      DetectionOutcome.insufficientData => MonitoringLevel.insufficientData,
    };
    final leakRule = switch (outcome) {
      DetectionOutcome.leakCorroborated => LeakRule.hydraulicCorroborated,
      DetectionOutcome.leakFlowSupported => LeakRule.flowSupported,
      _ => LeakRule.none,
    };

    final hydraulic = [
      if (flowAmbiguous) 'an ambiguous zero outlet reading',
      if (pPresent) 'a pressure drop',
    ];
    final headline = switch (outcome) {
      DetectionOutcome.leakCorroborated =>
        'Abnormal vibration with a consistent TDOA location, supported by '
            'flow loss and a pressure drop (V + T + F + P). This is an '
            'application classification, not an independently verified leak.',
      DetectionOutcome.leakFlowSupported =>
        'Abnormal vibration with a consistent TDOA location, supported by '
            'flow loss (V + T + F). This is an application classification, '
            'not an independently verified leak.',
      DetectionOutcome.suspectPressureSupported =>
        'Abnormal vibration with a consistent TDOA location and a pressure '
            'drop, without supporting flow loss (V + T + P). Pressure-only '
            'support is not promoted to Leak Detected until it is validated '
            'on the rig.',
      DetectionOutcome.suspectVibrationTdoa =>
        'Abnormal vibration with a consistent TDOA location, without '
            'hydraulic support (V + T). A correlated vibration source is not '
            'necessarily a leak.',
      DetectionOutcome.suspectFlowLoss =>
        'More water entered the segment than left it, sustained (F)'
            '${vPresent ? ', with abnormal vibration' : ''}. Vibration has not '
            'confirmed or located a leak, so this is a Suspected Leak, not '
            'Leak Detected.',
      DetectionOutcome.vibrationAnomaly =>
        'Abnormal vibration without a reliable TDOA localization: '
            'localization unavailable. A single sensor reading high is not '
            'treated as a leak.',
      DetectionOutcome.hydraulicWarning =>
        'Hydraulic warning: ${hydraulic.join(' and ')} without qualifying '
            'vibration evidence. This is not a vibration-confirmed leak.',
      DetectionOutcome.normal =>
        'Vibration is within its non-leak baseline and flow and pressure '
            'show no anomaly.',
      DetectionOutcome.insufficientData =>
        'Vibration-led detection is unavailable because no abnormal-'
            'vibration evidence could be evaluated, and no flow loss or '
            'pressure drop was found.',
    };

    final evaluated = [vFinding, tFinding, fFinding, pFinding];
    final availability = level == MonitoringLevel.insufficientData
        ? DataAvailability.insufficient
        : evaluated.every((f) => f.isEvaluated)
        ? DataAvailability.complete
        : DataAvailability.partial;

    final baseline = v.baseline;
    final reading = frame.pressure.evaluated;
    return Classification(
      level: level,
      outcome: outcome,
      leakRule: leakRule,
      availability: availability,
      evidence: evaluated,
      readings: EvaluatedReadings(
        observedAt: observedAt,
        timestampSource: frame.timestampSource,
        inletLpm: flow.inletLpm,
        outletLpm: flow.outletLpm,
        differenceLpm: flow.differenceLpm,
        flowBasis: flow.description,
        flowIntervalSeconds: flow.duration == null
            ? null
            : flow.duration!.inMilliseconds / 1000,
        instantaneousInletLpm: frame.inlet.rateLpm.value,
        instantaneousOutletLpm: frame.outlet.rateLpm.value,
        inletTotalLiters: frame.inlet.totalLiters.value,
        outletTotalLiters: frame.outlet.totalLiters.value,
        pressurePsi: reading.value,
        pressureDropPsi:
            reading.value == null || baseline?.pressureMeanPsi == null
            ? null
            : baseline!.pressureMeanPsi! - reading.value!,
        vibrationARmsMs2: frame.vibrationA.rmsMeasurement.value,
        vibrationBRmsMs2: frame.vibrationB.rmsMeasurement.value,
        uptimeMs: frame.uptimeMs,
      ),
      thresholds: thresholds,
      factorThresholds: Map.unmodifiable({
        'flow_min_imbalance_lpm': policy.flowMinImbalanceLpm,
        'flow_min_imbalance_fraction': policy.flowMinImbalanceFraction,
        'pressure_min_drop_psi': policy.pressureMinDropPsi,
        'pressure_stddev_multiplier': policy.pressureStdDevMultiplier,
        'pressure_drop_threshold_psi': ?pressure.threshold,
        'pressure_baseline_mean_psi': ?baseline?.pressureMeanPsi,
        'pressure_baseline_stddev_psi': ?baseline?.pressureStdDevPsi,
        'waveform_rms_p99_a_m_s2': ?baseline?.rmsP99A,
        'waveform_rms_p99_b_m_s2': ?baseline?.rmsP99B,
        'min_correlation_score': policy.minCorrelationScore,
        'max_secondary_peak_ratio': policy.maxSecondaryPeakRatio,
        'required_recordings': policy.requiredRecordings.toDouble(),
        'location_tolerance_m': ?v.locationToleranceMeters,
        'leak_confirmation_s': policy.leakConfirmation.inMilliseconds / 1000,
        'corroborated_leak_confirmation_s':
            policy.corroboratedLeakConfirmation.inMilliseconds / 1000,
        'valve_settling_s': policy.valveSettling.inMilliseconds / 1000,
        'acquisition_continuity_limit_s':
            policy.acquisitionContinuityLimit.inMilliseconds / 1000,
      }),
      vibration: v,
      headline: headline,
      reasons: [
        vFinding.summary,
        tFinding.summary,
        fFinding.summary,
        pFinding.summary,
        if (policy.isProvisional)
          'Vibration, TDOA and pressure thresholds are proposed engineering '
              'starting points, not values validated on the rig.',
      ],
      missingEvidence: missing,
      diagnostics: diagnostics,
      observedAt: observedAt,
      configVersion: config.version,
      policyVersion: v.setupVersion,
    );
  }

  static EvidenceFinding _flow(
    FlowInterval flow,
    VibrationLeakPolicy policy,
    EffectiveThresholds t,
    List<String> missing,
    List<String> diagnostics,
  ) {
    if (!flow.isDerived) {
      missing.add('Flow imbalance: ${flow.description}.');
      return EvidenceFinding(
        modality: EvidenceModality.flowBalance,
        status: EvidenceStatus.unavailable,
        unit: 'L/min',
        summary: 'Flow imbalance not evaluated: ${flow.description}.',
      );
    }
    final qin = flow.inletLpm!;
    final qout = flow.outletLpm!;
    final d = qin - qout;
    final relative = policy.flowMinImbalanceFraction * qin;
    final threshold = math.max(policy.flowMinImbalanceLpm, relative);
    final comparison =
        'inlet ${_n(qin)} − outlet ${_n(qout)} = ${_signed(d)} L/min; '
        'needs > ${_n(policy.flowMinImbalanceLpm)} L/min and > '
        '${_n(policy.flowMinImbalanceFraction * 100, 0)} % of inlet '
        '(${_n(relative)} L/min)';
    final consistency = t.flowToleranceFor(qin, qout);
    if (-d > consistency) {
      diagnostics.add(
        'Outlet exceeds inlet by ${_n(-d)} L/min, beyond the '
        '${_n(consistency)} L/min tolerance: a sensor or calibration warning. '
        'Check flow sensor direction, calibration constants, trapped air or '
        'an inlet sensor fault. This is not leak evidence.',
      );
      missing.add(
        'Flow imbalance: inlet and outlet readings are inconsistent.',
      );
      return EvidenceFinding(
        modality: EvidenceModality.flowBalance,
        status: EvidenceStatus.inconsistent,
        value: d,
        threshold: consistency,
        unit: 'L/min',
        summary: 'Flow readings inconsistent: $comparison (outlet higher).',
      );
    }
    final exceeds = d > policy.flowMinImbalanceLpm && d > relative;
    if (exceeds && qout == 0 && qin > 0) {
      diagnostics.add(
        'The outlet reads zero while the inlet flows. This may be a leak or a '
        'disconnected outlet sensor; the firmware reports flow sensor health '
        'as always true, so the two cannot be told apart.',
      );
      return EvidenceFinding(
        modality: EvidenceModality.flowBalance,
        status: EvidenceStatus.ambiguous,
        value: d,
        threshold: threshold,
        unit: 'L/min',
        summary:
            'Flow imbalance ambiguous: $comparison, with the outlet at zero.',
      );
    }
    return EvidenceFinding(
      modality: EvidenceModality.flowBalance,
      status: exceeds ? EvidenceStatus.present : EvidenceStatus.absent,
      value: d,
      threshold: threshold,
      unit: 'L/min',
      summary: exceeds
          ? 'Flow imbalance: $comparison (exceeded).'
          : 'Flow balanced: $comparison (not exceeded).',
    );
  }

  static ({EvidenceFinding finding, double? threshold}) _pressure(
    PipeTelemetry frame,
    VibrationEvidence v,
    VibrationLeakPolicy policy,
    List<String> missing,
    List<String> diagnostics,
  ) {
    ({EvidenceFinding finding, double? threshold}) unavailable(
      String why, {
      EvidenceStatus status = EvidenceStatus.unavailable,
    }) {
      missing.add('Pressure drop: $why');
      return (
        finding: EvidenceFinding(
          modality: EvidenceModality.pressureDrop,
          status: status,
          unit: 'PSI',
          summary: 'Pressure drop not evaluated: $why',
        ),
        threshold: null,
      );
    }

    final reading = frame.pressure.evaluated;
    if (!reading.isValid) {
      final why = frame.pressure.reportedAvailable
          ? frame.pressure.psi.quality.label
          : ReadingQuality.unavailable.label;
      return unavailable('the pressure reading is $why.');
    }
    if (frame.pressure.atTransmitterFloor) {
      diagnostics.add(
        'Pressure reads 0 PSI, the firmware clamp floor. It cannot '
        'distinguish no line pressure from a disconnected transmitter.',
      );
      return unavailable(
        '0 PSI at the transmitter clamp floor is ambiguous.',
        status: EvidenceStatus.ambiguous,
      );
    }
    final baseline = v.baseline;
    if (baseline == null) {
      return unavailable(
        v.operatingCondition == null
            ? 'the operating condition is unknown (no fresh waveform '
                  'recording declares it), so no pressure baseline applies.'
            : 'no measured baseline exists for operating condition '
                  '"${v.operatingCondition}".',
      );
    }
    if (!baseline.hasPressure) {
      return unavailable(
        'baseline ${baseline.baselineId} has no measured pressure mean and '
        'standard deviation.',
      );
    }
    final psi = reading.value!;
    final mean = baseline.pressureMeanPsi!;
    final sd = baseline.pressureStdDevPsi!;
    final threshold = math.max(
      policy.pressureMinDropPsi,
      policy.pressureStdDevMultiplier * sd,
    );
    final drop = mean - psi;
    final comparison =
        'baseline ${_n(mean)} − ${_n(psi)} = ${_n(drop)} PSI; needs > '
        '${_n(threshold)} PSI (max of ${_n(policy.pressureMinDropPsi)} and '
        '${_n(policy.pressureStdDevMultiplier, 0)} × σ ${_n(sd)})';
    final present = drop > threshold;
    return (
      finding: EvidenceFinding(
        modality: EvidenceModality.pressureDrop,
        status: present ? EvidenceStatus.present : EvidenceStatus.absent,
        value: drop,
        threshold: threshold,
        unit: 'PSI',
        summary: present
            ? 'Pressure drop: $comparison (exceeded).'
            : 'Pressure normal: $comparison (not exceeded).',
      ),
      threshold: threshold,
    );
  }

  static String _n(double value, [int digits = 2]) =>
      value.toStringAsFixed(digits);

  static String _signed(double value) =>
      '${value >= 0 ? '+' : '−'}${value.abs().toStringAsFixed(2)}';
}
