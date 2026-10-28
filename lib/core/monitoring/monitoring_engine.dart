import '../../models/pipe_telemetry.dart';
import '../detection/detection_config.dart';
import '../detection/flow_interval.dart';
import '../detection/leak_classifier.dart';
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
    MonitoringDisplay.suspect => 'Suspect',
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
      this == MonitoringDisplay.suspect ||
      this == MonitoringDisplay.leakDetected;
}

/// Everything the dashboard needs to present the current monitoring state.
class MonitoringSnapshot {
  const MonitoringSnapshot({
    required this.source,
    required this.connection,
    required this.config,
    required this.evaluatedAt,
    this.latestFrame,
    this.latestSeenAt,
    this.classification,
    this.sustainedLevel,
    this.abnormalFor,
    this.settling = false,
    this.detail,
    this.lastVerdict,
    this.acceptedFrames = 0,
    this.rejectedFrames = 0,
  });

  final TelemetrySource source;
  final MonitoringConnection connection;
  final DetectionConfig config;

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

  /// Inside the settling window: readings are shown but not counted.
  final bool settling;

  /// A human-readable note about the connection or the last frame.
  final String? detail;
  final FrameVerdict? lastVerdict;
  final int acceptedFrames;
  final int rejectedFrames;

  Duration get requiredDuration => config.sustainedDuration;
  bool get isSimulated => source == TelemetrySource.simulation;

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
    if (classification.level.isAbnormal) return MonitoringDisplay.confirming;
    return MonitoringDisplay.normal;
  }

  MonitoringSnapshot copyWith({
    MonitoringConnection? connection,
    DetectionConfig? config,
    DateTime? evaluatedAt,
    PipeTelemetry? latestFrame,
    DateTime? latestSeenAt,
    Classification? classification,
    MonitoringLevel? sustainedLevel,
    Duration? abnormalFor,
    bool? settling,
    String? detail,
    FrameVerdict? lastVerdict,
    int? acceptedFrames,
    int? rejectedFrames,
    bool clearSustained = false,
    bool clearDetail = false,
  }) {
    return MonitoringSnapshot(
      source: source,
      connection: connection ?? this.connection,
      config: config ?? this.config,
      evaluatedAt: evaluatedAt ?? this.evaluatedAt,
      latestFrame: latestFrame ?? this.latestFrame,
      latestSeenAt: latestSeenAt ?? this.latestSeenAt,
      classification: classification ?? this.classification,
      sustainedLevel: clearSustained
          ? null
          : sustainedLevel ?? this.sustainedLevel,
      abnormalFor: clearSustained ? null : abnormalFor ?? this.abnormalFor,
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
/// classification → sustained condition → incident decision.
///
/// It owns no timers, streams or storage. Callers inject the time and the
/// open incident, which keeps every behaviour testable.
class MonitoringEngine {
  MonitoringEngine({
    required DetectionConfig config,
    required this.source,
    required DateTime startedAt,
    bool armed = true,
  }) : _config = config,
       _tracker = SustainedTracker(
         sustainedDuration: config.sustainedDuration,
         continuityGap: config.continuityGap,
         rearmAfter: config.rearmAfter,
         armed: armed,
       ),
       _settlingUntil = startedAt.add(config.settlingWindow) {
    _snapshot = MonitoringSnapshot(
      source: source,
      connection: MonitoringConnection.waiting,
      config: config,
      evaluatedAt: startedAt,
    );
  }

  final TelemetrySource source;
  final FrameGate _gate = FrameGate();
  final SustainedTracker _tracker;
  DetectionConfig _config;
  DateTime _settlingUntil;
  late MonitoringSnapshot _snapshot;

  /// The previous accepted frame that the next one is paired with to derive
  /// interval-average flow. Cleared on any interruption.
  PipeTelemetry? _pairFrame;

  MonitoringSnapshot get snapshot => _snapshot;
  DetectionConfig get config => _config;
  bool get armed => _tracker.armed;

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
      flow = const FlowInterval.unavailable(FlowIntervalStatus.gap);
    } else {
      flow = FlowInterval.derive(
        previous,
        frame,
        maxInterval: _config.continuityGap,
      );
    }
    if (flow.breaksContinuity) _tracker.breakContinuity();

    final classification = LeakClassifier.classify(
      frame: frame,
      flow: flow,
      config: _config,
      observedAt: at,
      source: source,
    );

    final settling = at.isBefore(_settlingUntil);
    SustainedStep? step;
    var decision = IncidentDecision.none;
    if (!settling) {
      final armedBefore = _tracker.armed;
      step = _tracker.observe(classification.level, at);
      decision = IncidentPolicy.decide(
        step: step,
        open: openIncident,
        armed: armedBefore || step.rearmed,
        at: at,
      );
      if (decision.notifies) _tracker.armed = false;
    }

    _snapshot = MonitoringSnapshot(
      source: source,
      connection: MonitoringConnection.receiving,
      config: _config,
      evaluatedAt: now,
      latestFrame: frame,
      latestSeenAt: at,
      classification: classification,
      sustainedLevel: step?.sustainedLevel,
      abnormalFor: step?.abnormalFor,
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
      ..continuityGap = config.continuityGap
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
    _pairFrame = null;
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
