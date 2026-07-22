/// Default thresholds and status levels for pipe segment condition evaluation.
///
/// These mirror the manuscript's three-tier status model: Normal (green),
/// Suspect (yellow), Leak Detected (red). Actual thresholds are configurable
/// per household via ThresholdConfig; these are only the fallback defaults.
class SensorThresholds {
  SensorThresholds._();

  // Water flow (L/min) — sustained flow during quiescent periods is suspect.
  static const double flowSuspect = 2.0;
  static const double flowLeak = 5.0;

  // Water pressure (PSI) — based on a 70 PSI baseline; drops indicate a leak.
  static const double pressureDropSuspect = 10.0;
  static const double pressureDropLeak = 25.0;

  // Vibration (Hz)
  static const double vibrationSuspect = 15.0;
  static const double vibrationLeak = 30.0;

  static const String statusNormal = 'normal';
  static const String statusSuspect = 'suspect';
  static const String statusLeakDetected = 'leak_detected';
}
