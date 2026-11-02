import '../detection/leak_classifier.dart';

/// The result of feeding one accepted classification to [SustainedTracker].
class SustainedStep {
  const SustainedStep({
    required this.sustainedLevel,
    required this.abnormalEdge,
    required this.leakEdge,
    required this.rearmed,
    required this.continuityBroken,
    this.leakRule = LeakRule.none,
    this.abnormalFor,
    this.leakFor,
    this.corroboratedFor,
    this.normalFor,
    this.advisoryFor,
  });

  /// The condition presented to users: suspect or leak once sustained, an
  /// advisory level once sustained, normal while readings are normal, null
  /// while a reading is still being confirmed or data are insufficient.
  final MonitoringLevel? sustainedLevel;

  /// This observation made an abnormal (incident) condition sustained.
  final bool abnormalEdge;

  /// This observation made a leak condition sustained.
  final bool leakEdge;

  /// The rule that established Leak Detected, when it is established.
  final LeakRule leakRule;

  /// Notifications became allowed again on this observation.
  final bool rearmed;

  /// A gap before this observation broke the previous streak.
  final bool continuityBroken;
  final Duration? abnormalFor;

  /// How long V + T + F has held without interruption.
  final Duration? leakFor;

  /// How long V + T + F + P has held without interruption.
  final Duration? corroboratedFor;
  final Duration? normalFor;
  final Duration? advisoryFor;

  bool get isEdge => abnormalEdge || leakEdge;
}

/// Turns instantaneous classifications into a sustained condition.
///
/// Time is measured between observation times, never by wall-clock timers,
/// so UI rebuilds and refresh timers cannot advance a streak. The engine
/// passes acquisition time (board uptime), so upload delays neither stretch
/// nor shrink a streak. A gap longer than the continuity gap, a reboot or
/// insufficient data ends the streak.
///
/// Leak Detected has two independent timers:
///
/// * V + T + F must hold for [leakDuration];
/// * V + T + F + P must hold for [corroboratedLeakDuration]. This timer
///   starts only when pressure support appears, so time that lacked it is
///   never reused.
///
/// Once established, Leak Detected stays established while V + T + F
/// continues, even if pressure support drops out.
///
/// Edges fire once when a condition becomes sustained. [armed] controls
/// whether an edge may notify: it is cleared after a notification and set
/// again only after [rearmAfter] of continuous normal readings.
class SustainedTracker {
  SustainedTracker({
    required this.sustainedDuration,
    required this.continuityGap,
    required this.rearmAfter,
    Duration? leakDuration,
    this.corroboratedLeakDuration,
    this.armed = true,
  }) : leakDuration = leakDuration ?? sustainedDuration;

  /// For Suspected Leak and advisory levels.
  Duration sustainedDuration;

  /// For V + T + F.
  Duration leakDuration;

  /// For V + T + F + P; null disables the shorter rule.
  Duration? corroboratedLeakDuration;
  Duration continuityGap;
  Duration rearmAfter;
  bool armed;

  DateTime? _abnormalSince;
  DateTime? _leakSince;
  DateTime? _corroboratedSince;
  DateTime? _normalSince;
  DateTime? _advisorySince;
  MonitoringLevel? _advisoryLevel;
  DateTime? _lastObservedAt;
  MonitoringLevel? _established;
  LeakRule _establishedRule = LeakRule.none;

  DateTime? get abnormalSince => _abnormalSince;
  DateTime? get lastObservedAt => _lastObservedAt;

  SustainedStep observe(
    MonitoringLevel level,
    DateTime at, {
    LeakRule leakRule = LeakRule.flowSupported,
  }) {
    var broken = false;
    final last = _lastObservedAt;
    if (last != null && at.difference(last) > continuityGap) {
      breakContinuity();
      broken = true;
    }
    _lastObservedAt = at;

    var rearmed = false;
    if (!level.isAdvisory) {
      _advisorySince = null;
      _advisoryLevel = null;
    }
    switch (level) {
      case MonitoringLevel.insufficientData:
        _abnormalSince = null;
        _leakSince = null;
        _corroboratedSince = null;
        _normalSince = null;
      case MonitoringLevel.normal:
        _abnormalSince = null;
        _leakSince = null;
        _corroboratedSince = null;
        _normalSince ??= at;
        if (!armed && at.difference(_normalSince!) >= rearmAfter) {
          armed = true;
          rearmed = true;
        }
      case MonitoringLevel.hydraulicWarning:
      case MonitoringLevel.vibrationAnomaly:
        _abnormalSince = null;
        _leakSince = null;
        _corroboratedSince = null;
        _normalSince = null;
        if (_advisoryLevel != level) {
          _advisoryLevel = level;
          _advisorySince = at;
        }
      case MonitoringLevel.suspect:
        _normalSince = null;
        _abnormalSince ??= at;
        _leakSince = null;
        _corroboratedSince = null;
      case MonitoringLevel.leakDetected:
        _normalSince = null;
        _abnormalSince ??= at;
        _leakSince ??= at;
        if (leakRule == LeakRule.hydraulicCorroborated) {
          _corroboratedSince ??= at;
        } else {
          _corroboratedSince = null;
        }
    }

    final abnormalFor = _abnormalSince == null
        ? null
        : at.difference(_abnormalSince!);
    final leakFor = _leakSince == null ? null : at.difference(_leakSince!);
    final corroboratedFor = _corroboratedSince == null
        ? null
        : at.difference(_corroboratedSince!);
    final advisoryFor = _advisorySince == null
        ? null
        : at.difference(_advisorySince!);

    final previous = _established;
    final corroboratedLimit = corroboratedLeakDuration;
    LeakRule rule = LeakRule.none;
    if (leakFor != null) {
      if (previous == MonitoringLevel.leakDetected) {
        rule = _establishedRule;
      } else if (corroboratedLimit != null &&
          corroboratedFor != null &&
          corroboratedFor >= corroboratedLimit) {
        rule = LeakRule.hydraulicCorroborated;
      } else if (leakFor >= leakDuration) {
        rule = LeakRule.flowSupported;
      }
    }
    final MonitoringLevel? established = rule != LeakRule.none
        ? MonitoringLevel.leakDetected
        : abnormalFor != null && abnormalFor >= sustainedDuration
        ? MonitoringLevel.suspect
        : advisoryFor != null && advisoryFor >= sustainedDuration
        ? _advisoryLevel
        : null;
    _established = established;
    _establishedRule = rule;

    final wasIncident = previous != null && previous.isAbnormal;
    final isIncident = established != null && established.isAbnormal;
    return SustainedStep(
      sustainedLevel:
          established ??
          (level == MonitoringLevel.normal ? MonitoringLevel.normal : null),
      abnormalEdge: !wasIncident && isIncident,
      leakEdge:
          previous != MonitoringLevel.leakDetected &&
          established == MonitoringLevel.leakDetected,
      leakRule: rule,
      rearmed: rearmed,
      continuityBroken: broken,
      abnormalFor: abnormalFor,
      leakFor: leakFor,
      corroboratedFor: corroboratedFor,
      normalFor: _normalSince == null ? null : at.difference(_normalSince!),
      advisoryFor: advisoryFor,
    );
  }

  /// Ends every streak (gap, reboot, pause, configuration or baseline
  /// change). The rearm state is kept: losing data never counts as recovery.
  void breakContinuity() {
    _abnormalSince = null;
    _leakSince = null;
    _corroboratedSince = null;
    _normalSince = null;
    _advisorySince = null;
    _advisoryLevel = null;
    _lastObservedAt = null;
    _established = null;
    _establishedRule = LeakRule.none;
  }
}
