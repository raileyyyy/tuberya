import '../../models/pipe_telemetry.dart';
import '../../models/tdoa_live_state.dart';
import '../detection/detection_config.dart';
import '../detection/flow_interval.dart';
import '../detection/leak_classifier.dart';
import '../detection/vibration_evidence.dart';
import '../detection/vibration_policy.dart';
import 'frame_gate.dart';
import 'incident_policy.dart';
import 'sustained_tracker.dart';

/// The telemetry connection, independent of what the readings say.
enum MonitoringConnection {
  /// Not monitoring (signed out or not started).
  idle,

  /// Subscribed; no fresh dated frame yet.
  waiting,

  /// Fresh frames are arriving.
  receiving,

  /// The newest frame is older than the stale-after limit.
  stale,

  /// The telemetry source failed or is unavailable.
  offline,

  /// Monitoring is paused while the app is in the background.
  paused,
}

/// What the dashboard shows. Connection and data-quality states take
/// precedence over leak conditions.
enum MonitoringDisplay {
  normal,

  /// An abnormal reading is being confirmed but is not yet sustained.
  confirming,

  /// Sustained flow or pressure anomaly without qualifying vibration
  /// evidence. Advisory: no incident.
  hydraulicWarning,

  /// Sustained abnormal vibration without a reliable TDOA localization.
  /// Advisory: no incident.
  vibrationAnomaly,
  suspect,
  leakDetected,
  insufficientData,
  stale,
  offline,
  waiting,
  paused,
}

extension MonitoringDisplayLabel on MonitoringDisplay {
  String get label => switch (this) {
    MonitoringDisplay.normal => 'Normal',
    MonitoringDisplay.confirming => 'Checking unusual reading',
    MonitoringDisplay.hydraulicWarning => 'Hydraulic Warning',
    MonitoringDisplay.vibrationAnomaly => 'Vibration Anomaly',
    MonitoringDisplay.suspect => 'Suspected Leak',
    MonitoringDisplay.leakDetected => 'Leak Detected',
    MonitoringDisplay.insufficientData => 'Insufficient Data',
    MonitoringDisplay.stale => 'Stale',
    MonitoringDisplay.offline => 'Offline',
    MonitoringDisplay.waiting => 'Waiting for readings',
    MonitoringDisplay.paused => 'Paused',
  };

  /// Whether this state reports a leak condition (as opposed to a
  /// connection or data-quality state).
  bool get isCondition =>
      this == MonitoringDisplay.normal ||
      this == MonitoringDisplay.confirming ||
      this == MonitoringDisplay.hydraulicWarning ||
      this == MonitoringDisplay.vibrationAnomaly ||
      this == MonitoringDisplay.suspect ||
      this == MonitoringDisplay.leakDetected;
}

/// Everything the dashboard needs to present the current monitoring state.
class MonitoringSnapshot {
  const MonitoringSnapshot({
    required this.connection,
    required this.config,
    required this.evaluatedAt,
    this.policy = VibrationLeakPolicy.proposed,
    this.latestFrame,
    this.latestSeenAt,
    this.classification,
    this.sustainedLevel,
    this.abnormalFor,
    this.confirmingFor,
    this.settling = false,
    this.detail,
    this.lastVerdict,
    this.acceptedFrames = 0,
    this.rejectedFrames = 0,
  });

  final MonitoringConnection connection;
  final DetectionConfig config;

  /// The vibration-led policy in force.
  final VibrationLeakPolicy policy;

  /// When freshness was last checked.
  final DateTime evaluatedAt;

  /// The newest accepted frame.
  final PipeTelemetry? latestFrame;

  /// Observation time of the newest frame seen, accepted or stale.
  final DateTime? latestSeenAt;

  /// The newest accepted frame's classification.
  final Classification? classification;
  final MonitoringLevel? sustainedLevel;

  /// How long the current abnormal streak has lasted.
  final Duration? abnormalFor;

  /// How long the condition being confirmed has lasted, measured against
  /// [requiredDuration].
  final Duration? confirmingFor;

  /// Inside the settling window: readings are shown but not counted.
  final bool settling;

  /// A human-readable note about the connection or the last frame.
  final String? detail;
  final FrameVerdict? lastVerdict;
  final int acceptedFrames;
  final int rejectedFrames;

  /// How long the current reading's condition must last to be sustained.
  Duration get requiredDuration => switch (classification?.leakRule) {
    LeakRule.hydraulicCorroborated => policy.corroboratedLeakConfirmation,
    LeakRule.flowSupported => policy.leakConfirmation,
    _ => config.sustainedDuration,
  };

  MonitoringDisplay get display {
    switch (connection) {
      case MonitoringConnection.offline:
        return MonitoringDisplay.offline;
      case MonitoringConnection.paused:
        return MonitoringDisplay.paused;
      case MonitoringConnection.idle:
      case MonitoringConnection.waiting:
        return MonitoringDisplay.waiting;
      case MonitoringConnection.stale:
        return MonitoringDisplay.stale;
      case MonitoringConnection.receiving:
        break;
    }
    final classification = this.classification;
    if (classification == null) return MonitoringDisplay.waiting;
    if (classification.level == MonitoringLevel.insufficientData) {
      return MonitoringDisplay.insufficientData;
    }
    if (sustainedLevel == MonitoringLevel.leakDetected) {
      return MonitoringDisplay.leakDetected;
    }
    if (sustainedLevel == MonitoringLevel.suspect) {
      return MonitoringDisplay.suspect;
    }
    if (sustainedLevel == MonitoringLevel.hydraulicWarning) {
      return MonitoringDisplay.hydraulicWarning;
    }
    if (sustainedLevel == MonitoringLevel.vibrationAnomaly) {
      return MonitoringDisplay.vibrationAnomaly;
    }
    if (classification.level.isAbnormal || classification.level.isAdvisory) {
      return MonitoringDisplay.confirming;
    }
    return MonitoringDisplay.normal;
  }

  MonitoringSnapshot copyWith({
    MonitoringConnection? connection,
    DetectionConfig? config,
    DateTime? evaluatedAt,
    VibrationLeakPolicy? policy,
    PipeTelemetry? latestFrame,
    DateTime? latestSeenAt,
    Classification? classification,
    MonitoringLevel? sustainedLevel,
    Duration? abnormalFor,
    Duration? confirmingFor,
    bool? settling,
    String? detail,
    FrameVerdict? lastVerdict,
    int? acceptedFrames,
    int? rejectedFrames,
    bool clearSustained = false,
    bool clearDetail = false,
  }) {
    return MonitoringSnapshot(
      connection: connection ?? this.connection,
      config: config ?? this.config,
      evaluatedAt: evaluatedAt ?? this.evaluatedAt,
      policy: policy ?? this.policy,
      latestFrame: latestFrame ?? this.latestFrame,
      latestSeenAt: latestSeenAt ?? this.latestSeenAt,
      classification: classification ?? this.classification,
      sustainedLevel: clearSustained
          ? null
          : sustainedLevel ?? this.sustainedLevel,
      abnormalFor: clearSustained ? null : abnormalFor ?? this.abnormalFor,
      confirmingFor: clearSustained
          ? null
          : confirmingFor ?? this.confirmingFor,
      settling: settling ?? this.settling,
      detail: clearDetail ? null : detail ?? this.detail,
      lastVerdict: lastVerdict ?? this.lastVerdict,
      acceptedFrames: acceptedFrames ?? this.acceptedFrames,
      rejectedFrames: rejectedFrames ?? this.rejectedFrames,
    );
  }
}

class EngineResult {
  const EngineResult({
    required this.verdict,
    required this.snapshot,
    this.flow,
    this.classification,
    this.step,
    this.decision = IncidentDecision.none,
  });

  final FrameVerdict verdict;
  final MonitoringSnapshot snapshot;
  final FlowInterval? flow;
  final Classification? classification;
  final SustainedStep? step;
  final IncidentDecision decision;
}

/// Pure monitoring pipeline: frame gate → matched flow interval →
/// classification (with the latest waveform evidence) → sustained
/// condition → incident decision.
///
/// Two inputs arrive independently: 5 s telemetry frames through [ingest]
/// and paired waveform recordings through [observeWaveforms]. Only frames
/// advance confirmation; waveforms only update the V and T evidence the
/// next frame is classified with.
///
/// It owns no timers, streams or storage. Callers inject the time and the
/// open incident, which keeps every behaviour testable.
class MonitoringEngine {
  MonitoringEngine({
    required DetectionConfig config,
    required DateTime startedAt,
    bool armed = true,
  }) : _config = config,
       _tracker = SustainedTracker(
         sustainedDuration: config.sustainedDuration,
         leakDuration: VibrationLeakPolicy.proposed.leakConfirmation,
         corroboratedLeakDuration:
             VibrationLeakPolicy.proposed.corroboratedLeakConfirmation,
         continuityGap: VibrationLeakPolicy.proposed.acquisitionContinuityLimit,
         rearmAfter: config.rearmAfter,
         armed: armed,
       ),
       _settlingUntil = startedAt.add(config.settlingWindow) {
    _snapshot = MonitoringSnapshot(
      connection: MonitoringConnection.waiting,
      config: config,
      evaluatedAt: startedAt,
    );
  }

  final FrameGate _gate = FrameGate();
  final SustainedTracker _tracker;
  final VibrationEvidenceTracker _vibration = VibrationEvidenceTracker();
  DetectionConfig _config;
  DateTime _settlingUntil;
  late MonitoringSnapshot _snapshot;

  /// The previous accepted frame that the next one is paired with to derive
  /// interval-average flow. Cleared on any interruption.
  PipeTelemetry? _pairFrame;

  /// Acquisition clock: a frame's time on the board's own uptime, anchored
  /// to the first frame of a continuous run. Upload and delivery delays do
  /// not move it, so confirmation is measured in acquisition time.
  DateTime? _anchorAt;
  int? _anchorUptimeMs;
  int? _lastUptimeMs;
  DateTime? _lastAcquisitionAt;

  MonitoringSnapshot get snapshot => _snapshot;
  DetectionConfig get config => _config;
  VibrationLeakPolicy get policy => _vibration.policy;
  bool get armed => _tracker.armed;

  /// Adopts the rearm state saved by another monitor on this phone (the
  /// background monitor writes it while the app is hidden).
  set armed(bool value) => _tracker.armed = value;

  /// Applies a new live TDOA state: a new paired recording, or a change of
  /// baselines, policy or calibration. A repeated recording changes
  /// nothing. A changed setup or a declared change of operating condition
  /// restarts confirmation, so time never accumulates across them.
  WaveformUpdate observeWaveforms(
    TdoaLiveState state, {
    required DateTime now,
  }) {
    final update = _vibration.observe(state);
    _applyPolicy();
    if (update.restart) {
      _tracker.breakContinuity();
      _snapshot = _snapshot.copyWith(
        evaluatedAt: now,
        policy: policy,
        clearSustained: true,
        detail:
            'The vibration detection setup or the declared operating '
            'condition changed; confirmation restarted.',
      );
    } else {
      _snapshot = _snapshot.copyWith(policy: policy);
    }
    return update;
  }

  void _applyPolicy() {
    final p = policy;
    _tracker
      ..leakDuration = p.leakConfirmation
      ..corroboratedLeakDuration = p.corroboratedLeakConfirmation
      ..continuityGap = p.acquisitionContinuityLimit;
  }

  /// The acquisition time of [frame], and whether acquisition was not
  /// continuous since the previous accepted frame (missing uptime, reboot,
  /// or an uptime gap above the continuity limit).
  ({DateTime at, bool broken}) _acquisition(PipeTelemetry frame, DateTime at) {
    final uptime = frame.uptimeMs;
    final last = _lastUptimeMs;
    if (uptime == null) {
      _anchorAt = null;
      _anchorUptimeMs = null;
      _lastUptimeMs = null;
      _lastAcquisitionAt = null;
      return (at: at, broken: true);
    }
    if (last != null && uptime == last && _lastAcquisitionAt != null) {
      return (at: _lastAcquisitionAt!, broken: false);
    }
    final continuous =
        last != null &&
        _anchorAt != null &&
        uptime > last &&
        uptime - last <= policy.acquisitionContinuityLimit.inMilliseconds;
    if (!continuous) {
      _anchorAt = at;
      _anchorUptimeMs = uptime;
    }
    _lastUptimeMs = uptime;
    final acquired = _anchorAt!.add(
      Duration(milliseconds: uptime - _anchorUptimeMs!),
    );
    _lastAcquisitionAt = acquired;
    return (at: acquired, broken: last != null && !continuous);
  }

  EngineResult ingest(
    PipeTelemetry frame, {
    required DateTime now,
    OpenIncidentRef? openIncident,
  }) {
    final verdict = _gate.consider(
      frame,
      now: now,
      staleAfter: _config.staleAfter,
    );
    if (verdict != FrameVerdict.accepted) {
      final newest = _gate.newestSeen?.recordedAt;
      _snapshot = _snapshot.copyWith(
        lastVerdict: verdict,
        rejectedFrames: _snapshot.rejectedFrames + 1,
        latestSeenAt: newest,
        evaluatedAt: now,
        detail: switch (verdict) {
          FrameVerdict.duplicate => 'A repeated frame was ignored.',
          FrameVerdict.outOfOrder =>
            'An older, out-of-order frame was ignored.',
          FrameVerdict.undated =>
            'A frame without a usable time was not classified.',
          FrameVerdict.stale =>
            'The newest frame is older than '
                '${_config.staleAfter.inSeconds} s.',
          FrameVerdict.accepted => null,
        },
      );
      if (verdict == FrameVerdict.stale ||
          (verdict == FrameVerdict.undated && _snapshot.latestFrame == null)) {
        _snapshot = _snapshot.copyWith(
          connection: verdict == FrameVerdict.stale
              ? MonitoringConnection.stale
              : MonitoringConnection.waiting,
        );
      }
      return EngineResult(verdict: verdict, snapshot: _snapshot);
    }

    final at = frame.recordedAt!;
    final previous = _pairFrame;
    _pairFrame = frame;
    final FlowInterval flow;
    if (previous == null) {
      flow = const FlowInterval.unavailable(FlowIntervalStatus.firstFrame);
    } else if (at.difference(previous.recordedAt!) > _config.continuityGap) {
      // Delivery gap on server time: conservative, even if the board's
      // acquisition was continuous.
      flow = const FlowInterval.unavailable(FlowIntervalStatus.gap);
    } else {
      flow = FlowInterval.derive(
        previous,
        frame,
        maxInterval: policy.acquisitionContinuityLimit,
      );
    }
    if (flow.breaksContinuity) _tracker.breakContinuity();
    final acquisition = _acquisition(frame, at);
    if (acquisition.broken) _tracker.breakContinuity();

    final vibration = _vibration.evidenceAt(at);
    final classification = LeakClassifier.classify(
      frame: frame,
      flow: flow,
      config: _config,
      observedAt: at,
      vibration: vibration,
    );

    final valveSettlingUntil = vibration.settlingUntil;
    final settling =
        at.isBefore(_settlingUntil) ||
        (valveSettlingUntil != null && at.isBefore(valveSettlingUntil));
    SustainedStep? step;
    var decision = IncidentDecision.none;
    if (!settling) {
      final armedBefore = _tracker.armed;
      step = _tracker.observe(
        classification.level,
        acquisition.at,
        leakRule: classification.leakRule,
      );
      decision = IncidentPolicy.decide(
        step: step,
        open: openIncident,
        armed: armedBefore || step.rearmed,
        at: at,
      );
      if (decision.notifies) _tracker.armed = false;
    }

    _snapshot = MonitoringSnapshot(
      connection: MonitoringConnection.receiving,
      config: _config,
      evaluatedAt: now,
      policy: policy,
      latestFrame: frame,
      latestSeenAt: at,
      classification: classification,
      sustainedLevel: step?.sustainedLevel,
      abnormalFor: step?.abnormalFor,
      confirmingFor: switch (classification.leakRule) {
        LeakRule.hydraulicCorroborated => step?.corroboratedFor,
        LeakRule.flowSupported => step?.leakFor,
        LeakRule.none => step?.abnormalFor ?? step?.advisoryFor,
      },
      settling: settling,
      detail: flow.breaksContinuity ? flow.description : null,
      lastVerdict: verdict,
      acceptedFrames: _snapshot.acceptedFrames + 1,
      rejectedFrames: _snapshot.rejectedFrames,
    );
    return EngineResult(
      verdict: verdict,
      snapshot: _snapshot,
      flow: flow,
      classification: classification,
      step: step,
      decision: decision,
    );
  }

  /// Re-checks freshness only. It never feeds the sustained tracker, so a
  /// refresh timer or UI rebuild cannot advance a streak.
  MonitoringSnapshot refresh(DateTime now) {
    final seen = _snapshot.latestSeenAt;
    var connection = _snapshot.connection;
    if (connection == MonitoringConnection.receiving ||
        connection == MonitoringConnection.stale) {
      connection = seen != null && now.difference(seen) > _config.staleAfter
          ? MonitoringConnection.stale
          : connection;
    }
    _snapshot = _snapshot.copyWith(connection: connection, evaluatedAt: now);
    return _snapshot;
  }

  /// Applies a new configuration. The sustained streak restarts so no
  /// condition is confirmed under a mix of old and new settings.
  void updateConfig(DetectionConfig config, DateTime now) {
    final changed = config.version != _config.version;
    _config = config;
    _tracker
      ..sustainedDuration = config.sustainedDuration
      ..rearmAfter = config.rearmAfter;
    if (changed) {
      _tracker.breakContinuity();
      _settlingUntil = now.add(config.settlingWindow);
      _snapshot = _snapshot.copyWith(config: config, clearSustained: true);
    } else {
      _snapshot = _snapshot.copyWith(config: config);
    }
  }

  /// Marks an interruption (pause, resume, reconnection). The streak ends
  /// and no flow average spans the interruption. Open incidents are not
  /// affected and are never resolved by an interruption.
  void interrupt(
    DateTime now, {
    MonitoringConnection? connection,
    String? detail,
  }) {
    _tracker.breakContinuity();
    _vibration.interrupt();
    _pairFrame = null;
    _anchorAt = null;
    _anchorUptimeMs = null;
    _lastUptimeMs = null;
    _lastAcquisitionAt = null;
    _settlingUntil = now.add(_config.settlingWindow);
    _snapshot = _snapshot.copyWith(
      connection: connection,
      evaluatedAt: now,
      detail: detail,
      clearDetail: detail == null,
      clearSustained: true,
    );
  }

  void setConnection(
    MonitoringConnection connection, {
    required DateTime now,
    String? detail,
  }) {
    _snapshot = _snapshot.copyWith(
      connection: connection,
      evaluatedAt: now,
      detail: detail,
      clearDetail: detail == null,
    );
  }
}
