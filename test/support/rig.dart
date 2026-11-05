/// A monitoring engine fed the way the live service feeds it: each 5 s a
/// paired waveform recording (when the capture tool uploads one) followed
/// by a telemetry frame. Test-only; every value is illustrative.
library;

import 'package:tuberya/core/detection/detection_config.dart';
import 'package:tuberya/core/monitoring/incident_policy.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

import 'frames.dart';
import 'waveforms.dart';

final rigDefaults = DetectionConfig.defaults('household-1');

/// Pressure equal to the test baseline mean, and one 0.5 PSI below it
/// (above the 0.30 PSI threshold for σ = 0.05).
const rigPressure = 1.0;
const rigPressureDrop = 0.5;

class Rig {
  /// With [primed], one frame without waveforms is fed first (so the next
  /// frame has a flow interval) and two leak-source recordings are fed
  /// after it (so the next recording completes three for TDOA).
  Rig({
    DetectionConfig? config,
    bool armed = true,
    DateTime? start,
    Map<String, Object?>? calibration,
    bool primed = true,
  }) : seq = FrameSequence(start: start),
       waves = WaveformFeed(calibration: calibration),
       engine = MonitoringEngine(
         config: config ?? rigDefaults,
         startedAt: start ?? daytime,
         armed: armed,
       ) {
    if (primed) {
      step(wave: false);
      prime();
    }
  }

  final FrameSequence seq;
  final WaveformFeed waves;
  MonitoringEngine engine;
  OpenIncidentRef? open;
  int created = 0;
  final decisions = <IncidentDecision>[];

  int count(IncidentAction action) =>
      decisions.where((d) => d.action == action).length;

  int get notifications => decisions.where((d) => d.notifies).length;

  /// Two leak-source recordings ending just before the next step's.
  void prime({double? sourceFromA = leakFromA}) {
    for (final back in const [8, 3]) {
      final at = seq.at.subtract(Duration(seconds: back));
      engine.observeWaveforms(
        waves.next(capturedAt: at, sourceFromA: sourceFromA),
        now: at.add(const Duration(seconds: 3)),
      );
    }
  }

  /// Feeds a recording captured 3 s before the next frame, then the frame.
  EngineResult step({
    double? source = leakFromA,
    bool wave = true,
    double inlet = 5,
    double outlet = 5,
    double? pressure = rigPressure,
    Duration step = const Duration(seconds: 5),
    String? condition = rigCondition,
  }) {
    if (wave) {
      final captured = seq.at.add(step).subtract(const Duration(seconds: 3));
      engine.observeWaveforms(
        waves.next(
          capturedAt: captured,
          sourceFromA: source,
          condition: condition,
        ),
        now: captured.add(const Duration(milliseconds: 2100)),
      );
    }
    return feed(
      seq.next(inlet: inlet, outlet: outlet, pressurePsi: pressure, step: step),
    );
  }

  EngineResult feed(PipeTelemetry frame, {DateTime? now}) {
    final result = engine.ingest(
      frame,
      now: now ?? frame.recordedAt!,
      openIncident: open,
    );
    final d = result.decision;
    decisions.add(d);
    final at = frame.recordedAt ?? now ?? daytime;
    switch (d.action) {
      case IncidentAction.create:
        created++;
        open = OpenIncidentRef(
          id: 'i$created',
          isLeak: d.isLeak,
          lastObservedAt: at,
        );
      case IncidentAction.escalate:
        open = OpenIncidentRef(id: open!.id, isLeak: true, lastObservedAt: at);
      case IncidentAction.recur:
      case IncidentAction.touch:
        open = OpenIncidentRef(
          id: open!.id,
          isLeak: open!.isLeak,
          lastObservedAt: at,
        );
      case IncidentAction.none:
        break;
    }
    return result;
  }

  List<EngineResult> run(
    int frames, {
    double? source = leakFromA,
    bool wave = true,
    double inlet = 5,
    double outlet = 5,
    double? pressure = rigPressure,
    Duration step = const Duration(seconds: 5),
  }) => [
    for (var i = 0; i < frames; i++)
      this.step(
        source: source,
        wave: wave,
        inlet: inlet,
        outlet: outlet,
        pressure: pressure,
        step: step,
      ),
  ];

  /// V + T + F + P: Leak Detected after 15 s.
  List<EngineResult> corroborated(int n) =>
      run(n, inlet: 6, outlet: 4, pressure: rigPressureDrop);

  /// V + T + F: Leak Detected after 30 s.
  List<EngineResult> flowLeak(int n) => run(n, inlet: 6, outlet: 4);

  /// V + T + P: Suspected Leak, never promoted.
  List<EngineResult> pressureSupported(int n) =>
      run(n, pressure: rigPressureDrop);

  /// V + T: Suspected Leak.
  List<EngineResult> suspect(int n) => run(n);

  /// No correlated source, flow loss: Suspected Leak (flow only).
  List<EngineResult> hydraulic(int n) =>
      run(n, source: null, inlet: 6, outlet: 4);

  /// No correlated source, balanced flow: Normal.
  List<EngineResult> normal(int n) => run(n, source: null);

  /// An administrator resolves the open incident.
  void resolve() => open = null;
}
