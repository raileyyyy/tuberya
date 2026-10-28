import '../core/detection/household_time.dart';

/// The app classifier's differential-flow and timing settings, saved in
/// `configs/{householdId}.detection`.
///
/// These are separate from the legacy `alert_thresholds` flow values, which
/// are absolute inlet-flow thresholds for the undeployed server function.
/// Those are never reinterpreted as differential tolerances: when no
/// `detection` map is saved, the defaults below apply.
///
/// All values are provisional until controlled experiments on the rig. They
/// change how the app evaluates readings, not how often the ESP32 samples
/// (about every 20 ms) or uploads (about every 5 s).
class DetectionSettings {
  static const int schemaVersion = 1;
  static const String documentKey = 'detection';

  const DetectionSettings({
    this.flowAbsoluteToleranceLpm = 0.5,
    this.flowRelativeTolerance = 0.10,
    this.sustainedDuration = const Duration(seconds: 30),
    this.continuityGap = const Duration(seconds: 15),
    this.staleAfter = const Duration(seconds: 30),
    this.rearmAfter = const Duration(seconds: 60),
    this.settlingWindow = Duration.zero,
    this.timeZone = HouseholdTimeZone.manila,
  });

  static const DetectionSettings defaults = DetectionSettings();

  /// Absolute imbalance tolerance in L/min. It is the low-flow guard: as
  /// flow approaches zero the relative term vanishes and this floor remains.
  final double flowAbsoluteToleranceLpm;

  /// Relative imbalance tolerance as a fraction of the larger of the two
  /// interval-average flows (0.10 = 10 %).
  final double flowRelativeTolerance;

  /// How long an abnormal reading must persist, with no observation gap,
  /// before the condition is presented as sustained and an incident opens.
  final Duration sustainedDuration;

  /// The longest accepted spacing between consecutive frames. A longer gap
  /// breaks a sustained streak and is never averaged across.
  final Duration continuityGap;

  /// A frame older than this is stale and produces no new evidence.
  final Duration staleAfter;

  /// Continuous normal readings required before a cleared condition may
  /// raise a new notification or incident (recovery/rearm).
  final Duration rearmAfter;

  /// Readings in this window after monitoring starts, resumes or the
  /// configuration changes are shown but do not start a sustained streak.
  final Duration settlingWindow;

  final HouseholdTimeZone timeZone;

  static const _keys = [
    'schema_version',
    'flow_absolute_tolerance_lpm',
    'flow_relative_tolerance',
    'sustained_seconds',
    'continuity_gap_seconds',
    'stale_after_seconds',
    'rearm_seconds',
    'settling_seconds',
    'timezone',
    'utc_offset_minutes',
  ];

  static List<String> get documentFields => List.unmodifiable(_keys);

  String? validate() {
    if (!flowAbsoluteToleranceLpm.isFinite ||
        flowAbsoluteToleranceLpm <= 0 ||
        flowAbsoluteToleranceLpm > 100) {
      return 'Absolute flow tolerance must be greater than 0 and at most 100 L/min.';
    }
    if (!flowRelativeTolerance.isFinite ||
        flowRelativeTolerance < 0 ||
        flowRelativeTolerance > 1) {
      return 'Relative flow tolerance must be between 0 % and 100 %.';
    }
    if (sustainedDuration < const Duration(seconds: 5) ||
        sustainedDuration > const Duration(hours: 1)) {
      return 'Sustained duration must be between 5 s and 3600 s.';
    }
    if (continuityGap < const Duration(seconds: 6) ||
        continuityGap > const Duration(minutes: 10)) {
      return 'Continuity gap must be between 6 s and 600 s (the board uploads about every 5 s).';
    }
    if (staleAfter < const Duration(seconds: 6) ||
        staleAfter > const Duration(hours: 1)) {
      return 'Stale-after must be between 6 s and 3600 s.';
    }
    if (rearmAfter.isNegative || rearmAfter > const Duration(days: 1)) {
      return 'Rearm time must be between 0 s and 86400 s.';
    }
    if (settlingWindow.isNegative ||
        settlingWindow > const Duration(minutes: 10)) {
      return 'Settling window must be between 0 s and 600 s.';
    }
    if (timeZone.name.trim().isEmpty ||
        timeZone.name.length > 64 ||
        timeZone.utcOffset.inMinutes < -720 ||
        timeZone.utcOffset.inMinutes > 840) {
      return 'Choose a valid household time zone.';
    }
    return null;
  }

  Map<String, Object> toDocument() => {
    'schema_version': schemaVersion,
    'flow_absolute_tolerance_lpm': flowAbsoluteToleranceLpm,
    'flow_relative_tolerance': flowRelativeTolerance,
    'sustained_seconds': sustainedDuration.inSeconds,
    'continuity_gap_seconds': continuityGap.inSeconds,
    'stale_after_seconds': staleAfter.inSeconds,
    'rearm_seconds': rearmAfter.inSeconds,
    'settling_seconds': settlingWindow.inSeconds,
    'timezone': timeZone.name,
    'utc_offset_minutes': timeZone.utcOffset.inMinutes,
  };

  /// Reads `row['detection']`. A missing map gives the defaults; an invalid
  /// one gives the defaults plus a warning, so a bad document never
  /// silently loosens detection.
  static ({DetectionSettings settings, String? warning}) fromDocument(
    Map<String, dynamic> row,
  ) {
    final raw = row[documentKey];
    if (raw == null) return (settings: defaults, warning: null);
    if (raw is! Map) {
      return (
        settings: defaults,
        warning: 'Saved detection settings are malformed; defaults are used.',
      );
    }
    if (raw['schema_version'] != schemaVersion) {
      return (
        settings: defaults,
        warning:
            'Saved detection settings use an unsupported schema; defaults are used.',
      );
    }
    double? number(String key) {
      final value = raw[key];
      return value is num && value.isFinite ? value.toDouble() : null;
    }

    int? whole(String key) {
      final value = raw[key];
      if (value is int) return value;
      if (value is double && value.isFinite && value == value.roundToDouble()) {
        return value.toInt();
      }
      return null;
    }

    final abs = number('flow_absolute_tolerance_lpm');
    final rel = number('flow_relative_tolerance');
    final sustained = whole('sustained_seconds');
    final gap = whole('continuity_gap_seconds');
    final stale = whole('stale_after_seconds');
    final rearm = whole('rearm_seconds');
    final settling = whole('settling_seconds');
    final zone = raw['timezone'];
    final offset = whole('utc_offset_minutes');
    if (abs == null ||
        rel == null ||
        sustained == null ||
        gap == null ||
        stale == null ||
        rearm == null ||
        settling == null ||
        zone is! String ||
        offset == null) {
      return (
        settings: defaults,
        warning: 'Saved detection settings are incomplete; defaults are used.',
      );
    }
    final settings = DetectionSettings(
      flowAbsoluteToleranceLpm: abs,
      flowRelativeTolerance: rel,
      sustainedDuration: Duration(seconds: sustained),
      continuityGap: Duration(seconds: gap),
      staleAfter: Duration(seconds: stale),
      rearmAfter: Duration(seconds: rearm),
      settlingWindow: Duration(seconds: settling),
      timeZone: HouseholdTimeZone(zone, Duration(minutes: offset)),
    );
    final problem = settings.validate();
    if (problem != null) {
      return (
        settings: defaults,
        warning:
            'Saved detection settings are invalid ($problem) Defaults are used.',
      );
    }
    return (settings: settings, warning: null);
  }

  DetectionSettings copyWith({
    double? flowAbsoluteToleranceLpm,
    double? flowRelativeTolerance,
    Duration? sustainedDuration,
    Duration? continuityGap,
    Duration? staleAfter,
    Duration? rearmAfter,
    Duration? settlingWindow,
    HouseholdTimeZone? timeZone,
  }) {
    return DetectionSettings(
      flowAbsoluteToleranceLpm:
          flowAbsoluteToleranceLpm ?? this.flowAbsoluteToleranceLpm,
      flowRelativeTolerance:
          flowRelativeTolerance ?? this.flowRelativeTolerance,
      sustainedDuration: sustainedDuration ?? this.sustainedDuration,
      continuityGap: continuityGap ?? this.continuityGap,
      staleAfter: staleAfter ?? this.staleAfter,
      rearmAfter: rearmAfter ?? this.rearmAfter,
      settlingWindow: settlingWindow ?? this.settlingWindow,
      timeZone: timeZone ?? this.timeZone,
    );
  }
}
