import '../core/constants/sensor_thresholds.dart';

/// The monitored section of exposed PVC pipe.
///
/// Flow is measured before ([inletFlowSensorId]) and after
/// ([outletFlowSensorId]) the segment. A leak is reported for the segment
/// between vibration Sensor A and Sensor B; a position along it needs a
/// compatible TDOA recording and is never implied by this identity.
class PipeSegment {
  final String id;
  final String householdId;
  final String label;
  final String inletFlowSensorId;
  final String outletFlowSensorId;
  final String pressureSensorId;
  final String vibrationSensorAId;
  final String vibrationSensorBId;
  final String currentStatus;
  final DateTime updatedAt;

  const PipeSegment({
    required this.id,
    required this.householdId,
    this.label = 'Main Line (Sensor A - Sensor B)',
    required this.inletFlowSensorId,
    required this.outletFlowSensorId,
    required this.pressureSensorId,
    required this.vibrationSensorAId,
    required this.vibrationSensorBId,
    this.currentStatus = SensorThresholds.statusNormal,
    required this.updatedAt,
  });

  List<String> get sensorIds => [
    inletFlowSensorId,
    outletFlowSensorId,
    pressureSensorId,
    vibrationSensorAId,
    vibrationSensorBId,
  ];

  bool get isLeakDetected =>
      currentStatus == SensorThresholds.statusLeakDetected;
  bool get isSuspect => currentStatus == SensorThresholds.statusSuspect;
  bool get isNormal => currentStatus == SensorThresholds.statusNormal;

  PipeSegment copyWith({
    String? id,
    String? householdId,
    String? label,
    String? inletFlowSensorId,
    String? outletFlowSensorId,
    String? pressureSensorId,
    String? vibrationSensorAId,
    String? vibrationSensorBId,
    String? currentStatus,
    DateTime? updatedAt,
  }) {
    return PipeSegment(
      id: id ?? this.id,
      householdId: householdId ?? this.householdId,
      label: label ?? this.label,
      inletFlowSensorId: inletFlowSensorId ?? this.inletFlowSensorId,
      outletFlowSensorId: outletFlowSensorId ?? this.outletFlowSensorId,
      pressureSensorId: pressureSensorId ?? this.pressureSensorId,
      vibrationSensorAId: vibrationSensorAId ?? this.vibrationSensorAId,
      vibrationSensorBId: vibrationSensorBId ?? this.vibrationSensorBId,
      currentStatus: currentStatus ?? this.currentStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
