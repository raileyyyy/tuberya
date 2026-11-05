import '../core/detection/vibration_policy.dart';
import '../core/tdoa/tdoa.dart';

/// Where live TDOA stands. Simulation never produces one of these: it has
/// its own path in the UI, so a simulated result cannot pass for a live one.
enum TdoaLiveStatus {
  /// Waiting for the first database response.
  connecting,

  /// The database cannot be reached (no Firebase, permission denied, ...).
  unavailable,

  /// Nothing at the recording path. This is the state while the firmware
  /// only uploads RMS, peak and single readings.
  waitingForRecordings,

  /// Something is at the recording path but it does not match the data
  /// contract, so it is treated as "no compatible recording yet".
  incompatibleRecording,

  /// A compatible recording arrived, but spacing and speed have not been
  /// set from rig measurements, so no location is calculated.
  calibrationRequired,

  /// The recording was processed. The result may be valid or rejected.
  processed,
}

class TdoaLiveState {
  const TdoaLiveState._({
    required this.status,
    this.recording,
    this.result,
    this.calibration,
    this.thresholds = TdoaThresholds.provisional,
    this.problems = const [],
    this.calibrationProblems = const [],
    this.detection = DetectionSetup.none,
    this.detail,
  });

  const TdoaLiveState.connecting() : this._(status: TdoaLiveStatus.connecting);

  const TdoaLiveState.unavailable([String? detail])
    : this._(status: TdoaLiveStatus.unavailable, detail: detail);

  /// Derives the live state from the two database nodes.
  ///
  /// [recordingValue] is `water_monitoring/tdoa/latest` and
  /// [calibrationValue] is `water_monitoring/tdoa/calibration`. The
  /// `water_monitoring/current` frame is deliberately not an input: its RMS,
  /// peak and single readings cannot be used to compute a delay.
  factory TdoaLiveState.fromSnapshots({
    required Object? recordingValue,
    required Object? calibrationValue,
  }) {
    final detection = DetectionSetup.fromCalibrationValue(calibrationValue);
    final parse = TdoaRecordingPair.fromSnapshotValue(recordingValue);
    if (parse.isAbsent) {
      return TdoaLiveState._(
        status: TdoaLiveStatus.waitingForRecordings,
        detection: detection,
      );
    }
    final recording = parse.recording;
    if (recording == null) {
      return TdoaLiveState._(
        status: TdoaLiveStatus.incompatibleRecording,
        problems: parse.problems,
        detection: detection,
      );
    }

    final settings = TdoaCalibration.fromSnapshotValue(calibrationValue);
    final calibration = settings.calibration;
    if (!settings.isValid || calibration == null) {
      return TdoaLiveState._(
        status: TdoaLiveStatus.calibrationRequired,
        recording: recording,
        calibrationProblems: settings.problems,
        detection: detection,
      );
    }

    final result = TdoaProcessor(
      thresholds: settings.thresholds,
    ).analyzeRecording(recording, calibration);
    return TdoaLiveState._(
      status: TdoaLiveStatus.processed,
      recording: recording,
      result: result,
      calibration: calibration,
      thresholds: settings.thresholds,
      detection: detection,
    );
  }

  final TdoaLiveStatus status;

  /// The latest compatible recording, when there is one.
  final TdoaRecordingPair? recording;

  final TdoaResult? result;
  final TdoaCalibration? calibration;
  final TdoaThresholds thresholds;

  /// Why the uploaded recording does not match the data contract.
  final List<TdoaRejection> problems;

  /// Why the calibration node cannot be used.
  final List<String> calibrationProblems;

  /// Vibration-led detection policy and measured baselines from the same
  /// calibration node. Parsed even when no location can be calculated, so
  /// abnormal vibration can still be evaluated against a baseline.
  final DetectionSetup detection;

  final String? detail;

  /// Live results stay "awaiting hardware validation" until both the
  /// calibration and the thresholds have been confirmed on the rig.
  bool get awaitingHardwareValidation =>
      !(calibration?.hardwareValidated ?? false) || thresholds.isProvisional;
}
