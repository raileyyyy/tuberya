import '../core/constants/sensor_thresholds.dart';

/// A monitored section of pipe between two vibration sensors (A and B).
/// A leak is localized to "between Sensor A and Sensor B" for a segment,
/// never an exact coordinate — see TDOA delimitations.
class PipeSegment {
  final String id;
  final String householdId;
  final String flowSensorId;
  final String pressureSensorId;
  final String vibrationSensorAId;
  final String vibrationSensorBId;
  final String currentStatus;
  final DateTime updatedAt;

  const PipeSegment({
    required this.id,
    required this.householdId,
    required this.flowSensorId,
    required this.pressureSensorId,
    required this.vibrationSensorAId,
    required this.vibrationSensorBId,
    this.currentStatus = SensorThresholds.statusNormal,
    required this.updatedAt,
  });

  bool get isLeakDetected => currentStatus == SensorThresholds.statusLeakDetected;
  bool get isSuspect => currentStatus == SensorThresholds.statusSuspect;
  bool get isNormal => currentStatus == SensorThresholds.statusNormal;

  PipeSegment copyWith({
    String? id,
    String? householdId,
    String? flowSensorId,
    String? pressureSensorId,
    String? vibrationSensorAId,
    String? vibrationSensorBId,
    String? currentStatus,
    DateTime? updatedAt,
  }) {
    return PipeSegment(
      id: id ?? this.id,
      householdId: householdId ?? this.householdId,
      flowSensorId: flowSensorId ?? this.flowSensorId,
      pressureSensorId: pressureSensorId ?? this.pressureSensorId,
      vibrationSensorAId: vibrationSensorAId ?? this.vibrationSensorAId,
      vibrationSensorBId: vibrationSensorBId ?? this.vibrationSensorBId,
      currentStatus: currentStatus ?? this.currentStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
