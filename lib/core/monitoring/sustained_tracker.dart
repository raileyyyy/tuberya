import '../detection/leak_classifier.dart';

/// The result of feeding one accepted classification to [SustainedTracker].
class SustainedStep {
  const SustainedStep({
    required this.sustainedLevel,
    required this.abnormalEdge,
    required this.leakEdge,
    required this.rearmed,
    required this.continuityBroken,
    this.abnormalFor,
    this.leakFor,
    this.normalFor,
  });

  /// The condition presented to users: suspect or leak once sustained,
  /// normal while readings are normal, null while an abnormal reading is
  /// still being confirmed or data are insufficient.
  final MonitoringLevel? sustainedLevel;

  /// This observation made an abnormal condition sustained.
  final bool abnormalEdge;

  /// This observation made a leak condition sustained.
  final bool leakEdge;

  /// Notifications became allowed again on this observation.
  final bool rearmed;

  /// A gap before this observation broke the previous streak.
  final bool continuityBroken;
  final Duration? abnormalFor;
  final Duration? leakFor;
  final Duration? normalFor;

  bool get isEdge => abnormalEdge || leakEdge;
}

/// Turns instantaneous classifications into a sustained condition.
///
/// Time is measured between observation timestamps, never by wall-clock
/// timers, so UI rebuilds and refresh timers cannot advance a streak. A gap
/// longer than the continuity gap, a reboot, or insufficient data ends the
/// streak. Edges fire once when a condition becomes sustained. [armed]
/// controls whether an edge may notify: it is cleared after a notification
/// and set again only after [rearmAfter] of continuous normal readings.
class SustainedTracker {
  SustainedTracker({
    required this.sustainedDuration,
    required this.continuityGap,
    required this.rearmAfter,
    this.armed = true,
  });

  Duration sustainedDuration;
  Duration continuityGap;
  Duration rearmAfter;
  bool armed;

  DateTime? _abnormalSince;
  DateTime? _leakSince;
  DateTime? _normalSince;
  DateTime? _lastObservedAt;
  MonitoringLevel? _established;

  DateTime? get abnormalSince => _abnormalSince;
  DateTime? get lastObservedAt => _lastObservedAt;

  SustainedStep observe(MonitoringLevel level, DateTime at) {
    var broken = false;
    final last = _lastObservedAt;
    if (last != null && at.difference(last) > continuityGap) {
      breakContinuity();
      broken = true;
    }
    _lastObservedAt = at;

    var rearmed = false;
    switch (level) {
      case MonitoringLevel.insufficientData:
        _abnormalSince = null;
        _leakSince = null;
        _normalSince = null;
      case MonitoringLevel.normal:
        _abnormalSince = null;
        _leakSince = null;
        _normalSince ??= at;
        if (!armed && at.difference(_normalSince!) >= rearmAfter) {
          armed = true;
          rearmed = true;
        }
      case MonitoringLevel.suspect:
        _normalSince = null;
        _abnormalSince ??= at;
        _leakSince = null;
      case MonitoringLevel.leakDetected:
        _normalSince = null;
        _abnormalSince ??= at;
        _leakSince ??= at;
    }

    final abnormalFor = _abnormalSince == null
        ? null
        : at.difference(_abnormalSince!);
    final leakFor = _leakSince == null ? null : at.difference(_leakSince!);
    final MonitoringLevel? established =
        leakFor != null && leakFor >= sustainedDuration
        ? MonitoringLevel.leakDetected
        : abnormalFor != null && abnormalFor >= sustainedDuration
        ? MonitoringLevel.suspect
        : null;
    final previous = _established;
    _established = established;

    return SustainedStep(
      sustainedLevel:
          established ??
          (level == MonitoringLevel.normal ? MonitoringLevel.normal : null),
      abnormalEdge: previous == null && established != null,
      leakEdge:
          previous != MonitoringLevel.leakDetected &&
          established == MonitoringLevel.leakDetected,
      rearmed: rearmed,
      continuityBroken: broken,
      abnormalFor: abnormalFor,
      leakFor: leakFor,
      normalFor: _normalSince == null ? null : at.difference(_normalSince!),
    );
  }

  /// Ends every streak (gap, reboot, pause, configuration change). The
  /// rearm state is kept: losing data never counts as recovery.
  void breakContinuity() {
    _abnormalSince = null;
    _leakSince = null;
    _normalSince = null;
    _lastObservedAt = null;
    _established = null;
  }
}
