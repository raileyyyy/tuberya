import '../../models/pipe_telemetry.dart';
import 'detection_config.dart';
import 'flow_interval.dart';
import 'measurement.dart';

/// Where telemetry came from. Simulated readings are never presented as
/// measurements and are stored separately from live ones.
enum TelemetrySource { live, simulation }

extension TelemetrySourceLabel on TelemetrySource {
  String get wireValue => this == TelemetrySource.live ? 'live' : 'simulation';
  String get label => this == TelemetrySource.live
      ? 'Live device'
      : 'Simulation (not a measurement)';

  static TelemetrySource parse(Object? value) =>
      value == 'simulation' ? TelemetrySource.simulation : TelemetrySource.live;
}

/// The classification of one reading.
enum MonitoringLevel { normal, suspect, leakDetected, insufficientData }

extension MonitoringLevelLabel on MonitoringLevel {
  String get label => switch (this) {
    MonitoringLevel.normal => 'Normal',
    MonitoringLevel.suspect => 'Suspect',
    MonitoringLevel.leakDetected => 'Leak Detected',
    MonitoringLevel.insufficientData => 'Insufficient Data',
  };

  bool get isAbnormal =>
      this == MonitoringLevel.suspect || this == MonitoringLevel.leakDetected;
}

/// The two flow sensors form one modality, and so do the two vibration
/// sensors.
enum EvidenceModality { flowBalance, pressureDrop, vibration }

extension EvidenceModalityLabel on EvidenceModality {
  String get label => switch (this) {
    EvidenceModality.flowBalance => 'Flow balance (inlet − outlet)',
    EvidenceModality.pressureDrop => 'Pressure drop',
    EvidenceModality.vibration => 'Vibration (Sensor A/B)',
  };
}

enum EvidenceStatus {
  /// Abnormal evidence observed.
  present,

  /// Evaluated and within normal limits.
  absent,

  /// Could not be evaluated.
  unavailable,

  /// Evaluated, but the readings contradict each other (outlet exceeds
  /// inlet). Treated as unavailable for classification.
  inconsistent,
}

enum DataAvailability {
  /// All three modalities evaluated and both vibration sensors reporting.
  complete,

  /// Classified, but some corroborating evidence was unavailable.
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
    this.strong = false,
  });

  final EvidenceModality modality;
  final EvidenceStatus status;

  /// The compared quantity: signed Qin − Qout, the pressure drop below the
  /// baseline, or the larger vibration RMS.
  final double? value;

  /// The effective threshold or tolerance it was compared with.
  final double? threshold;
  final String unit;
  final String summary;

  /// The value also reached the "strong" threshold. Reported only; it does
  /// not change the classification.
  final bool strong;

  bool get isEvaluated =>
      status == EvidenceStatus.present || status == EvidenceStatus.absent;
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
  final double? pressureDropPsi;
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
    required this.availability,
    required this.evidence,
    required this.readings,
    required this.thresholds,
    required this.headline,
    required this.reasons,
    required this.missingEvidence,
    required this.diagnostics,
    required this.observedAt,
    required this.source,
    required this.configVersion,
    this.algorithmVersion = LeakClassifier.algorithmVersion,
  });

  final MonitoringLevel level;
  final DataAvailability availability;
  final List<EvidenceFinding> evidence;
  final EvaluatedReadings readings;
  final EffectiveThresholds thresholds;

  /// One sentence explaining the level.
  final String headline;

  /// One line per evaluated modality.
  final List<String> reasons;

  /// What could not be evaluated, and why.
  final List<String> missingEvidence;

  /// Sensor or data inconsistencies worth checking.
  final List<String> diagnostics;
  final DateTime observedAt;
  final TelemetrySource source;
  final String algorithmVersion;
  final String configVersion;

  EvidenceFinding finding(EvidenceModality modality) =>
      evidence.firstWhere((e) => e.modality == modality);

  bool get inactiveHours => thresholds.inactiveHours;
}

/// Deterministic, provisional leak classifier for one monitored segment.
///
/// Flow evidence (main): the signed imbalance D = Qin − Qout between
/// interval-average inlet and outlet flows over one matched interval.
///
///     T = max(a, r × max(Qin, Qout))
///     present       ⇔  D >  T
///     inconsistent  ⇔  −D > T   (outlet exceeds inlet: diagnostic)
///     absent        otherwise   (|D| ≤ T, boundary included)
///
/// where a is the absolute tolerance (the low-flow guard) and r the relative
/// tolerance. Pressure evidence: baseline − P ≥ evidence threshold. Vibration
/// evidence: max(RMS_A, RMS_B) ≥ evidence threshold, using the firmware's
/// windowed RMS of |‖a‖ − g| in m/s². During inactive hours every tolerance
/// and threshold is divided by the sensitivity multiplier.
///
/// Conservative policy (differs from the server function's two-of-three):
///
/// | Flow balance  | Pressure | Vibration | Level              |
/// |---------------|----------|-----------|--------------------|
/// | present       | present  | present   | Leak Detected      |
/// | present       | other    | other     | Suspect            |
/// | absent        | present  | present   | Suspect            |
/// | absent        | other    | other     | Normal             |
/// | not evaluated | present  | present   | Suspect            |
/// | not evaluated | other    | other     | Insufficient Data  |
///
/// The result is an application classification, not an independently
/// verified physical leak. Thresholds are provisional pending experiments.
class LeakClassifier {
  LeakClassifier._();

  static const String algorithmVersion = 'differential-flow-v1';

  static Classification classify({
    required PipeTelemetry frame,
    required FlowInterval flow,
    required DetectionConfig config,
    required DateTime observedAt,
    required TelemetrySource source,
  }) {
    final thresholds = config.thresholdsAt(observedAt);
    final missing = <String>[];
    final diagnostics = <String>[];

    final flowFinding = _flow(frame, flow, thresholds, missing, diagnostics);
    final pressureFinding = _pressure(frame, thresholds, missing, diagnostics);
    final vibrationFinding = _vibration(frame, thresholds, missing);

    final flowStatus = flowFinding.status;
    final pressurePresent = pressureFinding.status == EvidenceStatus.present;
    final vibrationPresent = vibrationFinding.status == EvidenceStatus.present;
    final corroborated = pressurePresent && vibrationPresent;

    final MonitoringLevel level;
    final String headline;
    if (flowStatus == EvidenceStatus.present) {
      if (corroborated) {
        level = MonitoringLevel.leakDetected;
        headline =
            'Flow imbalance, pressure drop and vibration all indicate a leak '
            'in this reading. This is an application classification, not an '
            'independently verified leak.';
      } else {
        level = MonitoringLevel.suspect;
        headline =
            'More water entered the segment than left it, but pressure drop '
            'and vibration do not both corroborate a leak.';
      }
    } else if (flowStatus == EvidenceStatus.absent) {
      if (corroborated) {
        level = MonitoringLevel.suspect;
        headline =
            'Pressure drop and vibration are both abnormal while inlet and '
            'outlet flow agree.';
      } else {
        level = MonitoringLevel.normal;
        headline = pressurePresent || vibrationPresent
            ? 'Inlet and outlet flow agree. A single abnormal pressure or '
                  'vibration reading is not treated as a leak on its own.'
            : 'Inlet and outlet flow agree within tolerance.';
      }
    } else if (corroborated) {
      level = MonitoringLevel.suspect;
      headline =
          'Pressure drop and vibration are both abnormal, but flow balance '
          'could not be evaluated.';
    } else {
      level = MonitoringLevel.insufficientData;
      headline =
          'Flow balance could not be evaluated, so the condition cannot be '
          'classified.';
    }

    final bothVibration =
        frame.vibrationA.rmsMeasurement.isValid &&
        frame.vibrationB.rmsMeasurement.isValid;
    final availability = level == MonitoringLevel.insufficientData
        ? DataAvailability.insufficient
        : flowFinding.isEvaluated &&
              pressureFinding.isEvaluated &&
              vibrationFinding.isEvaluated &&
              bothVibration
        ? DataAvailability.complete
        : DataAvailability.partial;

    final pressure = frame.pressure.evaluated;
    return Classification(
      level: level,
      availability: availability,
      evidence: [flowFinding, pressureFinding, vibrationFinding],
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
        pressurePsi: pressure.value,
        pressureDropPsi: pressure.value == null
            ? null
            : thresholds.pressureBaselinePsi - pressure.value!,
        vibrationARmsMs2: frame.vibrationA.rmsMeasurement.value,
        vibrationBRmsMs2: frame.vibrationB.rmsMeasurement.value,
        uptimeMs: frame.uptimeMs,
      ),
      thresholds: thresholds,
      headline: headline,
      reasons: [
        flowFinding.summary,
        pressureFinding.summary,
        vibrationFinding.summary,
        if (thresholds.inactiveHours)
          'Inactive hours: tolerances and thresholds divided by '
              '${_n(thresholds.sensitivity, 1)}.',
      ],
      missingEvidence: missing,
      diagnostics: diagnostics,
      observedAt: observedAt,
      source: source,
      configVersion: config.version,
    );
  }

  static EvidenceFinding _flow(
    PipeTelemetry frame,
    FlowInterval flow,
    EffectiveThresholds t,
    List<String> missing,
    List<String> diagnostics,
  ) {
    if (!flow.isDerived) {
      final problems = [
        for (final channel in [frame.inlet, frame.outlet])
          if (!channel.totalLiters.isValid)
            '${channel.position.label} cumulative total '
                '${channel.totalLiters.quality.label}',
      ];
      missing.add(
        'Flow balance: ${flow.description}'
        '${problems.isEmpty ? '' : ' (${problems.join('; ')})'}.',
      );
      return EvidenceFinding(
        modality: EvidenceModality.flowBalance,
        status: EvidenceStatus.unavailable,
        unit: 'L/min',
        summary: 'Flow balance not evaluated: ${flow.description}.',
      );
    }
    final qin = flow.inletLpm!;
    final qout = flow.outletLpm!;
    final d = qin - qout;
    final tolerance = t.flowToleranceFor(qin, qout);
    final comparison =
        'inlet ${_n(qin)} − outlet ${_n(qout)} = ${_signed(d)} L/min; '
        'tolerance ${_n(tolerance)} L/min';
    if (d > tolerance) {
      if (qout == 0 && qin > 0) {
        diagnostics.add(
          'The outlet reads zero while the inlet flows. A disconnected outlet '
          'sensor looks the same, because the firmware reports flow sensor '
          'health as always true.',
        );
      }
      return EvidenceFinding(
        modality: EvidenceModality.flowBalance,
        status: EvidenceStatus.present,
        value: d,
        threshold: tolerance,
        unit: 'L/min',
        summary: 'Flow imbalance: $comparison (exceeded).',
      );
    }
    if (-d > tolerance) {
      diagnostics.add(
        'Outlet exceeds inlet by ${_n(-d)} L/min, beyond the tolerance. '
        'Check flow sensor direction, calibration constants, trapped air or '
        'an inlet sensor fault. This is not treated as leak evidence.',
      );
      missing.add('Flow balance: inlet and outlet readings are inconsistent.');
      return EvidenceFinding(
        modality: EvidenceModality.flowBalance,
        status: EvidenceStatus.inconsistent,
        value: d,
        threshold: tolerance,
        unit: 'L/min',
        summary: 'Flow readings inconsistent: $comparison (outlet higher).',
      );
    }
    return EvidenceFinding(
      modality: EvidenceModality.flowBalance,
      status: EvidenceStatus.absent,
      value: d,
      threshold: tolerance,
      unit: 'L/min',
      summary: 'Flow balanced: $comparison (within).',
    );
  }

  static EvidenceFinding _pressure(
    PipeTelemetry frame,
    EffectiveThresholds t,
    List<String> missing,
    List<String> diagnostics,
  ) {
    final reading = frame.pressure.evaluated;
    if (!reading.isValid) {
      final why = frame.pressure.reportedAvailable
          ? frame.pressure.psi.quality.label
          : ReadingQuality.unavailable.label;
      missing.add('Pressure: reading $why.');
      return EvidenceFinding(
        modality: EvidenceModality.pressureDrop,
        status: EvidenceStatus.unavailable,
        unit: 'PSI',
        summary: 'Pressure not evaluated: reading $why.',
      );
    }
    if (frame.pressure.atTransmitterFloor) {
      diagnostics.add(
        'Pressure reads 0 PSI, the firmware clamp floor. It cannot '
        'distinguish no line pressure from a disconnected transmitter.',
      );
      missing.add(
        'Pressure: 0 PSI at the transmitter floor is not used as evidence.',
      );
      return const EvidenceFinding(
        modality: EvidenceModality.pressureDrop,
        status: EvidenceStatus.unavailable,
        value: null,
        unit: 'PSI',
        summary: 'Pressure not evaluated: 0 PSI at the transmitter floor.',
      );
    }
    final psi = reading.value!;
    final drop = t.pressureBaselinePsi - psi;
    final comparison =
        'baseline ${_n(t.pressureBaselinePsi, 1)} − ${_n(psi, 1)} = '
        '${_n(drop, 1)} PSI; evidence from ${_n(t.pressureDropEvidencePsi, 1)} PSI';
    if (drop >= t.pressureDropEvidencePsi) {
      final strong = drop >= t.pressureDropStrongPsi;
      return EvidenceFinding(
        modality: EvidenceModality.pressureDrop,
        status: EvidenceStatus.present,
        value: drop,
        threshold: t.pressureDropEvidencePsi,
        unit: 'PSI',
        strong: strong,
        summary:
            'Pressure drop: $comparison (reached${strong ? ', strong' : ''}).',
      );
    }
    return EvidenceFinding(
      modality: EvidenceModality.pressureDrop,
      status: EvidenceStatus.absent,
      value: drop,
      threshold: t.pressureDropEvidencePsi,
      unit: 'PSI',
      summary: 'Pressure normal: $comparison (not reached).',
    );
  }

  static EvidenceFinding _vibration(
    PipeTelemetry frame,
    EffectiveThresholds t,
    List<String> missing,
  ) {
    final readings = <String, Measurement>{
      'Sensor A': frame.vibrationA.rmsMeasurement,
      'Sensor B': frame.vibrationB.rmsMeasurement,
    };
    for (final entry in readings.entries) {
      if (!entry.value.isValid) {
        missing.add('Vibration ${entry.key} RMS ${entry.value.quality.label}.');
      }
    }
    final valid = {
      for (final entry in readings.entries)
        if (entry.value.isValid) entry.key: entry.value.value!,
    };
    if (valid.isEmpty) {
      return const EvidenceFinding(
        modality: EvidenceModality.vibration,
        status: EvidenceStatus.unavailable,
        unit: 'm/s²',
        summary: 'Vibration not evaluated: neither sensor reported an RMS.',
      );
    }
    final top = valid.entries.reduce((a, b) => b.value > a.value ? b : a);
    final comparison =
        'max windowed RMS ${_n(top.value)} m/s² (${top.key}); evidence from '
        '${_n(t.vibrationEvidenceMs2)} m/s²';
    if (top.value >= t.vibrationEvidenceMs2) {
      final strong = top.value >= t.vibrationStrongMs2;
      return EvidenceFinding(
        modality: EvidenceModality.vibration,
        status: EvidenceStatus.present,
        value: top.value,
        threshold: t.vibrationEvidenceMs2,
        unit: 'm/s²',
        strong: strong,
        summary:
            'Vibration elevated: $comparison (reached${strong ? ', strong' : ''}).',
      );
    }
    return EvidenceFinding(
      modality: EvidenceModality.vibration,
      status: EvidenceStatus.absent,
      value: top.value,
      threshold: t.vibrationEvidenceMs2,
      unit: 'm/s²',
      summary: 'Vibration normal: $comparison (not reached).',
    );
  }

  static String _n(double value, [int digits = 2]) =>
      value.toStringAsFixed(digits);

  static String _signed(double value) =>
      '${value >= 0 ? '+' : '−'}${value.abs().toStringAsFixed(2)}';
}
