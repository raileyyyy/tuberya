/// Waveform evidence for vibration-led detection: abnormal vibration (V)
/// and reliable TDOA (T), from paired raw recordings only.
///
/// The firmware's 5 s telemetry RMS summaries are never an input here. They
/// carry no timing and use unsigned |‖a‖ − g|, so they cannot be compared
/// with a waveform baseline or used for TDOA.
library;

import 'dart:math' as math;

import '../../models/tdoa_live_state.dart';
import '../tdoa/tdoa.dart';
import 'evidence_status.dart';
import 'vibration_policy.dart';

/// Whether the TDOA thresholds and calibration behind T were confirmed on
/// the rig.
enum TdoaValidationStatus {
  /// No location was computed (no calibration, no recording).
  notProcessed,

  /// Computed with provisional thresholds or unvalidated calibration.
  awaitingHardwareValidation,

  /// Both calibration and thresholds are marked validated.
  validated,
}

/// One paired recording as it contributed to the evidence.
class WaveformRecordingRef {
  const WaveformRecordingRef({
    required this.recordingId,
    required this.capturedAt,
    required this.endsAt,
    this.distanceFromAMeters,
    this.correlationScore,
    this.secondaryPeakRatio,
  });

  final String recordingId;

  /// Device wall-clock capture start and end (start + samples ÷ rate).
  final DateTime capturedAt;
  final DateTime endsAt;
  final double? distanceFromAMeters;
  final double? correlationScore;
  final double? secondaryPeakRatio;

  Map<String, Object?> toJson() => {
    'recording_id': recordingId,
    'captured_at_ms': capturedAt.millisecondsSinceEpoch,
    'ends_at_ms': endsAt.millisecondsSinceEpoch,
    'distance_from_a_m': distanceFromAMeters,
    'correlation_score': correlationScore,
    'secondary_peak_ratio': secondaryPeakRatio,
  };
}

/// V and T for one telemetry frame, with everything needed to trace them.
class VibrationEvidence {
  const VibrationEvidence({
    required this.vibration,
    required this.vibrationSummary,
    required this.tdoa,
    required this.tdoaSummary,
    required this.policy,
    this.recording,
    this.deviceId,
    this.operatingCondition,
    this.baseline,
    this.rmsA,
    this.rmsB,
    this.exceedsA = false,
    this.exceedsB = false,
    this.tdoaRecordings = const [],
    this.requiredRecordings = 3,
    this.locationFromAMeters,
    this.locationSpreadMeters,
    this.locationToleranceMeters,
    this.sensorSpacingMeters,
    this.tdoaValidation = TdoaValidationStatus.notProcessed,
    this.settlingUntil,
    this.setupVersion = 'vib-none',
    this.missing = const [],
    this.diagnostics = const [],
  });

  /// Neither V nor T can be evaluated, for [reason].
  VibrationEvidence.unavailable(
    String reason, {
    this.policy = VibrationLeakPolicy.proposed,
    this.setupVersion = 'vib-none',
    this.settlingUntil,
  }) : vibration = EvidenceStatus.unavailable,
       vibrationSummary = 'Abnormal vibration not evaluated: $reason',
       tdoa = EvidenceStatus.unavailable,
       tdoaSummary = 'TDOA not evaluated: $reason',
       recording = null,
       deviceId = null,
       operatingCondition = null,
       baseline = null,
       rmsA = null,
       rmsB = null,
       exceedsA = false,
       exceedsB = false,
       tdoaRecordings = const [],
       requiredRecordings = policy.requiredRecordings,
       locationFromAMeters = null,
       locationSpreadMeters = null,
       locationToleranceMeters = null,
       sensorSpacingMeters = null,
       tdoaValidation = TdoaValidationStatus.notProcessed,
       missing = ['Vibration waveforms: $reason'],
       diagnostics = const [];

  /// V: abnormal vibration against the condition's own baseline.
  final EvidenceStatus vibration;
  final String vibrationSummary;

  /// T: reliable, confirmed TDOA.
  final EvidenceStatus tdoa;
  final String tdoaSummary;

  final VibrationLeakPolicy policy;

  /// The recording V was evaluated on.
  final WaveformRecordingRef? recording;
  final String? deviceId;
  final String? operatingCondition;
  final OperatingBaseline? baseline;

  /// Processed waveform RMS per sensor, in m/s².
  final double? rmsA;
  final double? rmsB;
  final bool exceedsA;
  final bool exceedsB;

  /// The consecutive reliable recordings behind T, oldest first.
  final List<WaveformRecordingRef> tdoaRecordings;
  final int requiredRecordings;

  /// The latest location estimate, its spread across [tdoaRecordings] and
  /// the consistency tolerance. Reported only while T is present.
  final double? locationFromAMeters;
  final double? locationSpreadMeters;
  final double? locationToleranceMeters;
  final double? sensorSpacingMeters;
  final TdoaValidationStatus tdoaValidation;

  /// A declared change of operating condition was seen; readings before
  /// this time do not count toward confirmation.
  final DateTime? settlingUntil;

  /// Identifies the policy, baselines and calibration in force.
  final String setupVersion;
  final List<String> missing;
  final List<String> diagnostics;

  Map<String, Object?> toJson() => {
    'vibration_status': vibration.name,
    'vibration_summary': vibrationSummary,
    'tdoa_status': tdoa.name,
    'tdoa_summary': tdoaSummary,
    'recording': recording?.toJson(),
    'device_id': deviceId,
    'operating_condition': operatingCondition,
    'baseline': baseline?.toJson(),
    'waveform_rms_a_m_s2': rmsA,
    'waveform_rms_b_m_s2': rmsB,
    'exceeds_baseline_a': exceedsA,
    'exceeds_baseline_b': exceedsB,
    'tdoa_recordings': [for (final r in tdoaRecordings) r.toJson()],
    'required_recordings': requiredRecordings,
    'location_from_a_m': locationFromAMeters,
    'location_spread_m': locationSpreadMeters,
    'location_tolerance_m': locationToleranceMeters,
    'sensor_spacing_m': sensorSpacingMeters,
    'tdoa_validation': tdoaValidation.name,
    'setup_version': setupVersion,
    'policy_provisional': policy.isProvisional,
  };
}

/// What [VibrationEvidenceTracker.observe] changed.
class WaveformUpdate {
  const WaveformUpdate({this.newRecording = false, this.restart = false});

  /// A recording not seen before was evaluated.
  final bool newRecording;

  /// Confirmation must restart: the policy, baselines, calibration or
  /// declared operating condition changed.
  final bool restart;
}

class _Observation {
  _Observation({
    required this.ref,
    required this.deviceId,
    required this.condition,
    required this.vibration,
    required this.vibrationSummary,
    required this.tdoa,
    required this.tdoaSummary,
    required this.sequence,
    required this.validation,
    this.baseline,
    this.rmsA,
    this.rmsB,
    this.exceedsA = false,
    this.exceedsB = false,
    this.spread,
    this.tolerance,
    this.spacing,
    this.missing = const [],
    this.diagnostics = const [],
  });

  final WaveformRecordingRef ref;
  final String? deviceId;
  final String? condition;
  final EvidenceStatus vibration;
  final String vibrationSummary;
  final EvidenceStatus tdoa;
  final String tdoaSummary;
  final List<WaveformRecordingRef> sequence;
  final TdoaValidationStatus validation;
  final OperatingBaseline? baseline;
  final double? rmsA, rmsB;
  final bool exceedsA, exceedsB;
  final double? spread, tolerance, spacing;
  final List<String> missing;
  final List<String> diagnostics;
}

class _Seen {
  const _Seen({
    required this.deviceId,
    required this.clock,
    required this.condition,
    required this.wallStart,
    required this.wallEnd,
    this.deviceStartMicros,
    this.deviceEndMicros,
  });

  final String? deviceId;
  final String clock;
  final String? condition;
  final DateTime wallStart;
  final DateTime wallEnd;
  final int? deviceStartMicros;
  final int? deviceEndMicros;
}

/// Turns the stream of live TDOA states into V and T evidence.
///
/// Only a recording with a new `recording_id` can advance anything, so
/// repeated database events, calibration edits and UI refreshes never add
/// confirmation. T needs [VibrationLeakPolicy.requiredRecordings] fresh,
/// consecutive, non-overlapping reliable recordings whose locations agree.
class VibrationEvidenceTracker {
  DetectionSetup _setup = DetectionSetup.none;
  String _setupSignature = DetectionSetup.none.signature;
  String _calibrationSignature = '';

  /// Remembered across interruptions so a recording is never reused.
  String? _lastRecordingId;
  _Seen? _last;

  _Observation? _latest;
  final List<WaveformRecordingRef> _sequence = [];
  DateTime? _settlingUntil;
  String _waiting = 'no paired waveform recording has been received.';

  VibrationLeakPolicy get policy => _setup.policy;
  DetectionSetup get setup => _setup;

  /// A short hash of the policy, baselines, calibration and TDOA thresholds.
  String get setupVersion =>
      'vib-${_fnv('$_setupSignature|$_calibrationSignature')}';

  WaveformUpdate observe(TdoaLiveState state) {
    var restart = false;
    switch (state.status) {
      case TdoaLiveStatus.connecting:
        return const WaveformUpdate();
      case TdoaLiveStatus.unavailable:
        _waiting =
            'the waveform database cannot be read'
            '${state.detail == null ? '' : ' (${state.detail})'}.';
        _breakSequence();
        _latest = null;
        return const WaveformUpdate();
      case TdoaLiveStatus.waitingForRecordings:
      case TdoaLiveStatus.incompatibleRecording:
      case TdoaLiveStatus.calibrationRequired:
      case TdoaLiveStatus.processed:
        break;
    }

    if (state.detection.signature != _setupSignature) {
      _setup = state.detection;
      _setupSignature = state.detection.signature;
      restart = true;
    }
    if (state.recording != null) {
      final calibration = _calibrationKey(state);
      if (calibration != _calibrationSignature) {
        // Only a change counts; the first parse after start is not one.
        if (_calibrationSignature.isNotEmpty) restart = true;
        _calibrationSignature = calibration;
      }
    }
    if (restart) {
      _breakSequence();
      _latest = null;
      _waiting = 'the detection setup changed; waiting for a new recording.';
    }

    if (state.status == TdoaLiveStatus.waitingForRecordings) {
      _waiting = 'no paired waveform recording has been received.';
      return WaveformUpdate(restart: restart);
    }
    if (state.status == TdoaLiveStatus.incompatibleRecording) {
      _waiting =
          'the latest recording does not match the data contract '
          '(${state.problems.map((p) => p.message).join(' ')}).';
      _breakSequence();
      _latest = null;
      return WaveformUpdate(restart: restart);
    }

    final recording = state.recording!;
    if (recording.recordingId == _lastRecordingId) {
      return WaveformUpdate(restart: restart);
    }
    _lastRecordingId = recording.recordingId;
    final update = _ingest(state, recording);
    return WaveformUpdate(newRecording: true, restart: restart || update);
  }

  /// Evaluates a recording not seen before. Returns true when the declared
  /// operating condition changed.
  bool _ingest(TdoaLiveState state, TdoaRecordingPair recording) {
    final p = policy;
    final fs = recording.sampleRateHz;
    final n = recording.sampleCount;
    if (!fs.isFinite || fs <= 0 || n < 2) {
      _waiting =
          'recording ${recording.recordingId} has no usable sampling '
          'rate or window, so its timing is unknown.';
      _breakSequence();
      _latest = null;
      _last = null;
      return false;
    }
    final duration = Duration(microseconds: (n * 1e6 / fs).round());
    final wallStart = recording.measuredAt;
    final wallEnd = wallStart.add(duration);
    final a0 = recording.a.firstSampleMicros;
    final b0 = recording.b.firstSampleMicros;
    final deviceStart = a0 == null || b0 == null ? null : math.min(a0, b0);
    final deviceEnd = a0 == null || b0 == null
        ? null
        : math.max(a0, b0) + duration.inMicroseconds;
    final seen = _Seen(
      deviceId: recording.deviceId,
      clock: recording.clock,
      condition: recording.operatingCondition,
      wallStart: wallStart,
      wallEnd: wallEnd,
      deviceStartMicros: deviceStart,
      deviceEndMicros: deviceEnd,
    );

    final previous = _last;
    final diagnostics = <String>[];
    var conditionChanged = false;
    if (previous != null) {
      final sameClock =
          previous.deviceId == seen.deviceId && previous.clock == seen.clock;
      final rebooted =
          sameClock &&
          deviceStart != null &&
          previous.deviceStartMicros != null &&
          deviceStart < previous.deviceStartMicros!;
      final overlapsDevice =
          sameClock &&
          !rebooted &&
          deviceStart != null &&
          previous.deviceEndMicros != null &&
          deviceStart < previous.deviceEndMicros!;
      if (overlapsDevice || wallStart.isBefore(previous.wallEnd)) {
        // Overlapping or out-of-order windows share samples with an earlier
        // recording, so they are not independent evidence.
        _waiting =
            'recording ${recording.recordingId} overlaps or precedes '
            'the previous recording, so it is not independent evidence.';
        _breakSequence();
        _latest = null;
        return false;
      }
      if (!sameClock) {
        diagnostics.add(
          'The recording device or clock changed; TDOA '
          'confirmation restarted.',
        );
        _breakSequence();
      } else if (rebooted) {
        diagnostics.add(
          'The recording device clock restarted (reboot); TDOA '
          'confirmation restarted.',
        );
        _breakSequence();
      } else if (wallStart.difference(previous.wallEnd) >
          p.waveformMaxInterval) {
        diagnostics.add(
          'More than ${p.waveformMaxInterval.inSeconds} s '
          'passed since the previous recording, so they are not '
          'consecutive; TDOA confirmation restarted.',
        );
        _breakSequence();
      }
      if (previous.condition != seen.condition) {
        conditionChanged = true;
        _settlingUntil = wallStart.add(p.valveSettling);
        diagnostics.add(
          'The declared operating condition changed from '
          '${previous.condition ?? 'undeclared'} to '
          '${seen.condition ?? 'undeclared'} (a known valve movement); '
          'readings settle for ${p.valveSettling.inSeconds} s.',
        );
        _breakSequence();
      }
    }
    _last = seen;

    if (recording.captureFlags.isNotEmpty) {
      diagnostics.add(
        'Recording ${recording.recordingId} was flagged at capture '
        '(${recording.captureFlags.join('; ')}); it cannot confirm TDOA.',
      );
    }
    final missing = <String>[];
    final v = _vibration(recording, missing);
    final t = _tdoa(state, recording, wallStart, wallEnd, missing, diagnostics);

    _latest = _Observation(
      ref: t.ref,
      deviceId: recording.deviceId,
      condition: recording.operatingCondition,
      vibration: v.status,
      vibrationSummary: v.summary,
      tdoa: t.status,
      tdoaSummary: t.summary,
      sequence: List.unmodifiable(_sequence),
      validation: state.status == TdoaLiveStatus.processed
          ? (state.awaitingHardwareValidation
                ? TdoaValidationStatus.awaitingHardwareValidation
                : TdoaValidationStatus.validated)
          : TdoaValidationStatus.notProcessed,
      baseline: v.baseline,
      rmsA: v.rmsA,
      rmsB: v.rmsB,
      exceedsA: v.exceedsA,
      exceedsB: v.exceedsB,
      spread: t.spread,
      tolerance: t.tolerance,
      spacing: state.calibration?.sensorSpacingMeters,
      missing: missing,
      diagnostics: diagnostics,
    );
    return conditionChanged;
  }

  ({
    EvidenceStatus status,
    String summary,
    OperatingBaseline? baseline,
    double? rmsA,
    double? rmsB,
    bool exceedsA,
    bool exceedsB,
  })
  _vibration(TdoaRecordingPair recording, List<String> missing) {
    ({
      EvidenceStatus status,
      String summary,
      OperatingBaseline? baseline,
      double? rmsA,
      double? rmsB,
      bool exceedsA,
      bool exceedsB,
    })
    unavailable(String why, [OperatingBaseline? baseline]) {
      missing.add('Abnormal vibration: $why');
      return (
        status: EvidenceStatus.unavailable,
        summary: 'Abnormal vibration not evaluated: $why',
        baseline: baseline,
        rmsA: null,
        rmsB: null,
        exceedsA: false,
        exceedsB: false,
      );
    }

    final condition = recording.operatingCondition;
    if (condition == null) {
      return unavailable(
        'recording ${recording.recordingId} does not declare its operating '
        'condition, so no non-leak baseline can be chosen.',
      );
    }
    final baseline = _setup.baselines[condition];
    if (baseline == null) {
      final problems = _setup.problems.isEmpty
          ? ''
          : ' (${_setup.problems.join(' ')})';
      return unavailable(
        'no measured non-leak baseline exists for operating condition '
        '"$condition"$problems.',
      );
    }
    final mismatch = baseline.incompatibilities(recording);
    if (mismatch.isNotEmpty) {
      return unavailable(
        'baseline ${baseline.baselineId} was measured with different '
        'acquisition settings (${mismatch.join('; ')}).',
        baseline,
      );
    }
    double? rms(TdoaChannel channel) {
      if (!channel.available || channel.samples.isEmpty) return null;
      if (channel.samples.any((s) => !s.isFinite)) return null;
      return _meanRemovedRms(channel.samples);
    }

    final rmsA = rms(recording.a);
    final rmsB = rms(recording.b);
    if (rmsA == null || rmsB == null) {
      return unavailable(
        '${rmsA == null ? 'Sensor A' : 'Sensor B'} has no usable waveform in '
        'recording ${recording.recordingId}.',
        baseline,
      );
    }
    final exceedsA = rmsA > baseline.rmsP99A;
    final exceedsB = rmsB > baseline.rmsP99B;
    String line(String name, double rms, double p99, bool exceeds) =>
        '$name ${_n(rms, 4)} m/s² ${exceeds ? '>' : '≤'} its P99 '
        '${_n(p99, 4)}';
    final comparison =
        '${line('A', rmsA, baseline.rmsP99A, exceedsA)}; '
        '${line('B', rmsB, baseline.rmsP99B, exceedsB)} '
        '(baseline ${baseline.baselineId}, condition $condition)';
    final present = exceedsA || exceedsB;
    return (
      status: present ? EvidenceStatus.present : EvidenceStatus.absent,
      summary: present
          ? 'Abnormal vibration: $comparison.'
          : 'Vibration within baseline: $comparison.',
      baseline: baseline,
      rmsA: rmsA,
      rmsB: rmsB,
      exceedsA: exceedsA,
      exceedsB: exceedsB,
    );
  }

  ({
    EvidenceStatus status,
    String summary,
    WaveformRecordingRef ref,
    double? spread,
    double? tolerance,
  })
  _tdoa(
    TdoaLiveState state,
    TdoaRecordingPair recording,
    DateTime wallStart,
    DateTime wallEnd,
    List<String> missing,
    List<String> diagnostics,
  ) {
    final p = policy;
    final result = state.result;
    final calibration = state.calibration;
    final ref = WaveformRecordingRef(
      recordingId: recording.recordingId,
      capturedAt: wallStart,
      endsAt: wallEnd,
      distanceFromAMeters: result != null && result.isValid
          ? result.distanceFromAMeters
          : null,
      correlationScore: result?.correlationScore,
      secondaryPeakRatio: result?.diagnostics?.secondaryPeakRatio,
    );
    if (state.status != TdoaLiveStatus.processed ||
        result == null ||
        calibration == null) {
      _breakSequence();
      final why = state.calibrationProblems.isEmpty
          ? 'no rig calibration is available.'
          : 'calibration required (${state.calibrationProblems.join(' ')}).';
      missing.add('TDOA: $why');
      return (
        status: EvidenceStatus.unavailable,
        summary: 'TDOA not evaluated: $why',
        ref: ref,
        spread: null,
        tolerance: null,
      );
    }

    final problems = <String>[
      for (final r in result.rejections) '${r.code.label}: ${r.message}',
    ];
    final score = result.correlationScore;
    final ratio = result.diagnostics?.secondaryPeakRatio;
    if (result.isValid) {
      if (score == null || score < p.minCorrelationScore) {
        problems.add(
          'Correlation ${score == null ? 'not computed' : _n(score)} is below '
          'the ${_n(p.minCorrelationScore)} minimum.',
        );
      }
      if (ratio == null || ratio > p.maxSecondaryPeakRatio) {
        problems.add(
          'Secondary/main peak ratio '
          '${ratio == null ? 'not computed' : _n(ratio)} is above the '
          '${_n(p.maxSecondaryPeakRatio)} maximum.',
        );
      }
      if (ref.distanceFromAMeters == null) {
        problems.add('No location estimate was produced.');
      }
    }
    final tolerance = p.locationToleranceMeters(
      recording.sampleRateHz,
      calibration.propagationSpeedMetersPerSecond,
    );
    if (problems.isNotEmpty) {
      _breakSequence();
      return (
        status: EvidenceStatus.absent,
        summary:
            'TDOA not reliable for recording ${recording.recordingId}: '
            '${problems.join(' ')}',
        ref: ref,
        spread: null,
        tolerance: tolerance,
      );
    }

    _sequence.add(ref);
    while (_sequence.length > p.requiredRecordings) {
      _sequence.removeAt(0);
    }
    var spread = _spread(_sequence);
    if (spread > tolerance) {
      diagnostics.add(
        'Location estimates moved by ${_n(spread)} m, more than the '
        '${_n(tolerance)} m consistency tolerance; TDOA confirmation '
        'restarted from this recording.',
      );
      _sequence
        ..clear()
        ..add(ref);
      spread = 0;
    }
    final count = _sequence.length;
    final confirmed = count >= p.requiredRecordings;
    final where =
        '${_n(ref.distanceFromAMeters!)} m from Sensor A, correlation '
        '${_n(score!)} (similarity, not leak probability), peak ratio '
        '${_n(ratio!)}';
    return (
      status: confirmed ? EvidenceStatus.present : EvidenceStatus.absent,
      summary: confirmed
          ? 'Reliable TDOA: $count consecutive recordings agree within '
                '${_n(tolerance)} m (spread ${_n(spread)} m); latest $where. '
                'A correlated source is not necessarily a leak.'
          : 'TDOA confirming: $count of ${p.requiredRecordings} consecutive '
                'reliable recordings; latest $where.',
      ref: ref,
      spread: spread,
      tolerance: tolerance,
    );
  }

  /// The evidence for a telemetry frame observed at [at].
  VibrationEvidence evidenceAt(DateTime at) {
    final p = policy;
    final latest = _latest;
    if (latest == null) {
      return VibrationEvidence.unavailable(
        _waiting,
        policy: p,
        setupVersion: setupVersion,
        settlingUntil: _settlingUntil,
      );
    }
    final age = at.difference(latest.ref.endsAt);
    if (age.abs() > p.waveformMaxAge) {
      return VibrationEvidence.unavailable(
        'the latest recording (${latest.ref.recordingId}) ended '
        '${age.isNegative ? '${(-age).inSeconds} s after' : '${age.inSeconds} s before'} '
        'this reading, beyond the ${p.waveformMaxAge.inSeconds} s freshness '
        'limit.',
        policy: p,
        setupVersion: setupVersion,
        settlingUntil: _settlingUntil,
      );
    }
    final confirmed = latest.tdoa == EvidenceStatus.present;
    return VibrationEvidence(
      vibration: latest.vibration,
      vibrationSummary: latest.vibrationSummary,
      tdoa: latest.tdoa,
      tdoaSummary: latest.tdoaSummary,
      policy: p,
      recording: latest.ref,
      deviceId: latest.deviceId,
      operatingCondition: latest.condition,
      baseline: latest.baseline,
      rmsA: latest.rmsA,
      rmsB: latest.rmsB,
      exceedsA: latest.exceedsA,
      exceedsB: latest.exceedsB,
      tdoaRecordings: latest.sequence,
      requiredRecordings: p.requiredRecordings,
      locationFromAMeters: confirmed ? latest.ref.distanceFromAMeters : null,
      locationSpreadMeters: confirmed ? latest.spread : null,
      locationToleranceMeters: latest.tolerance,
      sensorSpacingMeters: latest.spacing,
      tdoaValidation: latest.validation,
      settlingUntil: _settlingUntil,
      setupVersion: setupVersion,
      missing: latest.missing,
      diagnostics: latest.diagnostics,
    );
  }

  /// Monitoring was interrupted (pause, resume, account change). The
  /// sequence and latest evidence are dropped; the seen-recording memory is
  /// kept so a re-delivered recording cannot count again.
  void interrupt() {
    _breakSequence();
    _latest = null;
    _waiting = 'monitoring was interrupted; waiting for a new recording.';
  }

  void _breakSequence() => _sequence.clear();

  static String _calibrationKey(TdoaLiveState state) {
    final c = state.calibration;
    final t = state.thresholds;
    return [
      state.status.name,
      c?.sensorSpacingMeters,
      c?.propagationSpeedMetersPerSecond,
      c?.timingBiasSeconds,
      c?.hardwareValidated,
      t.minSignalRmsMetersPerSecondSquared,
      t.minCorrelationScore,
      t.maxSecondaryPeakRatio,
      t.minOverlapSamples,
      t.minOverlapFraction,
      t.physicalLimitToleranceSamples,
      t.minSamplesAcrossMaxDelay,
      t.maxChannelStartOffsetSeconds,
      t.maxDroppedSamples,
      t.isProvisional,
    ].join('|');
  }

  static double _spread(List<WaveformRecordingRef> refs) {
    final positions = [for (final r in refs) r.distanceFromAMeters!];
    return positions.reduce(math.max) - positions.reduce(math.min);
  }

  static double _meanRemovedRms(List<double> samples) {
    var sum = 0.0;
    for (final s in samples) {
      sum += s;
    }
    final mean = sum / samples.length;
    var squares = 0.0;
    for (final s in samples) {
      squares += (s - mean) * (s - mean);
    }
    return math.sqrt(squares / samples.length);
  }

  static String _n(double v, [int digits = 2]) => v.toStringAsFixed(digits);

  static String _fnv(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
