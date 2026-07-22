import '../core/constants/sensor_thresholds.dart';

/// Admin-configurable warning/leak thresholds for a household's sensors.
class ThresholdConfig {
  final String householdId;
  final double flowSuspect;
  final double flowLeak;
  final double pressureDropSuspect;
  final double pressureDropLeak;
  final double vibrationSuspect;
  final double vibrationLeak;
  final DateTime? updatedAt;

  const ThresholdConfig({
    required this.householdId,
    required this.flowSuspect,
    required this.flowLeak,
    required this.pressureDropSuspect,
    required this.pressureDropLeak,
    required this.vibrationSuspect,
    required this.vibrationLeak,
    this.updatedAt,
  });

  factory ThresholdConfig.defaults(String householdId) {
    return ThresholdConfig(
      householdId: householdId,
      flowSuspect: SensorThresholds.flowSuspect,
      flowLeak: SensorThresholds.flowLeak,
      pressureDropSuspect: SensorThresholds.pressureDropSuspect,
      pressureDropLeak: SensorThresholds.pressureDropLeak,
      vibrationSuspect: SensorThresholds.vibrationSuspect,
      vibrationLeak: SensorThresholds.vibrationLeak,
    );
  }

  String? validate() {
    if (flowLeak <= flowSuspect) {
      return 'Flow leak threshold must be higher than suspect threshold.';
    }
    if (pressureDropLeak <= pressureDropSuspect) {
      return 'Pressure drop leak threshold must be higher than suspect threshold.';
    }
    if (vibrationLeak <= vibrationSuspect) {
      return 'Vibration leak threshold must be higher than suspect threshold.';
    }
    return null;
  }

  ThresholdConfig copyWith({
    String? householdId,
    double? flowSuspect,
    double? flowLeak,
    double? pressureDropSuspect,
    double? pressureDropLeak,
    double? vibrationSuspect,
    double? vibrationLeak,
    DateTime? updatedAt,
  }) {
    return ThresholdConfig(
      householdId: householdId ?? this.householdId,
      flowSuspect: flowSuspect ?? this.flowSuspect,
      flowLeak: flowLeak ?? this.flowLeak,
      pressureDropSuspect: pressureDropSuspect ?? this.pressureDropSuspect,
      pressureDropLeak: pressureDropLeak ?? this.pressureDropLeak,
      vibrationSuspect: vibrationSuspect ?? this.vibrationSuspect,
      vibrationLeak: vibrationLeak ?? this.vibrationLeak,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
