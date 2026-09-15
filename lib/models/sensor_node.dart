/// A single physical sensor attached to an ESP32 node.
///
/// Unlike a bundled multi-sensor node, TuBerya models each sensor
/// (flow / pressure / vibration) as its own row, since a pipe segment
/// is monitored by one flow sensor, one pressure sensor, and two
/// vibration sensors (positions 'a' and 'b') used for TDOA.
class SensorNode {
  static const String typeFlow = 'flow';
  static const String typePressure = 'pressure';
  static const String typeVibration = 'vibration';

  final String id;
  final String householdId;
  final String? pipeSegmentId;
  final String type;
  final String? position; // 'a' or 'b', vibration sensors only
  final String label;
  final double lastValue;
  final String unit;
  final DateTime lastUpdated;
  final bool isOnline;

  /// True when [lastValue] comes from the in-app simulator, not real hardware.
  final bool isSimulated;

  const SensorNode({
    required this.id,
    required this.householdId,
    this.pipeSegmentId,
    required this.type,
    this.position,
    required this.label,
    required this.lastValue,
    required this.unit,
    required this.lastUpdated,
    this.isOnline = true,
    this.isSimulated = false,
  });

  SensorNode copyWith({
    String? id,
    String? householdId,
    String? pipeSegmentId,
    String? type,
    String? position,
    String? label,
    double? lastValue,
    String? unit,
    DateTime? lastUpdated,
    bool? isOnline,
    bool? isSimulated,
  }) {
    return SensorNode(
      id: id ?? this.id,
      householdId: householdId ?? this.householdId,
      pipeSegmentId: pipeSegmentId ?? this.pipeSegmentId,
      type: type ?? this.type,
      position: position ?? this.position,
      label: label ?? this.label,
      lastValue: lastValue ?? this.lastValue,
      unit: unit ?? this.unit,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      isOnline: isOnline ?? this.isOnline,
      isSimulated: isSimulated ?? this.isSimulated,
    );
  }
}
