import '../../models/detection_settings.dart';
import '../../models/threshold_config.dart';
import 'household_time.dart';

/// Thresholds in force for one reading, after any inactive-hours boost.
class EffectiveThresholds {
  const EffectiveThresholds({
    required this.flowAbsoluteToleranceLpm,
    required this.flowRelativeTolerance,
    required this.pressureBaselinePsi,
    required this.pressureDropEvidencePsi,
    required this.pressureDropStrongPsi,
    required this.vibrationEvidenceMs2,
    required this.vibrationStrongMs2,
    required this.inactiveHours,
    required this.sensitivity,
  });

  final double flowAbsoluteToleranceLpm;
  final double flowRelativeTolerance;
  final double pressureBaselinePsi;
  final double pressureDropEvidencePsi;
  final double pressureDropStrongPsi;
  final double vibrationEvidenceMs2;
  final double vibrationStrongMs2;

  /// Whether the reading fell inside the household's inactive window.
  final bool inactiveHours;

  /// The divisor applied to the base thresholds (1 outside inactive hours).
  final double sensitivity;

  /// The imbalance tolerance for the given interval-average flows:
  /// `max(absolute, relative × max(Qin, Qout))`.
  double flowToleranceFor(double inletLpm, double outletLpm) {
    final reference = inletLpm > outletLpm ? inletLpm : outletLpm;
    final relative = flowRelativeTolerance * reference;
    return relative > flowAbsoluteToleranceLpm
        ? relative
        : flowAbsoluteToleranceLpm;
  }
}

/// Everything the classifier and the sustained tracker need, independent of
/// Firebase and widgets.
class DetectionConfig {
  const DetectionConfig({
    required this.thresholds,
    required this.settings,
    required this.inactiveHoursEnabled,
    required this.inactiveStartMinute,
    required this.inactiveEndMinute,
    required this.inactiveSensitivity,
    this.warnings = const [],
  });

  /// Defaults for [householdId]: the app's provisional thresholds, the
  /// 22:00–06:00 inactive window and the default differential settings.
  factory DetectionConfig.defaults(String householdId) => DetectionConfig(
    thresholds: ThresholdConfig.defaults(householdId),
    settings: DetectionSettings.defaults,
    inactiveHoursEnabled: true,
    inactiveStartMinute: 22 * 60,
    inactiveEndMinute: 6 * 60,
    inactiveSensitivity: 2.0,
  );

  /// Pressure baseline and the pressure/vibration evidence thresholds. The
  /// legacy absolute-flow thresholds in it are not used by the classifier.
  final ThresholdConfig thresholds;
  final DetectionSettings settings;
  final bool inactiveHoursEnabled;
  final int inactiveStartMinute;
  final int inactiveEndMinute;

  /// Thresholds and tolerances are divided by this during inactive hours.
  final double inactiveSensitivity;

  /// Problems found while loading the saved configuration.
  final List<String> warnings;

  HouseholdTimeZone get timeZone => settings.timeZone;
  Duration get sustainedDuration => settings.sustainedDuration;
  Duration get continuityGap => settings.continuityGap;
  Duration get staleAfter => settings.staleAfter;
  Duration get rearmAfter => settings.rearmAfter;
  Duration get settlingWindow => settings.settlingWindow;

  bool isInactiveAt(DateTime instant) =>
      inactiveHoursEnabled &&
      timeZone.isWithin(instant, inactiveStartMinute, inactiveEndMinute);

  EffectiveThresholds thresholdsAt(DateTime instant) {
    final inactive = isInactiveAt(instant);
    final divisor = inactive && inactiveSensitivity >= 1
        ? inactiveSensitivity
        : 1.0;
    return EffectiveThresholds(
      flowAbsoluteToleranceLpm: settings.flowAbsoluteToleranceLpm / divisor,
      flowRelativeTolerance: settings.flowRelativeTolerance / divisor,
      pressureBaselinePsi: thresholds.pressureBaseline,
      pressureDropEvidencePsi: thresholds.pressureDropSuspect / divisor,
      pressureDropStrongPsi: thresholds.pressureDropLeak / divisor,
      vibrationEvidenceMs2: thresholds.vibrationSuspect / divisor,
      vibrationStrongMs2: thresholds.vibrationLeak / divisor,
      inactiveHours: inactive,
      sensitivity: divisor,
    );
  }

  /// A short, stable identifier of every value that affects classification,
  /// recorded with each incident so evidence can be traced to its settings.
  String get version {
    final canonical = [
      settings.flowAbsoluteToleranceLpm,
      settings.flowRelativeTolerance,
      thresholds.pressureBaseline,
      thresholds.pressureDropSuspect,
      thresholds.pressureDropLeak,
      thresholds.vibrationSuspect,
      thresholds.vibrationLeak,
      inactiveHoursEnabled,
      inactiveStartMinute,
      inactiveEndMinute,
      inactiveSensitivity,
      settings.sustainedDuration.inSeconds,
      settings.continuityGap.inSeconds,
      settings.staleAfter.inSeconds,
      settings.rearmAfter.inSeconds,
      settings.settlingWindow.inSeconds,
      settings.timeZone.name,
      settings.timeZone.utcOffset.inMinutes,
    ].join('|');
    var hash = 0x811c9dc5;
    for (final unit in canonical.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'cfg-${hash.toRadixString(16).padLeft(8, '0')}';
  }

  DetectionConfig copyWith({
    ThresholdConfig? thresholds,
    DetectionSettings? settings,
    bool? inactiveHoursEnabled,
    int? inactiveStartMinute,
    int? inactiveEndMinute,
    double? inactiveSensitivity,
    List<String>? warnings,
  }) {
    return DetectionConfig(
      thresholds: thresholds ?? this.thresholds,
      settings: settings ?? this.settings,
      inactiveHoursEnabled: inactiveHoursEnabled ?? this.inactiveHoursEnabled,
      inactiveStartMinute: inactiveStartMinute ?? this.inactiveStartMinute,
      inactiveEndMinute: inactiveEndMinute ?? this.inactiveEndMinute,
      inactiveSensitivity: inactiveSensitivity ?? this.inactiveSensitivity,
      warnings: warnings ?? this.warnings,
    );
  }
}
