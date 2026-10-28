import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/flow_interval.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

import '../support/frames.dart';

PipeTelemetry _frame({
  required int uptimeMs,
  double? inletTotal = 100,
  double? outletTotal = 100,
  int offsetSeconds = 0,
}) => PipeTelemetry.fromSnapshotValue(
  firmwareFrame(
    at: daytime.add(Duration(seconds: offsetSeconds)),
    uptimeMs: uptimeMs,
    inletTotal: inletTotal,
    outletTotal: outletTotal,
    inletRate: 6.667,
    outletRate: 0,
  ),
)!;

FlowInterval _derive(PipeTelemetry? a, PipeTelemetry b) =>
    FlowInterval.derive(a, b, maxInterval: const Duration(seconds: 15));

void main() {
  test('averages both channels over the same board-uptime interval', () {
    final interval = _derive(
      _frame(uptimeMs: 60000, inletTotal: 100, outletTotal: 50),
      _frame(uptimeMs: 66000, inletTotal: 100.5, outletTotal: 50.4),
    );
    expect(interval.status, FlowIntervalStatus.derived);
    expect(interval.duration, const Duration(seconds: 6));
    expect(interval.inletLpm, closeTo(5.0, 1e-9));
    expect(interval.outletLpm, closeTo(4.0, 1e-9));
    expect(interval.differenceLpm, closeTo(1.0, 1e-9));
  });

  test('ignores the noisy short-window rate field entirely', () {
    // The rate field says 6.667 L/min; the counters show no flow.
    final interval = _derive(_frame(uptimeMs: 60000), _frame(uptimeMs: 65000));
    expect(interval.inletLpm, 0);
  });

  test('needs an earlier frame', () {
    expect(
      _derive(null, _frame(uptimeMs: 1)).status,
      FlowIntervalStatus.firstFrame,
    );
  });

  test('detects a reboot when uptime decreases', () {
    final interval = _derive(
      _frame(uptimeMs: 600000, inletTotal: 500),
      _frame(uptimeMs: 4000, inletTotal: 0.2),
    );
    expect(interval.status, FlowIntervalStatus.reboot);
    expect(interval.breaksContinuity, isTrue);
    expect(interval.inletLpm, isNull);
  });

  test('rejects a decreasing counter without an uptime reset', () {
    final interval = _derive(
      _frame(uptimeMs: 60000, inletTotal: 10),
      _frame(uptimeMs: 65000, inletTotal: 9),
    );
    expect(interval.status, FlowIntervalStatus.counterDecrease);
    expect(interval.breaksContinuity, isTrue);
  });

  test('a repeated uptime is a duplicate, not a zero-flow interval', () {
    expect(
      _derive(_frame(uptimeMs: 60000), _frame(uptimeMs: 60000)).status,
      FlowIntervalStatus.duplicate,
    );
  });

  test('never averages across a gap longer than the continuity gap', () {
    final interval = _derive(
      _frame(uptimeMs: 60000),
      _frame(uptimeMs: 3660000),
    );
    expect(interval.status, FlowIntervalStatus.gap);
    expect(interval.breaksContinuity, isTrue);
  });

  test('rejects intervals too short to average', () {
    expect(
      _derive(_frame(uptimeMs: 60000), _frame(uptimeMs: 60500)).status,
      FlowIntervalStatus.tooShort,
    );
  });

  test('missing counters or uptime make the interval unavailable', () {
    expect(
      _derive(
        _frame(uptimeMs: 60000),
        _frame(uptimeMs: 65000, outletTotal: null),
      ).status,
      FlowIntervalStatus.missingCounters,
    );
    final noUptime = PipeTelemetry.fromSnapshotValue({
      'flow_in': {'total_liters': 1.0},
      'flow_out': {'total_liters': 1.0},
    })!;
    expect(
      _derive(_frame(uptimeMs: 60000), noUptime).status,
      FlowIntervalStatus.missingCounters,
    );
  });
}
