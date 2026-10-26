import 'dart:math';

/// One telemetry frame published by the ESP32 to `/water_monitoring/current`.
class PipeTelemetry {
  static const Duration staleAfter = Duration(seconds: 30);

  final double flowInLpm;
  final double flowOutLpm;

  /// Null when the board reports its pressure sensor as unavailable.
  final double? pressurePsi;

  final MpuReading vibrationA;
  final MpuReading vibrationB;

  /// Milliseconds since the board booted; changes on every write.
  final int? uptimeMs;

  final DateTime? recordedAt;

  const PipeTelemetry({
    required this.flowInLpm,
    required this.vibrationA,
    required this.vibrationB,
    this.flowOutLpm = 0.0,
    this.pressurePsi,
    this.uptimeMs,
    this.recordedAt,
  });

  /// Parses a `/water_monitoring/current` snapshot.
  ///
  /// The frame carries no wall-clock time, only the board's uptime, so the
  /// caller passes [receivedAt] once it knows the frame is a fresh write. A
  /// `timestamp` field, if the firmware ever adds one, takes precedence.
  static PipeTelemetry? fromSnapshotValue(
    Object? value, {
    DateTime? receivedAt,
  }) {
    if (value is! Map) return null;

    final timestampMs = _asInt(value['timestamp']);
    final pressure = value['pressure'];
    final pressureAvailable = pressure is Map && pressure['available'] == true;

    return PipeTelemetry(
      flowInLpm: _flowRate(value['flow_in']),
      flowOutLpm: _flowRate(value['flow_out']),
      pressurePsi:
          pressureAvailable ? _asDouble(pressure['pressure_psi']) : null,
      vibrationA: MpuReading.fromMap(value['vibration_a']),
      vibrationB: MpuReading.fromMap(value['vibration_b']),
      uptimeMs: uptimeOf(value),
      recordedAt: timestampMs == null
          ? receivedAt
          : DateTime.fromMillisecondsSinceEpoch(timestampMs),
    );
  }

  /// The board's `device/uptime_ms`, or null if the frame lacks one.
  static int? uptimeOf(Object? value) {
    if (value is! Map) return null;
    final device = value['device'];
    if (device is! Map) return null;
    return _asInt(device['uptime_ms']);
  }

  bool get isStale {
    final recordedAt = this.recordedAt;
    if (recordedAt == null) return true;
    return DateTime.now().difference(recordedAt) > staleAfter;
  }

  static double _flowRate(Object? flow) {
    if (flow is! Map) return 0.0;
    return _asDouble(flow['flow_rate_lpm']);
  }

  static double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  static double? _asNullableDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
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

  /// RMS of net acceleration above gravity over the board's upload window.
  final double? rms;
  final double? peak;

  const MpuReading({
    required this.connected,
    this.accelX = 0.0,
    this.accelY = 0.0,
    this.accelZ = 0.0,
    this.rms,
    this.peak,
  });

  factory MpuReading.fromMap(Object? value) {
    if (value is! Map) return disconnected;

    return MpuReading(
      connected: value['available'] == true,
      accelX: PipeTelemetry._asDouble(value['ax_m_s2']),
      accelY: PipeTelemetry._asDouble(value['ay_m_s2']),
      accelZ: PipeTelemetry._asDouble(value['az_m_s2']),
      rms: PipeTelemetry._asNullableDouble(value['rms_m_s2']),
      peak: PipeTelemetry._asNullableDouble(value['peak_m_s2']),
    );
  }

  double get accelMagnitude =>
      sqrt(accelX * accelX + accelY * accelY + accelZ * accelZ);

  /// Vibration intensity in m/s²: how far total acceleration sits from gravity.
  ///
  /// Prefers the board's windowed RMS, which smooths over the whole upload
  /// interval; falls back to the single latest sample.
  double get vibrationMagnitude => rms ?? (accelMagnitude - _gravity).abs();
}
