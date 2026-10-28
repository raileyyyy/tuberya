import '../../models/pipe_segment.dart';

/// Identifiers of the single monitored segment and its sensors.
///
/// The firmware sends no device or household identifier, so the app maps
/// `/water_monitoring/current` to this one segment.
class MonitoringDefaults {
  MonitoringDefaults._();

  static const String segmentId = 'segment-1';
  static const String segmentLabel = 'Main Line (Sensor A - Sensor B)';

  static const String inletFlowSensorId = 'flow-in';
  static const String outletFlowSensorId = 'flow-out';
  static const String pressureSensorId = 'pressure-1';
  static const String vibrationSensorAId = 'vibration-a';
  static const String vibrationSensorBId = 'vibration-b';

  static const String suggestedActionLeak =
      'Inspect the monitored segment between Sensor A and Sensor B. Close the '
      'supply valve if water is visibly escaping. An administrator should '
      'confirm the condition before resolving this incident.';
  static const String suggestedActionSuspect =
      'Check the segment between Sensor A and Sensor B and recent water use. '
      'Watch whether the condition persists; inspect if it does.';

  static PipeSegment segment(String householdId, DateTime updatedAt) =>
      PipeSegment(
        id: segmentId,
        householdId: householdId,
        label: segmentLabel,
        inletFlowSensorId: inletFlowSensorId,
        outletFlowSensorId: outletFlowSensorId,
        pressureSensorId: pressureSensorId,
        vibrationSensorAId: vibrationSensorAId,
        vibrationSensorBId: vibrationSensorBId,
        updatedAt: updatedAt,
      );
}
