/// Calibration and acceptance settings for TDOA leak localization.
///
/// Nothing in this file is a calibrated hardware value:
///
/// * [TdoaCalibration] has no defaults on purpose. Sensor spacing and
///   propagation speed must come from measurements on the installed pipe.
/// * [TdoaThresholds] ships with PROVISIONAL placeholders. They were only
///   exercised against synthetic test recordings and must be re-derived from
///   bench/field recordings before any result is trusted.
library;

/// Installation-specific values that turn a delay into a position.
class TdoaCalibration {
  const TdoaCalibration({
    required this.sensorSpacingMeters,
    required this.propagationSpeedMetersPerSecond,
    this.timingBiasSeconds = 0.0,
    this.hardwareValidated = false,
    this.calibratedAt,
  });

  /// Pipe length between Sensor A and Sensor B, measured along the pipe, in m.
  final double sensorSpacingMeters;

  /// Speed at which leak vibration travels along this pipe, in m/s.
  ///
  /// Depends on pipe material, diameter, wall thickness and the fluid, so it
  /// has to be measured on the rig (see docs/tdoa_data_contract.md).
  final double propagationSpeedMetersPerSecond;

  /// Systematic error in the measured delay, in seconds:
  /// `timingBias = measuredDelay − trueDelay`.
  ///
  /// Found by producing a source with a known true delay (for example a tap
  /// at the exact midpoint, where the true delay is 0) and averaging the
  /// measured delay. It is subtracted from every raw delay.
  final double timingBiasSeconds;

  /// True only after these values were checked against physical tests.
  final bool hardwareValidated;

  final DateTime? calibratedAt;

  /// Parses the `water_monitoring/tdoa/calibration` node.
  ///
  /// Returns problems instead of guessing: a missing spacing or speed means
  /// "not calibrated yet", never "use a typical value".
  static TdoaCalibrationParse fromSnapshotValue(Object? value) {
    if (value == null) {
      return const TdoaCalibrationParse(
        problems: [
          'No calibration has been saved. Set sensor_spacing_m and '
              'propagation_speed_m_s from rig measurements.',
        ],
      );
    }
    if (value is! Map) {
      return const TdoaCalibrationParse(
        problems: ['Calibration must be an object.'],
      );
    }

    final problems = <String>[];
    final spacing = _asDouble(value['sensor_spacing_m']);
    final speed = _asDouble(value['propagation_speed_m_s']);
    final bias = value.containsKey('timing_bias_s')
        ? _asDouble(value['timing_bias_s'])
        : 0.0;

    if (spacing == null || !spacing.isFinite || spacing <= 0) {
      problems.add('sensor_spacing_m must be a positive number of metres.');
    }
    if (speed == null || !speed.isFinite || speed <= 0) {
      problems.add('propagation_speed_m_s must be a positive speed in m/s.');
    }
    if (bias == null || !bias.isFinite) {
      problems.add('timing_bias_s must be a number of seconds.');
    }

    final thresholds = TdoaThresholds.fromMap(value['thresholds']);
    final thresholdProblem = thresholds.validate();
    if (thresholdProblem != null) problems.add(thresholdProblem);

    if (problems.isNotEmpty) return TdoaCalibrationParse(problems: problems);

    final calibratedAtMs = _asInt(value['calibrated_at_ms']);
    return TdoaCalibrationParse(
      calibration: TdoaCalibration(
        sensorSpacingMeters: spacing!,
        propagationSpeedMetersPerSecond: speed!,
        timingBiasSeconds: bias!,
        hardwareValidated: value['hardware_validated'] == true,
        calibratedAt: calibratedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(calibratedAtMs),
      ),
      thresholds: thresholds,
    );
  }
}

class TdoaCalibrationParse {
  const TdoaCalibrationParse({
    this.calibration,
    this.thresholds = TdoaThresholds.provisional,
    this.problems = const [],
  });

  final TdoaCalibration? calibration;
  final TdoaThresholds thresholds;
  final List<String> problems;

  bool get isValid => calibration != null && problems.isEmpty;
}

/// Acceptance thresholds for a TDOA estimate.
///
/// PROVISIONAL: every default below is a placeholder chosen so the synthetic
/// test scenarios behave sensibly. None was derived from TuBerya hardware.
/// Replace them with values measured on the rig, then set [isProvisional] to
/// false.
class TdoaThresholds {
  const TdoaThresholds({
    this.minSignalRmsMetersPerSecondSquared = 0.0012,
    this.minCorrelationScore = 0.5,
    this.maxSecondaryPeakRatio = 0.8,
    this.minOverlapSamples = 256,
    this.minOverlapFraction = 0.5,
    this.physicalLimitToleranceSamples = 1.0,
    this.minSamplesAcrossMaxDelay = 4.0,
    this.maxChannelStartOffsetSeconds = 0.005,
    this.maxDroppedSamples = 0,
    this.isProvisional = true,
  });

  /// The default, provisional set.
  static const TdoaThresholds provisional = TdoaThresholds();

  /// Minimum RMS of each channel after mean removal, in m/s².
  ///
  /// 0.0012 m/s² is about one count of an MPU6050 at ±4 g (9.80665 / 8192).
  /// Below that a channel is effectively flat. The usable floor is the
  /// sensor's noise, which is higher and still has to be measured.
  final double minSignalRmsMetersPerSecondSquared;

  /// Minimum normalized cross-correlation at the chosen peak (−1 to 1).
  final double minCorrelationScore;

  /// Largest allowed ratio of the strongest competing peak to the chosen
  /// peak. Near 1 means two delays fit almost equally well.
  final double maxSecondaryPeakRatio;

  /// Overlapping samples required at every searched delay, as an absolute
  /// count and as a fraction of the recording length (the larger wins).
  final int minOverlapSamples;
  final double minOverlapFraction;

  /// How far, in samples, an estimate may sit beyond ±(spacing ÷ speed) and
  /// still be treated as rounding at a sensor rather than an impossible
  /// result. Sub-sample interpolation scatters estimates near a sensor.
  final double physicalLimitToleranceSamples;

  /// The physically possible delay range must span at least this many
  /// samples on each side; otherwise the sampling rate is too low to place
  /// a source anywhere but "at A", "middle" or "at B".
  final double minSamplesAcrossMaxDelay;

  /// Largest accepted gap between the first samples of A and B. The gap is
  /// corrected for exactly, but a large one means the channels were not
  /// captured in the same acquisition loop.
  final double maxChannelStartOffsetSeconds;

  /// Dropped samples break the uniform-sampling assumption.
  final int maxDroppedSamples;

  /// True until these values are validated on hardware.
  final bool isProvisional;

  /// Builds thresholds from an optional `thresholds` override map, keeping
  /// the provisional default for anything not supplied.
  factory TdoaThresholds.fromMap(Object? value) {
    if (value is! Map) return provisional;
    const d = provisional;
    return TdoaThresholds(
      minSignalRmsMetersPerSecondSquared:
          _asDouble(value['min_signal_rms_m_s2']) ??
          d.minSignalRmsMetersPerSecondSquared,
      minCorrelationScore:
          _asDouble(value['min_correlation_score']) ?? d.minCorrelationScore,
      maxSecondaryPeakRatio:
          _asDouble(value['max_secondary_peak_ratio']) ??
          d.maxSecondaryPeakRatio,
      minOverlapSamples:
          _asInt(value['min_overlap_samples']) ?? d.minOverlapSamples,
      minOverlapFraction:
          _asDouble(value['min_overlap_fraction']) ?? d.minOverlapFraction,
      physicalLimitToleranceSamples:
          _asDouble(value['physical_limit_tolerance_samples']) ??
          d.physicalLimitToleranceSamples,
      minSamplesAcrossMaxDelay:
          _asDouble(value['min_samples_across_max_delay']) ??
          d.minSamplesAcrossMaxDelay,
      maxChannelStartOffsetSeconds:
          _asDouble(value['max_channel_start_offset_s']) ??
          d.maxChannelStartOffsetSeconds,
      maxDroppedSamples:
          _asInt(value['max_dropped_samples']) ?? d.maxDroppedSamples,
      // Overrides stay provisional unless someone explicitly marks them
      // validated after hardware testing.
      isProvisional: value['validated'] != true,
    );
  }

  /// Returns a description of the first invalid setting, or null.
  String? validate() {
    bool finite(double v) => v.isFinite;
    if (!finite(minSignalRmsMetersPerSecondSquared) ||
        minSignalRmsMetersPerSecondSquared < 0) {
      return 'min_signal_rms_m_s2 must be zero or a positive number.';
    }
    if (!finite(minCorrelationScore) ||
        minCorrelationScore < -1 ||
        minCorrelationScore > 1) {
      return 'min_correlation_score must be between -1 and 1.';
    }
    if (!finite(maxSecondaryPeakRatio) ||
        maxSecondaryPeakRatio <= 0 ||
        maxSecondaryPeakRatio > 1) {
      return 'max_secondary_peak_ratio must be above 0 and at most 1.';
    }
    if (minOverlapSamples < 2) {
      return 'min_overlap_samples must be at least 2.';
    }
    if (!finite(minOverlapFraction) ||
        minOverlapFraction < 0 ||
        minOverlapFraction > 1) {
      return 'min_overlap_fraction must be between 0 and 1.';
    }
    if (!finite(physicalLimitToleranceSamples) ||
        physicalLimitToleranceSamples < 0) {
      return 'physical_limit_tolerance_samples must be zero or positive.';
    }
    if (!finite(minSamplesAcrossMaxDelay) || minSamplesAcrossMaxDelay < 0) {
      return 'min_samples_across_max_delay must be zero or positive.';
    }
    if (!finite(maxChannelStartOffsetSeconds) ||
        maxChannelStartOffsetSeconds < 0) {
      return 'max_channel_start_offset_s must be zero or positive.';
    }
    if (maxDroppedSamples < 0) {
      return 'max_dropped_samples must be zero or positive.';
    }
    return null;
  }
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num && value == value.roundToDouble()) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
