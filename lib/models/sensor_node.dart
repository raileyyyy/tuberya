/// A single physical sensor attached to the ESP32 node, as presented in the
/// app.
///
/// The monitored segment has two flow sensors (positions [positionInlet]
/// before the segment and [positionOutlet] after it), one pressure
/// transmitter, and two vibration sensors (positions 'a' and 'b').
class SensorNode {
  static const String typeFlow = 'flow';
  static const String typePressure = 'pressure';
  static const String typeVibration = 'vibration';

  static const String positionInlet = 'inlet';
  static const String positionOutlet = 'outlet';

  final String id;
  final String householdId;
  final String? pipeSegmentId;
  final String type;

  /// 'inlet'/'outlet' for flow sensors, 'a'/'b' for vibration sensors.
  final String? position;
  final String label;

  /// The latest valid value, or null when the reading is missing or
  /// invalid. Never a substituted zero.
  final double? lastValue;
  final String unit;
  final DateTime lastUpdated;
  final bool isOnline;

  /// True when [lastValue] comes from the in-app simulator, not hardware.
  final bool isSimulated;

  /// How [lastValue] was obtained or why it is unavailable, e.g.
  /// "Average over 5.0 s from cumulative pulse totals".
  final String? detail;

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
    this.detail,
  });

  bool get hasValue => lastValue != null && lastValue!.isFinite;

  SensorNode copyWith({
    String? id,
    String? householdId,
    String? pipeSegmentId,
    String? type,
    String? position,
    String? label,
    double? lastValue,
    bool clearValue = false,
    String? unit,
    DateTime? lastUpdated,
    bool? isOnline,
    bool? isSimulated,
    String? detail,
  }) {
    return SensorNode(
      id: id ?? this.id,
      householdId: householdId ?? this.householdId,
      pipeSegmentId: pipeSegmentId ?? this.pipeSegmentId,
      type: type ?? this.type,
      position: position ?? this.position,
      label: label ?? this.label,
      lastValue: clearValue ? null : lastValue ?? this.lastValue,
      unit: unit ?? this.unit,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      isOnline: isOnline ?? this.isOnline,
      isSimulated: isSimulated ?? this.isSimulated,
      detail: detail ?? this.detail,
    );
  }
}
