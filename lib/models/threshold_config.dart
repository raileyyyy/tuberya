import '../core/constants/sensor_thresholds.dart';

/// Admin-configurable warning/leak thresholds for a household's sensors.
class ThresholdConfig {
  final String householdId;
  final double flowSuspect;
  final double flowLeak;
  final double pressureDropSuspect;
  final double pressureDropLeak;
  final double pressureBaseline;
  final double vibrationSuspect;
  final double vibrationLeak;
  final DateTime? updatedAt;

  const ThresholdConfig({
    required this.householdId,
    required this.flowSuspect,
    required this.flowLeak,
    required this.pressureDropSuspect,
    required this.pressureDropLeak,
    this.pressureBaseline = 70.0,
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
    final values = [
      flowSuspect,
      flowLeak,
      pressureBaseline,
      pressureDropSuspect,
      pressureDropLeak,
      vibrationSuspect,
      vibrationLeak,
    ];
    if (values.any((value) => !value.isFinite || value <= 0)) {
      return 'All thresholds and the pressure baseline must be positive, finite numbers.';
    }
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

  factory ThresholdConfig.fromDocument(
    String householdId,
    Map<String, dynamic> row,
  ) {
    final defaults = ThresholdConfig.defaults(householdId);
    final raw = row['alert_thresholds'];
    if (raw is! Map) return defaults;
    double read(String key, double fallback) =>
        raw[key] is num ? (raw[key] as num).toDouble() : fallback;
    return defaults.copyWith(
      flowSuspect: read('flow_suspect_lpm', defaults.flowSuspect),
      flowLeak: read('flow_leak_lpm', defaults.flowLeak),
      pressureBaseline: read(
        'pressure_baseline_psi',
        defaults.pressureBaseline,
      ),
      pressureDropSuspect: read(
        'pressure_drop_suspect_psi',
        defaults.pressureDropSuspect,
      ),
      pressureDropLeak: read(
        'pressure_drop_leak_psi',
        defaults.pressureDropLeak,
      ),
      vibrationSuspect: read(
        'vibration_suspect_m_s2',
        defaults.vibrationSuspect,
      ),
      vibrationLeak: read('vibration_leak_m_s2', defaults.vibrationLeak),
    );
  }

  Map<String, double> toDocument() => {
    'flow_suspect_lpm': flowSuspect,
    'flow_leak_lpm': flowLeak,
    'pressure_baseline_psi': pressureBaseline,
    'pressure_drop_suspect_psi': pressureDropSuspect,
    'pressure_drop_leak_psi': pressureDropLeak,
    'vibration_suspect_m_s2': vibrationSuspect,
    'vibration_leak_m_s2': vibrationLeak,
  };

  ThresholdConfig copyWith({
    String? householdId,
    double? flowSuspect,
    double? flowLeak,
    double? pressureDropSuspect,
    double? pressureDropLeak,
    double? pressureBaseline,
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
      pressureBaseline: pressureBaseline ?? this.pressureBaseline,
      vibrationSuspect: vibrationSuspect ?? this.vibrationSuspect,
      vibrationLeak: vibrationLeak ?? this.vibrationLeak,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
