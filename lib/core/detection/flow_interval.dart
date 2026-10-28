import '../../models/pipe_telemetry.dart';

/// Whether a matched inlet/outlet interval average could be derived.
enum FlowIntervalStatus {
  /// Both channels averaged over the same board-uptime interval.
  derived,

  /// No earlier accepted frame to pair with.
  firstFrame,

  /// A cumulative total or the uptime is missing or invalid in either frame.
  missingCounters,

  /// The board's uptime went backwards: it restarted and its counters reset.
  reboot,

  /// A cumulative total decreased although uptime did not.
  counterDecrease,

  /// The same uptime as the previous frame: no new interval.
  duplicate,

  /// The interval is longer than the continuity gap.
  gap,

  /// The interval is too short to average meaningfully.
  tooShort,
}

/// Inlet and outlet flow averaged over one matched interval.
///
/// The firmware's `flow_rate_lpm` is measured over its ~20 ms sampling
/// interval (one pulse ≈ 6.7 L/min at 450 pulses/L), so it is unsuitable as
/// leak evidence. Both `total_liters` counters are sampled together in
/// `updateFlowMeasurements()`, so their differences between two frames
/// share one interval. The interval length is the board's own `uptime_ms`
/// difference, not the upload or receipt time.
class FlowInterval {
  const FlowInterval._({
    required this.status,
    this.inletLpm,
    this.outletLpm,
    this.inletLiters,
    this.outletLiters,
    this.duration,
    this.startUptimeMs,
    this.endUptimeMs,
  });

  const FlowInterval.unavailable(FlowIntervalStatus status)
    : this._(status: status);

  final FlowIntervalStatus status;
  final double? inletLpm;
  final double? outletLpm;
  final double? inletLiters;
  final double? outletLiters;
  final Duration? duration;
  final int? startUptimeMs;
  final int? endUptimeMs;

  bool get isDerived => status == FlowIntervalStatus.derived;

  /// Signed Qin − Qout in L/min. Positive means more water entered the
  /// segment than left it; negative is an inconsistency, not a leak.
  double? get differenceLpm => isDerived ? inletLpm! - outletLpm! : null;

  /// Whether this interval breaks the observation continuity.
  bool get breaksContinuity =>
      status == FlowIntervalStatus.reboot ||
      status == FlowIntervalStatus.counterDecrease ||
      status == FlowIntervalStatus.gap;

  String get description => switch (status) {
    FlowIntervalStatus.derived =>
      'Average over ${(duration!.inMilliseconds / 1000).toStringAsFixed(1)} s '
          'from cumulative pulse totals (board uptime clock)',
    FlowIntervalStatus.firstFrame =>
      'Waiting for a second frame to average flow',
    FlowIntervalStatus.missingCounters =>
      'Cumulative flow totals or uptime missing; interval average unavailable',
    FlowIntervalStatus.reboot =>
      'Board restarted (uptime reset); counters restarted',
    FlowIntervalStatus.counterDecrease =>
      'A cumulative flow total decreased; interval discarded',
    FlowIntervalStatus.duplicate => 'Repeated frame; no new interval',
    FlowIntervalStatus.gap =>
      'Frames too far apart; interval not treated as continuous',
    FlowIntervalStatus.tooShort => 'Interval too short to average',
  };

  /// Derives the matched interval from [previous] to [current].
  ///
  /// Both frames must carry valid `uptime_ms` and both channels'
  /// `total_liters`. An interval longer than [maxInterval] is a gap; one
  /// shorter than [minInterval] is rejected.
  static FlowInterval derive(
    PipeTelemetry? previous,
    PipeTelemetry current, {
    required Duration maxInterval,
    Duration minInterval = const Duration(seconds: 1),
  }) {
    if (previous == null) {
      return const FlowInterval.unavailable(FlowIntervalStatus.firstFrame);
    }
    final start = previous.uptimeMs;
    final end = current.uptimeMs;
    final inStart = previous.inlet.totalLiters.value;
    final inEnd = current.inlet.totalLiters.value;
    final outStart = previous.outlet.totalLiters.value;
    final outEnd = current.outlet.totalLiters.value;
    if (start == null || end == null) {
      return const FlowInterval.unavailable(FlowIntervalStatus.missingCounters);
    }
    if (end < start) {
      return const FlowInterval.unavailable(FlowIntervalStatus.reboot);
    }
    if (end == start) {
      return const FlowInterval.unavailable(FlowIntervalStatus.duplicate);
    }
    if (inStart == null ||
        inEnd == null ||
        outStart == null ||
        outEnd == null) {
      return const FlowInterval.unavailable(FlowIntervalStatus.missingCounters);
    }
    if (inEnd < inStart || outEnd < outStart) {
      return const FlowInterval.unavailable(FlowIntervalStatus.counterDecrease);
    }
    final duration = Duration(milliseconds: end - start);
    if (duration > maxInterval) {
      return const FlowInterval.unavailable(FlowIntervalStatus.gap);
    }
    if (duration < minInterval) {
      return const FlowInterval.unavailable(FlowIntervalStatus.tooShort);
    }
    final minutes = duration.inMilliseconds / 60000;
    final inletLiters = inEnd - inStart;
    final outletLiters = outEnd - outStart;
    return FlowInterval._(
      status: FlowIntervalStatus.derived,
      inletLpm: inletLiters / minutes,
      outletLpm: outletLiters / minutes,
      inletLiters: inletLiters,
      outletLiters: outletLiters,
      duration: duration,
      startUptimeMs: start,
      endUptimeMs: end,
    );
  }
}
