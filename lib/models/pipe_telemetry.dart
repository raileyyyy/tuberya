import 'dart:math';

/// One telemetry frame published by the ESP32 to `/pipe_monitor/latest`.
class PipeTelemetry {
  static const Duration staleAfter = Duration(seconds: 30);

  final double flowLpm;
  final MpuReading mpu1;
  final MpuReading mpu2;
  final DateTime? recordedAt;

  const PipeTelemetry({
    required this.flowLpm,
    required this.mpu1,
    required this.mpu2,
    this.recordedAt,
  });

  static PipeTelemetry? fromSnapshotValue(Object? value) {
    if (value is! Map) return null;

    final timestampMs = _asInt(value['timestamp']);

    return PipeTelemetry(
      flowLpm: _asDouble(value['flow_lpm']),
      mpu1: MpuReading.fromMap(value['mpu1']),
      mpu2: MpuReading.fromMap(value['mpu2']),
      recordedAt: timestampMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(timestampMs),
    );
  }

  bool get isStale {
    final recordedAt = this.recordedAt;
    if (recordedAt == null) return true;
    return DateTime.now().difference(recordedAt) > staleAfter;
  }

  static double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static int? _asInt(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}

/// One MPU6050's latest sample, plus the derived scalar the UI charts.
class MpuReading {
  static const double _gravity = 9.80665;

  static const MpuReading disconnected = MpuReading(connected: false);

  final bool connected;
  final double accelX;
  final double accelY;
  final double accelZ;
  final double gyroX;
  final double gyroY;
  final double gyroZ;

  const MpuReading({
    required this.connected,
    this.accelX = 0.0,
    this.accelY = 0.0,
    this.accelZ = 0.0,
    this.gyroX = 0.0,
    this.gyroY = 0.0,
    this.gyroZ = 0.0,
  });

  factory MpuReading.fromMap(Object? value) {
    if (value is! Map) return disconnected;

    final acceleration = value['acceleration'];
    final gyroscope = value['gyroscope'];

    return MpuReading(
      connected: value['connected'] == true,
      accelX: _axis(acceleration, 'x'),
      accelY: _axis(acceleration, 'y'),
      accelZ: _axis(acceleration, 'z'),
      gyroX: _axis(gyroscope, 'x'),
      gyroY: _axis(gyroscope, 'y'),
      gyroZ: _axis(gyroscope, 'z'),
    );
  }

  double get accelMagnitude =>
      sqrt(accelX * accelX + accelY * accelY + accelZ * accelZ);

  /// Vibration intensity in m/s²: how far total acceleration sits from gravity.
  double get vibrationMagnitude => (accelMagnitude - _gravity).abs();

  static double _axis(Object? axes, String key) {
    if (axes is! Map) return 0.0;
    return PipeTelemetry._asDouble(axes[key]);
  }
}
