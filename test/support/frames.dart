import 'package:tuberya/models/pipe_telemetry.dart';

/// 10:00 Asia/Manila (UTC+8), outside the default 22:00–06:00 window.
final daytime = DateTime.utc(2026, 10, 29, 2);

/// 23:00 Asia/Manila, inside the default inactive window.
final nighttime = DateTime.utc(2026, 10, 29, 15);

/// A frame in the exact shape `tuberya_final.ino`'s `buildPayload` writes.
Map<String, Object?> firmwareFrame({
  required DateTime at,
  required int uptimeMs,
  double? inletTotal,
  double? outletTotal,
  double? inletRate,
  double? outletRate,
  double? pressurePsi = 68.0,
  bool pressureAvailable = true,
  double? vibrationA = 0.2,
  double? vibrationB = 0.2,
  bool includeOutlet = true,
  bool includeTimestamp = true,
}) => {
  'device': {'online': true, 'uptime_ms': uptimeMs, 'wifi_connected': true},
  'flow_in': {'flow_rate_lpm': ?inletRate, 'total_liters': ?inletTotal},
  if (includeOutlet)
    'flow_out': {'flow_rate_lpm': ?outletRate, 'total_liters': ?outletTotal},
  'pressure': {'available': pressureAvailable, 'pressure_psi': ?pressurePsi},
  'vibration_a': vibrationA == null
      ? {'available': false}
      : {'available': true, 'rms_m_s2': vibrationA, 'sample_count': 250},
  'vibration_b': vibrationB == null
      ? {'available': false}
      : {'available': true, 'rms_m_s2': vibrationB, 'sample_count': 250},
  'sensor_health': {'flow_in': true, 'flow_out': true, 'pressure': true},
  if (includeTimestamp) 'timestamp': at.millisecondsSinceEpoch,
};

/// Consecutive firmware frames with monotonic cumulative totals, as the
/// board produces them every [step].
class FrameSequence {
  FrameSequence({DateTime? start, this.uptimeMs = 60000})
    : at = start ?? daytime;

  DateTime at;
  int uptimeMs;
  double inletTotal = 100.0;
  double outletTotal = 100.0;

  /// Advances by [step] with the given interval-average flows and returns
  /// the frame at the end of the interval.
  PipeTelemetry next({
    double inlet = 0,
    double outlet = 0,
    double? pressurePsi = 68.0,
    double? vibrationA = 0.2,
    double? vibrationB = 0.2,
    Duration step = const Duration(seconds: 5),
    bool includeOutlet = true,
  }) => PipeTelemetry.fromSnapshotValue(
    nextMap(
      inlet: inlet,
      outlet: outlet,
      pressurePsi: pressurePsi,
      vibrationA: vibrationA,
      vibrationB: vibrationB,
      step: step,
      includeOutlet: includeOutlet,
    ),
  )!;

  Map<String, Object?> nextMap({
    double inlet = 0,
    double outlet = 0,
    double? pressurePsi = 68.0,
    double? vibrationA = 0.2,
    double? vibrationB = 0.2,
    Duration step = const Duration(seconds: 5),
    bool includeOutlet = true,
  }) {
    at = at.add(step);
    uptimeMs += step.inMilliseconds;
    final minutes = step.inMilliseconds / 60000;
    inletTotal += inlet * minutes;
    outletTotal += outlet * minutes;
    return firmwareFrame(
      at: at,
      uptimeMs: uptimeMs,
      inletTotal: inletTotal,
      outletTotal: outletTotal,
      inletRate: inlet,
      outletRate: outlet,
      pressurePsi: pressurePsi,
      vibrationA: vibrationA,
      vibrationB: vibrationB,
      includeOutlet: includeOutlet,
    );
  }

  /// Simulates a board restart: uptime and counters reset.
  void reboot() {
    uptimeMs = 3000;
    inletTotal = 0;
    outletTotal = 0;
  }
}
