import 'dart:math';

import '../core/detection/measurement.dart';

/// Which side of the monitored leak segment a flow sensor sits on.
enum FlowPosition {
  /// G1 flow sensor before the monitored segment (firmware `flow_in`, GPIO 27).
  inlet,

  /// G1 flow sensor after the monitored segment (firmware `flow_out`, GPIO 26).
  outlet,
}

extension FlowPositionLabel on FlowPosition {
  String get label => this == FlowPosition.inlet ? 'Inlet' : 'Outlet';
  String get payloadKey => this == FlowPosition.inlet ? 'flow_in' : 'flow_out';
  String get description => this == FlowPosition.inlet
      ? 'before the monitored segment'
      : 'after the monitored segment';
}

/// Where a frame's time came from.
enum TimestampSource {
  /// Firebase server time written with the frame (`timestamp`).
  server,

  /// The time this app received a write it knows is new. Used only when the
  /// frame carries no server time; it is not the acquisition time.
  appReceipt,

  /// No usable time.
  none,
}

/// One flow channel from a frame.
class FlowChannelReading {
  const FlowChannelReading({
    required this.position,
    this.rateLpm = Measurement.missing,
    this.totalLiters = Measurement.missing,
    this.reportedHealthy,
  });

  const FlowChannelReading.missing(this.position)
    : rateLpm = Measurement.missing,
      totalLiters = Measurement.missing,
      reportedHealthy = null;

  final FlowPosition position;

  /// The firmware's `flow_rate_lpm`. It is computed over the ~20 ms sensor
  /// sampling interval, so one pulse is about 6.7 L/min: a short-window
  /// snapshot, not an average over the 5 s upload interval.
  final Measurement rateLpm;

  /// The firmware's `total_liters`: pulses since the board booted divided by
  /// the calibration constant. Resets to zero on reboot.
  final Measurement totalLiters;

  /// `sensor_health.flow_in` / `flow_out`. The current firmware hard-codes
  /// these to true, so they do not prove the sensor is connected.
  final bool? reportedHealthy;

  static FlowChannelReading parse(
    FlowPosition position,
    Object? block,
    Object? health,
  ) {
    if (block is! Map) {
      return FlowChannelReading(
        position: position,
        rateLpm: block == null
            ? Measurement.missing
            : Measurement.invalid(ReadingQuality.malformed, raw: block),
        totalLiters: block == null
            ? Measurement.missing
            : Measurement.invalid(ReadingQuality.malformed, raw: block),
        reportedHealthy: health is bool ? health : null,
      );
    }
    return FlowChannelReading(
      position: position,
      rateLpm: Measurement.field(block, 'flow_rate_lpm'),
      totalLiters: Measurement.field(block, 'total_liters'),
      reportedHealthy: health is bool ? health : null,
    );
  }
}

/// The 0–5 V pressure transmitter's reading.
class PressureReading {
  const PressureReading({
    required this.reportedAvailable,
    this.psi = Measurement.missing,
    this.kpa = Measurement.missing,
  });

  static const PressureReading missing = PressureReading(
    reportedAvailable: false,
  );

  /// `pressure.available`. The current firmware always sends true.
  final bool reportedAvailable;
  final Measurement psi;
  final Measurement kpa;

  /// The value to evaluate: valid PSI only when the board reports the sensor
  /// available.
  Measurement get evaluated => reportedAvailable
      ? psi
      : const Measurement.invalid(ReadingQuality.unavailable);

  /// The firmware clamps negative pressure to exactly 0 kPa, so 0 PSI cannot
  /// distinguish "no line pressure" from a disconnected transmitter.
  bool get atTransmitterFloor => evaluated.isValid && evaluated.value == 0;

  static PressureReading parse(Object? block) {
    if (block is! Map) return PressureReading.missing;
    return PressureReading(
      reportedAvailable: block['available'] == true,
      psi: Measurement.field(block, 'pressure_psi'),
      kpa: Measurement.field(block, 'pressure_kpa'),
    );
  }
}

/// One telemetry frame published by the ESP32 to `/water_monitoring/current`.
///
/// Every reading keeps its quality: missing or malformed values are never
/// replaced by zero. [raw] keeps the original payload for traceability.
class PipeTelemetry {
  static const Duration staleAfter = Duration(seconds: 30);

  const PipeTelemetry({
    this.inlet = const FlowChannelReading.missing(FlowPosition.inlet),
    this.outlet = const FlowChannelReading.missing(FlowPosition.outlet),
    this.pressure = PressureReading.missing,
    this.vibrationA = MpuReading.disconnected,
    this.vibrationB = MpuReading.disconnected,
    this.uptimeMs,
    this.serverTimestamp,
    this.receivedAt,
    this.deviceOnline,
    this.wifiConnected,
    this.sensorHealth = const {},
    this.raw = const {},
  });

  final FlowChannelReading inlet;
  final FlowChannelReading outlet;
  final PressureReading pressure;
  final MpuReading vibrationA;
  final MpuReading vibrationB;

  /// Milliseconds since the board booted (`device/uptime_ms`).
  final int? uptimeMs;

  /// Firebase server time the write landed (`timestamp`).
  final DateTime? serverTimestamp;

  /// When this app received the frame, set only for a write known to be new.
  final DateTime? receivedAt;

  final bool? deviceOnline;
  final bool? wifiConnected;

  /// `sensor_health` flags as reported. The firmware hard-codes the flow and
  /// pressure flags to true.
  final Map<String, bool> sensorHealth;

  /// The payload as received.
  final Map<String, Object?> raw;

  /// The board's `device/device_id`, e.g. `tuberya-esp32-0a1b2c3d4e5f`.
  String? get deviceId => _deviceText('device_id');

  /// The Wi-Fi network the board was on when it sent this frame.
  String? get wifiSsid => _deviceText('wifi_ssid');

  /// Wi-Fi signal strength in dBm, when reported.
  int? get wifiRssi {
    final device = raw['device'];
    final value = device is Map ? device['wifi_rssi'] : null;
    // 0 means the board was not connected when it read the signal.
    return value is num && value.isFinite && value < 0 ? value.round() : null;
  }

  String? _deviceText(String key) {
    final device = raw['device'];
    final value = device is Map ? device[key] : null;
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  /// The best available observation time.
  DateTime? get recordedAt => serverTimestamp ?? receivedAt;

  TimestampSource get timestampSource => serverTimestamp != null
      ? TimestampSource.server
      : receivedAt != null
      ? TimestampSource.appReceipt
      : TimestampSource.none;

  FlowChannelReading flow(FlowPosition position) =>
      position == FlowPosition.inlet ? inlet : outlet;

  /// The firmware's short-window inlet rate, or null when invalid.
  double? get flowInLpm => inlet.rateLpm.value;

  /// The firmware's short-window outlet rate, or null when invalid.
  double? get flowOutLpm => outlet.rateLpm.value;

  /// Pressure in PSI, or null when unavailable or invalid.
  double? get pressurePsi => pressure.evaluated.value;

  /// True when the frame carries no usable reading at all.
  bool get isEmpty =>
      !inlet.rateLpm.isValid &&
      !inlet.totalLiters.isValid &&
      !outlet.rateLpm.isValid &&
      !outlet.totalLiters.isValid &&
      !pressure.evaluated.isValid &&
      !vibrationA.rmsMeasurement.isValid &&
      !vibrationB.rmsMeasurement.isValid;

  /// Parses a `/water_monitoring/current` snapshot.
  ///
  /// The firmware writes Firebase server time as `timestamp`. When a frame
  /// lacks it, the caller may pass [receivedAt] once it knows the frame is a
  /// fresh write; that time is labelled as app receipt, not acquisition.
  static PipeTelemetry? fromSnapshotValue(
    Object? value, {
    DateTime? receivedAt,
  }) {
    if (value is! Map) return null;
    final health = value['sensor_health'];
    final healthFlags = <String, bool>{
      if (health is Map)
        for (final entry in health.entries)
          if (entry.key is String && entry.value is bool)
            entry.key as String: entry.value as bool,
    };
    final device = value['device'];
    final timestampMs = parseNonNegativeInt(value['timestamp']);
    return PipeTelemetry(
      inlet: FlowChannelReading.parse(
        FlowPosition.inlet,
        value['flow_in'],
        healthFlags['flow_in'],
      ),
      outlet: FlowChannelReading.parse(
        FlowPosition.outlet,
        value['flow_out'],
        healthFlags['flow_out'],
      ),
      pressure: PressureReading.parse(value['pressure']),
      vibrationA: MpuReading.fromMap(value['vibration_a']),
      vibrationB: MpuReading.fromMap(value['vibration_b']),
      uptimeMs: uptimeOf(value),
      serverTimestamp: timestampMs == null || timestampMs == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(timestampMs),
      receivedAt: receivedAt,
      deviceOnline: device is Map && device['online'] is bool
          ? device['online'] as bool
          : null,
      wifiConnected: device is Map && device['wifi_connected'] is bool
          ? device['wifi_connected'] as bool
          : null,
      sensorHealth: Map.unmodifiable(healthFlags),
      raw: Map.unmodifiable(_copy(value) as Map<String, Object?>),
    );
  }

  /// The board's `device/uptime_ms`, or null if the frame lacks a valid one.
  static int? uptimeOf(Object? value) {
    if (value is! Map) return null;
    final device = value['device'];
    if (device is! Map) return null;
    return parseNonNegativeInt(device['uptime_ms']);
  }

  /// Whether the frame is older than [staleAfter] at [now]. An undated frame
  /// is always stale.
  bool isStaleAt(
    DateTime now, {
    Duration staleAfter = PipeTelemetry.staleAfter,
  }) {
    final recordedAt = this.recordedAt;
    if (recordedAt == null) return true;
    return now.difference(recordedAt) > staleAfter;
  }

  bool get isStale => isStaleAt(DateTime.now());

  static Object? _copy(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries) '${entry.key}': _copy(entry.value),
      };
    }
    if (value is List) return [for (final item in value) _copy(item)];
    return value;
  }
}

/// One MPU6050's latest sample, plus the windowed RMS the classifier uses.
class MpuReading {
  static const double _gravity = 9.80665;

  static const MpuReading disconnected = MpuReading(connected: false);

  final bool connected;
  final double accelX;
  final double accelY;
  final double accelZ;

  /// RMS of |‖a‖ − g| over the board's upload window, m/s².
  final double? rms;
  final double? peak;
  final int? sampleCount;

  /// [rms] with its quality, as evaluated by the classifier.
  final Measurement rmsMeasurement;

  const MpuReading({
    required this.connected,
    this.accelX = 0.0,
    this.accelY = 0.0,
    this.accelZ = 0.0,
    this.rms,
    this.peak,
    this.sampleCount,
    this.rmsMeasurement = Measurement.unavailable,
  });

  factory MpuReading.fromMap(Object? value) {
    if (value is! Map) return disconnected;
    final connected = value['available'] == true;
    final rms = Measurement.field(value, 'rms_m_s2');
    final peak = Measurement.field(value, 'peak_m_s2');
    double axis(String key) =>
        Measurement.field(value, key, allowNegative: true).value ?? 0.0;
    return MpuReading(
      connected: connected,
      accelX: axis('ax_m_s2'),
      accelY: axis('ay_m_s2'),
      accelZ: axis('az_m_s2'),
      rms: rms.value,
      peak: peak.value,
      sampleCount: parseNonNegativeInt(value['sample_count']),
      rmsMeasurement: connected ? rms : Measurement.unavailable,
    );
  }

  double get accelMagnitude =>
      sqrt(accelX * accelX + accelY * accelY + accelZ * accelZ);

  /// Vibration intensity in m/s² for display: the windowed RMS when the
  /// board sent one, otherwise the single latest sample's deviation from g.
  /// The classifier uses only [rmsMeasurement].
  double get vibrationMagnitude => rms ?? (accelMagnitude - _gravity).abs();
}
