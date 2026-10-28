/// Retired. Production screens use `MonitoringService`; the seeded alert,
/// the in-memory thresholds and analytics, and the timer that re-recorded
/// stale readings were removed.
///
/// These identifiers stay at this path only because the undeployed
/// backend's `functions/test/unit/parity.test.ts` reads them from this
/// file. `test/detection/detection_settings_test.dart` keeps them equal to
/// `MonitoringDefaults`, which app code uses. Delete this file when the
/// parity test is pointed at `lib/core/constants/monitoring_defaults.dart`.
abstract final class MockDataService {
  static const String defaultSegmentId = 'segment-1';
  static const String defaultSegmentLabel = 'Main Line (Sensor A - Sensor B)';
}
