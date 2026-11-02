class SensorThresholds {
  SensorThresholds._();

  // Water flow (L/min) — sustained flow during quiescent periods is suspect.
  static const double flowSuspect = 2.0;
  static const double flowLeak = 5.0;

  // Water pressure (PSI) — based on a 70 PSI baseline; drops indicate a leak.
  static const double pressureDropSuspect = 10.0;
  static const double pressureDropLeak = 25.0;

  // Vibration (m/s²) — net acceleration above gravity. Placeholder values,
  // pending calibration against the rig.
  static const String vibrationUnit = 'm/s²';
  static const double vibrationSuspect = 0.8;
  static const double vibrationLeak = 2.0;

  static const String statusNormal = 'normal';
  static const String statusSuspect = 'suspect';
  static const String statusLeakDetected = 'leak_detected';

  /// An advisory condition (hydraulic warning, vibration anomaly): shown,
  /// but never an incident.
  static const String statusWarning = 'warning';
}
