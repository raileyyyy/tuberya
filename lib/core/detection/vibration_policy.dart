/// Settings and measured baselines for vibration-led leak detection.
///
/// Both live in the technician-written `water_monitoring/tdoa/calibration`
/// node beside the TDOA calibration (see docs/detection_policy.md):
///
/// * `detection_policy`: optional overrides of [VibrationLeakPolicy].
/// * `detection_baselines`: one measured non-leak [OperatingBaseline] per
///   operating condition, keyed by the condition name.
///
/// Nothing here is a validated hardware value. The policy defaults are the
/// proposed engineering starting points, and baselines exist only once they
/// have been measured on the rig: a missing or incompatible baseline is
/// reported, never replaced by a typical value.
library;

import 'dart:math' as math;

import '../tdoa/tdoa_recording.dart';

/// Thresholds and timing of the vibration-led rules (V, T, F, P).
class VibrationLeakPolicy {
  const VibrationLeakPolicy({
    this.minCorrelationScore = 0.60,
    this.maxSecondaryPeakRatio = 0.80,
    this.requiredRecordings = 3,
    this.locationToleranceSamples = 2.0,
    this.locationToleranceMinMeters = 0.0,
    this.flowMinImbalanceLpm = 0.3,
    this.flowMinImbalanceFraction = 0.10,
    this.pressureMinDropPsi = 0.30,
    this.pressureStdDevMultiplier = 3.0,
    this.leakConfirmation = const Duration(seconds: 30),
    this.corroboratedLeakConfirmation = const Duration(seconds: 15),
    this.valveSettling = const Duration(seconds: 10),
    this.acquisitionContinuityLimit = const Duration(seconds: 6),
    this.waveformMaxAge = const Duration(seconds: 10),
    this.waveformMaxInterval = const Duration(seconds: 10),
    this.isProvisional = true,
  });

  /// The proposed starting points, none validated on the rig.
  static const VibrationLeakPolicy proposed = VibrationLeakPolicy();

  /// The processing every live and baseline waveform RMS must use: each
  /// channel's own mean removed, then the RMS of the signed single-axis
  /// samples over the whole recording window. No further filtering is
  /// applied in the app; the accelerometer filter is matched separately.
  static const String waveformProcessing = 'mean_removed_rms_v1';

  /// T: minimum normalized correlation at the chosen peak. This is checked
  /// in addition to the TDOA processor's own acceptance checks. It measures
  /// waveform similarity, not the probability of a leak.
  final double minCorrelationScore;

  /// T: largest allowed secondary ÷ main correlation-peak ratio.
  final double maxSecondaryPeakRatio;

  /// T: fresh, consecutive, non-overlapping reliable recordings needed.
  final int requiredRecordings;

  /// T: the location estimates of those recordings must agree within
  /// `max(locationToleranceMinMeters, locationToleranceSamples × v / (2·fs))`.
  ///
  /// `v / (2·fs)` is how far one sample of delay error moves the estimate,
  /// the finest position step the rig can resolve before sub-sample
  /// interpolation. Two steps by default.
  final double locationToleranceSamples;
  final double locationToleranceMinMeters;

  /// F: inlet − outlet must exceed both this absolute amount and this
  /// fraction of the inlet flow.
  final double flowMinImbalanceLpm;
  final double flowMinImbalanceFraction;

  /// P: drop below the condition's baseline mean must exceed
  /// `max(pressureMinDropPsi, pressureStdDevMultiplier × baseline σ)`.
  final double pressureMinDropPsi;
  final double pressureStdDevMultiplier;

  /// V + T + F must hold this long before Leak Detected.
  final Duration leakConfirmation;

  /// V + T + F + P must hold this long before Leak Detected with hydraulic
  /// corroboration. Time without pressure support never counts toward it.
  final Duration corroboratedLeakConfirmation;

  /// Readings after a declared change of operating condition (a known valve
  /// movement) are shown but not counted for this long. At least 10 s.
  final Duration valveSettling;

  /// The longest board-uptime gap between consecutive telemetry frames that
  /// still counts as continuous acquisition (the board uploads ~every 5 s).
  final Duration acquisitionContinuityLimit;

  /// A waveform recording is fresh for a telemetry frame only if its end is
  /// within this of the frame's time. Two telemetry periods by default, so
  /// one recording cannot carry confirmation for long without new ones. It
  /// compares the device's NTP capture time with Firebase server time, so
  /// it also absorbs modest clock and upload offsets.
  final Duration waveformMaxAge;

  /// Consecutive recordings may be at most this far apart (end of one to
  /// start of the next) and still count as consecutive. Set it to the
  /// capture tool's cadence plus a margin.
  final Duration waveformMaxInterval;

  /// True until these values are validated on the rig.
  final bool isProvisional;

  /// Reads the optional `detection_policy` override map.
  factory VibrationLeakPolicy.fromMap(Object? value) {
    if (value is! Map) return proposed;
    const d = proposed;
    double number(String key, double fallback) {
      final v = value[key];
      return v is num ? v.toDouble() : fallback;
    }

    Duration seconds(String key, Duration fallback) {
      final v = value[key];
      return v is num && v.isFinite
          ? Duration(milliseconds: (v * 1000).round())
          : fallback;
    }

    final count = value['required_recordings'];
    return VibrationLeakPolicy(
      minCorrelationScore: number(
        'min_correlation_score',
        d.minCorrelationScore,
      ),
      maxSecondaryPeakRatio: number(
        'max_secondary_peak_ratio',
        d.maxSecondaryPeakRatio,
      ),
      requiredRecordings: count is num && count == count.roundToDouble()
          ? count.toInt()
          : d.requiredRecordings,
      locationToleranceSamples: number(
        'location_tolerance_samples',
        d.locationToleranceSamples,
      ),
      locationToleranceMinMeters: number(
        'location_tolerance_min_m',
        d.locationToleranceMinMeters,
      ),
      flowMinImbalanceLpm: number(
        'flow_min_imbalance_lpm',
        d.flowMinImbalanceLpm,
      ),
      flowMinImbalanceFraction: number(
        'flow_min_imbalance_fraction',
        d.flowMinImbalanceFraction,
      ),
      pressureMinDropPsi: number('pressure_min_drop_psi', d.pressureMinDropPsi),
      pressureStdDevMultiplier: number(
        'pressure_stddev_multiplier',
        d.pressureStdDevMultiplier,
      ),
      leakConfirmation: seconds('leak_confirmation_s', d.leakConfirmation),
      corroboratedLeakConfirmation: seconds(
        'corroborated_leak_confirmation_s',
        d.corroboratedLeakConfirmation,
      ),
      valveSettling: seconds('valve_settling_s', d.valveSettling),
      acquisitionContinuityLimit: seconds(
        'acquisition_continuity_limit_s',
        d.acquisitionContinuityLimit,
      ),
      waveformMaxAge: seconds('waveform_max_age_s', d.waveformMaxAge),
      waveformMaxInterval: seconds(
        'waveform_max_interval_s',
        d.waveformMaxInterval,
      ),
      isProvisional: value['validated'] != true,
    );
  }

  /// Describes the first invalid setting, or returns null.
  String? validate() {
    bool fraction(double v) => v.isFinite && v > 0 && v <= 1;
    if (!minCorrelationScore.isFinite ||
        minCorrelationScore <= 0 ||
        minCorrelationScore > 1) {
      return 'min_correlation_score must be above 0 and at most 1.';
    }
    if (!fraction(maxSecondaryPeakRatio)) {
      return 'max_secondary_peak_ratio must be above 0 and at most 1.';
    }
    if (requiredRecordings < 1 || requiredRecordings > 20) {
      return 'required_recordings must be between 1 and 20.';
    }
    if (!locationToleranceSamples.isFinite || locationToleranceSamples < 0) {
      return 'location_tolerance_samples must be zero or positive.';
    }
    if (!locationToleranceMinMeters.isFinite ||
        locationToleranceMinMeters < 0) {
      return 'location_tolerance_min_m must be zero or positive.';
    }
    if (locationToleranceSamples == 0 && locationToleranceMinMeters == 0) {
      return 'A location consistency tolerance is required.';
    }
    if (!flowMinImbalanceLpm.isFinite || flowMinImbalanceLpm <= 0) {
      return 'flow_min_imbalance_lpm must be positive.';
    }
    if (!fraction(flowMinImbalanceFraction)) {
      return 'flow_min_imbalance_fraction must be above 0 and at most 1.';
    }
    if (!pressureMinDropPsi.isFinite || pressureMinDropPsi <= 0) {
      return 'pressure_min_drop_psi must be positive.';
    }
    if (!pressureStdDevMultiplier.isFinite || pressureStdDevMultiplier < 0) {
      return 'pressure_stddev_multiplier must be zero or positive.';
    }
    if (leakConfirmation < const Duration(seconds: 5)) {
      return 'leak_confirmation_s must be at least 5 s.';
    }
    if (corroboratedLeakConfirmation < const Duration(seconds: 5) ||
        corroboratedLeakConfirmation > leakConfirmation) {
      return 'corroborated_leak_confirmation_s must be at least 5 s and no '
          'longer than leak_confirmation_s.';
    }
    if (valveSettling < const Duration(seconds: 10)) {
      return 'valve_settling_s must be at least 10 s.';
    }
    if (acquisitionContinuityLimit < const Duration(seconds: 1)) {
      return 'acquisition_continuity_limit_s must be at least 1 s.';
    }
    if (waveformMaxAge <= Duration.zero ||
        waveformMaxInterval <= Duration.zero) {
      return 'waveform_max_age_s and waveform_max_interval_s must be positive.';
    }
    return null;
  }

  /// The consistency tolerance for a recording sampled at [sampleRateHz] on
  /// a pipe with wave speed [speedMetersPerSecond].
  double locationToleranceMeters(
    double sampleRateHz,
    double speedMetersPerSecond,
  ) => math.max(
    locationToleranceMinMeters,
    locationToleranceSamples * speedMetersPerSecond / (2 * sampleRateHz),
  );

  /// Every value that affects a decision, for provenance and for restarting
  /// confirmation when any of them changes.
  String get signature => [
    minCorrelationScore,
    maxSecondaryPeakRatio,
    requiredRecordings,
    locationToleranceSamples,
    locationToleranceMinMeters,
    flowMinImbalanceLpm,
    flowMinImbalanceFraction,
    pressureMinDropPsi,
    pressureStdDevMultiplier,
    leakConfirmation.inMilliseconds,
    corroboratedLeakConfirmation.inMilliseconds,
    valveSettling.inMilliseconds,
    acquisitionContinuityLimit.inMilliseconds,
    waveformMaxAge.inMilliseconds,
    waveformMaxInterval.inMilliseconds,
    isProvisional,
  ].join('|');
}

/// A measured non-leak baseline for one installation and operating
/// condition, made from waveform recordings with the same acquisition
/// settings as live recordings.
class OperatingBaseline {
  const OperatingBaseline({
    required this.baselineId,
    required this.operatingCondition,
    required this.deviceId,
    required this.sensorAId,
    required this.sensorBId,
    required this.axis,
    required this.sampleRateHz,
    required this.sampleCount,
    required this.accelFilter,
    required this.rmsP99A,
    required this.rmsP99B,
    required this.recordingCount,
    this.pressureMeanPsi,
    this.pressureStdDevPsi,
    this.measuredAt,
  });

  final String baselineId;
  final String operatingCondition;
  final String deviceId;
  final String sensorAId;
  final String sensorBId;
  final String axis;
  final double sampleRateHz;

  /// Recording-window length in samples.
  final int sampleCount;
  final String accelFilter;

  /// 99th percentile of each sensor's processed waveform RMS across the
  /// baseline recordings, in m/s².
  final double rmsP99A;
  final double rmsP99B;

  /// How many non-leak recordings the percentiles came from.
  final int recordingCount;

  /// Line pressure for this condition, from non-leak telemetry. Both or
  /// neither are present.
  final double? pressureMeanPsi;
  final double? pressureStdDevPsi;
  final DateTime? measuredAt;

  bool get hasPressure => pressureMeanPsi != null && pressureStdDevPsi != null;

  /// Recordings declare their measured sample rate, which varies slightly
  /// from capture to capture with each sensor's oscillator. A rate within
  /// this fraction of the baseline's is the same acquisition setting; a
  /// different configured rate is not.
  static const double sampleRateTolerance = 0.005;

  /// Parses one `detection_baselines` entry. Returns problems instead of
  /// filling anything in.
  static ({OperatingBaseline? baseline, List<String> problems}) parse(
    String condition,
    Object? value,
  ) {
    final where = 'Baseline "$condition"';
    if (value is! Map) {
      return (baseline: null, problems: ['$where is not an object.']);
    }
    final problems = <String>[];
    String? text(String key) {
      final v = value[key];
      if (v is String && v.isNotEmpty) return v;
      problems.add('$where: $key is missing.');
      return null;
    }

    double? positive(String key) {
      final v = value[key];
      if (v is num && v.isFinite && v > 0) return v.toDouble();
      problems.add('$where: $key must be a positive number.');
      return null;
    }

    int? whole(String key, int min) {
      final v = value[key];
      if (v is num && v == v.roundToDouble() && v >= min) return v.toInt();
      problems.add('$where: $key must be a whole number of at least $min.');
      return null;
    }

    final id = text('baseline_id');
    final declared = text('operating_condition');
    if (declared != null && declared != condition) {
      problems.add(
        '$where declares operating_condition "$declared"; the key and the '
        'declared condition must match.',
      );
    }
    final device = text('device_id');
    final sensorA = text('sensor_a_id');
    final sensorB = text('sensor_b_id');
    final axis = text('axis');
    if (axis != null && !const ['x', 'y', 'z'].contains(axis)) {
      problems.add('$where: axis must be "x", "y" or "z".');
    }
    final filter = text('accel_filter');
    final processing = value['processing'];
    if (processing != VibrationLeakPolicy.waveformProcessing) {
      problems.add(
        '$where: processing must be '
        '"${VibrationLeakPolicy.waveformProcessing}" (got $processing).',
      );
    }
    final fs = positive('sample_rate_hz');
    final n = whole('sample_count', 2);
    final p99A = positive('rms_p99_a_m_s2');
    final p99B = positive('rms_p99_b_m_s2');
    final recordings = whole('recording_count', 1);

    double? pressureMean;
    double? pressureSd;
    final hasMean = value.containsKey('pressure_mean_psi');
    final hasSd = value.containsKey('pressure_stddev_psi');
    if (hasMean != hasSd) {
      problems.add(
        '$where: pressure_mean_psi and pressure_stddev_psi must be given '
        'together.',
      );
    } else if (hasMean) {
      final mean = value['pressure_mean_psi'];
      final sd = value['pressure_stddev_psi'];
      if (mean is! num || !mean.isFinite || mean <= 0) {
        problems.add('$where: pressure_mean_psi must be a positive number.');
      } else if (sd is! num || !sd.isFinite || sd < 0) {
        problems.add('$where: pressure_stddev_psi must be zero or positive.');
      } else {
        pressureMean = mean.toDouble();
        pressureSd = sd.toDouble();
      }
    }
    final measured = value['measured_at_ms'];

    if (problems.isNotEmpty) return (baseline: null, problems: problems);
    return (
      baseline: OperatingBaseline(
        baselineId: id!,
        operatingCondition: condition,
        deviceId: device!,
        sensorAId: sensorA!,
        sensorBId: sensorB!,
        axis: axis!,
        sampleRateHz: fs!,
        sampleCount: n!,
        accelFilter: filter!,
        rmsP99A: p99A!,
        rmsP99B: p99B!,
        recordingCount: recordings!,
        pressureMeanPsi: pressureMean,
        pressureStdDevPsi: pressureSd,
        measuredAt: measured is int
            ? DateTime.fromMillisecondsSinceEpoch(measured)
            : null,
      ),
      problems: const [],
    );
  }

  /// Why [recording] cannot be compared with this baseline. Empty when the
  /// acquisition settings match.
  List<String> incompatibilities(TdoaRecordingPair recording) {
    final reasons = <String>[];
    void check(bool ok, String what) {
      if (!ok) reasons.add(what);
    }

    check(
      recording.deviceId == deviceId,
      'device ${recording.deviceId ?? 'not declared'} ≠ $deviceId',
    );
    check(
      recording.a.sensorId == sensorAId && recording.b.sensorId == sensorBId,
      'sensors ${recording.a.sensorId}/${recording.b.sensorId} ≠ '
      '$sensorAId/$sensorBId',
    );
    check(
      recording.a.axis == axis && recording.b.axis == axis,
      'axis ${recording.a.axis}/${recording.b.axis} ≠ $axis',
    );
    check(
      (recording.sampleRateHz - sampleRateHz).abs() <=
          sampleRateTolerance * sampleRateHz,
      'sample rate ${recording.sampleRateHz} Hz ≠ $sampleRateHz Hz '
      '(±${(sampleRateTolerance * 100).toStringAsFixed(1)} %)',
    );
    check(
      recording.a.samples.length == sampleCount &&
          recording.b.samples.length == sampleCount,
      'window ${recording.a.samples.length}/${recording.b.samples.length} '
      'samples ≠ $sampleCount',
    );
    check(
      recording.accelFilter == accelFilter,
      'filter ${recording.accelFilter ?? 'not declared'} ≠ $accelFilter',
    );
    return reasons;
  }

  Map<String, Object?> toJson() => {
    'baseline_id': baselineId,
    'operating_condition': operatingCondition,
    'device_id': deviceId,
    'sensor_a_id': sensorAId,
    'sensor_b_id': sensorBId,
    'axis': axis,
    'sample_rate_hz': sampleRateHz,
    'sample_count': sampleCount,
    'accel_filter': accelFilter,
    'processing': VibrationLeakPolicy.waveformProcessing,
    'rms_p99_a_m_s2': rmsP99A,
    'rms_p99_b_m_s2': rmsP99B,
    'recording_count': recordingCount,
    'pressure_mean_psi': ?pressureMeanPsi,
    'pressure_stddev_psi': ?pressureStdDevPsi,
    if (measuredAt != null)
      'measured_at_ms': measuredAt!.millisecondsSinceEpoch,
  };

  String get signature =>
      toJson().entries.map((e) => '${e.key}=${e.value}').join(';');
}

/// The policy and baselines read from the calibration node.
class DetectionSetup {
  const DetectionSetup({
    this.policy = VibrationLeakPolicy.proposed,
    this.baselines = const {},
    this.problems = const [],
  });

  /// No calibration node: proposed policy, no baselines.
  static const DetectionSetup none = DetectionSetup(
    problems: ['No detection baselines have been saved.'],
  );

  final VibrationLeakPolicy policy;

  /// Valid baselines by operating condition.
  final Map<String, OperatingBaseline> baselines;

  /// Why parts of the setup could not be used.
  final List<String> problems;

  /// Parses `detection_policy` and `detection_baselines` from the
  /// calibration node. An invalid policy falls back to the proposed one
  /// with a problem, so a bad override never loosens detection silently.
  factory DetectionSetup.fromCalibrationValue(Object? value) {
    if (value is! Map) return none;
    final problems = <String>[];
    var policy = VibrationLeakPolicy.fromMap(value['detection_policy']);
    final policyProblem = policy.validate();
    if (policyProblem != null) {
      problems.add(
        'detection_policy is invalid ($policyProblem); the '
        'proposed policy is used.',
      );
      policy = VibrationLeakPolicy.proposed;
    }
    final raw = value['detection_baselines'];
    final baselines = <String, OperatingBaseline>{};
    if (raw == null) {
      problems.add('No detection baselines have been saved.');
    } else if (raw is! Map) {
      problems.add(
        'detection_baselines must be an object keyed by '
        'operating condition.',
      );
    } else {
      for (final entry in raw.entries) {
        final parsed = OperatingBaseline.parse('${entry.key}', entry.value);
        if (parsed.baseline != null) {
          baselines['${entry.key}'] = parsed.baseline!;
        }
        problems.addAll(parsed.problems);
      }
    }
    return DetectionSetup(
      policy: policy,
      baselines: Map.unmodifiable(baselines),
      problems: List.unmodifiable(problems),
    );
  }

  String get signature => [
    policy.signature,
    for (final key in baselines.keys.toList()..sort())
      baselines[key]!.signature,
  ].join('#');
}
