/// Test-only paired waveform recordings for vibration-led detection.
///
/// Recordings come from the deterministic TDOA simulation and are passed
/// through the real data-contract serializer and parser, the TDOA processor
/// and the live-state logic. Every number is illustrative: none describes
/// the TuBerya rig, and none is a baseline or calibration.
library;

import 'package:tuberya/core/tdoa/tdoa.dart';
import 'package:tuberya/models/tdoa_live_state.dart';

import 'tdoa_simulation.dart';

const rigCondition = 'V2';
const rigFilter = 'mpu6050_dlpf_260hz';

/// Simulated leak position used when a test needs a correlated source.
const leakFromA = 2.7;

/// One `detection_baselines` entry matching the simulated recordings.
///
/// The simulated noise-only waveform RMS is about 0.010 m/s² and the
/// simulated leak about 0.04 m/s², so a P99 of 0.02 separates them.
Map<String, Object?> baselineEntry({
  String id = 'bl-v2-test',
  String condition = rigCondition,
  double p99A = 0.02,
  double p99B = 0.02,
  double? pressureMean = 1.0,
  double? pressureSd = 0.05,
  String filter = rigFilter,
  String axis = 'z',
  double sampleRateHz = 1000,
  int sampleCount = 2048,
  String processing = 'mean_removed_rms_v1',
}) => {
  'baseline_id': id,
  'operating_condition': condition,
  'device_id': 'simulator',
  'sensor_a_id': 'sim-mpu6050-a',
  'sensor_b_id': 'sim-mpu6050-b',
  'axis': axis,
  'sample_rate_hz': sampleRateHz,
  'sample_count': sampleCount,
  'accel_filter': filter,
  'processing': processing,
  'rms_p99_a_m_s2': p99A,
  'rms_p99_b_m_s2': p99B,
  'recording_count': 30,
  'pressure_mean_psi': ?pressureMean,
  'pressure_stddev_psi': ?pressureSd,
};

/// A calibration node with the simulated geometry (10 m, 500 m/s) and the
/// given baselines and policy overrides.
Map<String, Object?> rigCalibration({
  Map<String, Object?>? baselines,
  Map<String, Object?>? policy,
  bool calibrated = true,
}) => {
  if (calibrated) 'sensor_spacing_m': 10.0,
  if (calibrated) 'propagation_speed_m_s': 500.0,
  'timing_bias_s': 0.0,
  'detection_baselines': baselines ?? {rigCondition: baselineEntry()},
  'detection_policy': ?policy,
};

/// Produces consecutive recordings as a capture tool would upload them.
class WaveformFeed {
  WaveformFeed({Map<String, Object?>? calibration})
    : calibration = calibration ?? rigCalibration();

  Map<String, Object?> calibration;
  int _count = 0;
  DateTime? _firstCapture;
  Map<String, Object?>? _lastRecording;

  static final Map<String, TdoaRecordingPair> _cache = {};

  /// The parsed state for a new recording captured at [capturedAt].
  ///
  /// [sourceFromA] null gives noise only (no common source). The device
  /// clock advances with the wall clock, so recordings that overlap in wall
  /// time also overlap on the device clock.
  TdoaLiveState next({
    required DateTime capturedAt,
    double? sourceFromA = leakFromA,
    String? condition = rigCondition,
    String? filter = rigFilter,
    String? id,
    int deviceOffsetMicros = 0,
  }) {
    _count++;
    final first = _firstCapture ??= capturedAt;
    final seed = 1 + _count % 3;
    final base = _cache.putIfAbsent(
      '$sourceFromA|$seed',
      () =>
          TdoaSimulation.recording(sourceFromAMeters: sourceFromA, seed: seed),
    );
    final deviceStart =
        5000000 +
        capturedAt.difference(first).inMicroseconds +
        deviceOffsetMicros;
    final offset = base.b.firstSampleMicros! - base.a.firstSampleMicros!;
    final pair = TdoaRecordingPair(
      recordingId: id ?? 'rec-$_count',
      deviceId: base.deviceId,
      measuredAt: capturedAt,
      sampleRateHz: base.sampleRateHz,
      clock: base.clock,
      operatingCondition: condition,
      accelFilter: filter,
      a: TdoaChannel(
        sensorId: base.a.sensorId,
        axis: base.a.axis,
        firstSampleMicros: deviceStart,
        samples: base.a.samples,
      ),
      b: TdoaChannel(
        sensorId: base.b.sensorId,
        axis: base.b.axis,
        firstSampleMicros: deviceStart + offset,
        samples: base.b.samples,
      ),
    );
    _lastRecording = pair.toContractJson();
    return state();
  }

  /// The last recording again, as a repeated database event delivers it.
  TdoaLiveState state() => TdoaLiveState.fromSnapshots(
    recordingValue: _lastRecording,
    calibrationValue: calibration,
  );
}
