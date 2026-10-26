import 'package:flutter/material.dart';

import '../../core/tdoa/tdoa.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/sensor_node.dart';
import '../../models/tdoa_live_state.dart';
import 'dashboard_surface.dart';

/// TDOA leak localization for the admin Analysis tab.
///
/// Live mode shows only what [liveStates] derives from paired recordings.
/// Simulation mode has to be switched on, generates its recordings locally,
/// labels every result as simulated, and never feeds the live state.
class TdoaLocalizationPanel extends StatefulWidget {
  const TdoaLocalizationPanel({
    super.key,
    required this.liveStates,
    required this.sensorNodes,
    this.initialLive = const TdoaLiveState.connecting(),
    this.initialSensorNodes = const [],
    this.clock = DateTime.now,
  });

  /// Single-subscription streams are fine: they are listened to once for
  /// the panel's lifetime, whichever mode is showing.
  final Stream<TdoaLiveState> liveStates;
  final Stream<List<SensorNode>> sensorNodes;
  final TdoaLiveState initialLive;
  final List<SensorNode> initialSensorNodes;

  /// Timestamps simulated recordings ("generated at").
  final DateTime Function() clock;

  @override
  State<TdoaLocalizationPanel> createState() => _TdoaLocalizationPanelState();
}

class _SimulationRun {
  const _SimulationRun(this.simulation, this.result);
  final TdoaSimulationCase simulation;
  final TdoaResult result;
}

class _TdoaLocalizationPanelState extends State<TdoaLocalizationPanel> {
  bool _simulationEnabled = false;
  TdoaSimulationScenario _scenario = TdoaSimulationScenario.sourceNearA;
  _SimulationRun? _run;

  _SimulationRun _simulate(TdoaSimulationScenario scenario) {
    final simulation = TdoaSimulation.build(
      scenario,
      measuredAt: widget.clock(),
    );
    final result = const TdoaProcessor().analyzeRecording(
      simulation.recording,
      simulation.calibration,
    );
    return _SimulationRun(simulation, result);
  }

  void _setSimulation(bool enabled) {
    if (enabled == _simulationEnabled) return;
    setState(() {
      _simulationEnabled = enabled;
      _run = enabled ? _simulate(_scenario) : null;
    });
  }

  void _selectScenario(TdoaSimulationScenario scenario) {
    setState(() {
      _scenario = scenario;
      _run = _simulate(scenario);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The live streams stay subscribed in both modes, so switching modes
    // never re-listens to a single-subscription stream.
    return StreamBuilder<TdoaLiveState>(
      stream: widget.liveStates,
      initialData: widget.initialLive,
      builder: (context, live) => StreamBuilder<List<SensorNode>>(
        stream: widget.sensorNodes,
        initialData: widget.initialSensorNodes,
        builder: (context, sensors) => DashboardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _PanelHeader(),
              const SizedBox(height: 16),
              _ModeSelector(
                simulation: _simulationEnabled,
                onChanged: _setSimulation,
              ),
              const SizedBox(height: 16),
              if (_simulationEnabled)
                _SimulationView(
                  run: _run!,
                  scenario: _scenario,
                  onScenario: _selectScenario,
                )
              else
                _LiveView(
                  state: live.data ?? const TdoaLiveState.connecting(),
                  sensors: sensors.data ?? const [],
                ),
              const SizedBox(height: 16),
              Divider(color: ThemeColors.getBorderColor(context), height: 1),
              const SizedBox(height: 12),
              const _Footnote(),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Header and mode selector ───────────────────────────────────────────────

class _PanelHeader extends StatelessWidget {
  const _PanelHeader();

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(
          Icons.multiple_stop_rounded,
          size: 20,
          color: ThemeColors.getPrimary(context),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TDOA leak localization',
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: ThemeColors.getTextPrimary(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Delay = arrival at B − arrival at A. A positive delay means '
              'the source is closer to Sensor A.',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: ThemeColors.getTextSecondary(context),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.simulation, required this.onChanged});
  final bool simulation;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      _ChoicePill(
        label: 'Live sensors',
        icon: Icons.sensors_rounded,
        selected: !simulation,
        onTap: () => onChanged(false),
      ),
      _ChoicePill(
        label: 'Simulation',
        icon: Icons.science_outlined,
        selected: simulation,
        onTap: () => onChanged(true),
      ),
    ],
  );
}

// ─── Live mode ──────────────────────────────────────────────────────────────

class _LiveView extends StatelessWidget {
  const _LiveView({required this.state, required this.sensors});
  final TdoaLiveState state;
  final List<SensorNode> sensors;

  @override
  Widget build(BuildContext context) {
    final recording = state.recording;
    final body = switch (state.status) {
      TdoaLiveStatus.connecting => const _StateMessage(
        icon: Icons.sync_rounded,
        title: 'Checking for sensor recordings…',
        message: 'Looking for paired waveforms from Sensor A and Sensor B.',
      ),
      TdoaLiveStatus.unavailable => _StateMessage(
        icon: Icons.cloud_off_outlined,
        title: 'Live measurements unavailable',
        message:
            '${state.detail ?? 'The sensor database cannot be reached.'} '
            'Simulation is still available.',
      ),
      TdoaLiveStatus.waitingForRecordings => const _StateMessage(
        icon: Icons.hourglass_empty_rounded,
        title: 'Waiting for compatible sensor recordings',
        message:
            'The current firmware uploads vibration RMS, peak and single '
            'acceleration readings every 5 s. TDOA needs paired, '
            'time-aligned waveforms from Sensor A and Sensor B, so no '
            'location is calculated from those values.',
      ),
      TdoaLiveStatus.incompatibleRecording => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StateMessage(
            icon: Icons.hourglass_empty_rounded,
            title: 'Waiting for compatible sensor recordings',
            message:
                'The latest upload does not match the paired-recording '
                'format, so it was not used.',
          ),
          const SizedBox(height: 12),
          _ReasonList(reasons: state.problems),
        ],
      ),
      TdoaLiveStatus.calibrationRequired => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StateMessage(
            icon: Icons.straighten_rounded,
            title: 'Calibration required',
            message:
                'A paired recording was received, but sensor spacing and '
                'propagation speed have not been set from rig measurements. '
                'No location is calculated until they are.',
          ),
          if (state.calibrationProblems.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final problem in state.calibrationProblems)
              _Bullet(text: problem),
          ],
          if (recording != null) ...[
            const SizedBox(height: 16),
            _RecordingDetails(recording: recording),
          ],
        ],
      ),
      TdoaLiveStatus.processed => _ResultView(
        result: state.result!,
        recording: recording!,
        simulated: false,
        awaitingValidation: state.awaitingHardwareValidation,
        calibration: state.calibration,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        body,
        const SizedBox(height: 16),
        _SensorAvailability(state: state, sensors: sensors),
      ],
    );
  }
}

class _SensorAvailability extends StatelessWidget {
  const _SensorAvailability({required this.state, required this.sensors});
  final TdoaLiveState state;
  final List<SensorNode> sensors;

  SensorNode? _vibration(String position) {
    for (final s in sensors) {
      if (s.type == SensorNode.typeVibration && s.position == position) {
        return s;
      }
    }
    return null;
  }

  static String _status(SensorNode? sensor) {
    if (sensor == null) return 'Not registered';
    if (sensor.isSimulated) return 'Sample node, no hardware';
    if (sensor.isOnline) {
      return 'Online · ${Helpers.formatTime(sensor.lastUpdated)}';
    }
    return 'Offline';
  }

  String get _paired => switch (state.status) {
    TdoaLiveStatus.connecting => 'Checking…',
    TdoaLiveStatus.unavailable => 'Unknown',
    TdoaLiveStatus.waitingForRecordings => 'Not received',
    TdoaLiveStatus.incompatibleRecording => 'Received, incompatible format',
    TdoaLiveStatus.calibrationRequired || TdoaLiveStatus.processed =>
      'Received · ${Helpers.formatDateTime(state.recording!.measuredAt)}',
  };

  @override
  Widget build(BuildContext context) {
    final a = _vibration('a');
    final b = _vibration('b');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DashboardEyebrow('SENSOR AVAILABILITY'),
        const SizedBox(height: 8),
        _AvailabilityLine(
          label: 'Sensor A',
          value: _status(a),
          online: a?.isOnline == true && a?.isSimulated == false,
        ),
        _AvailabilityLine(
          label: 'Sensor B',
          value: _status(b),
          online: b?.isOnline == true && b?.isSimulated == false,
        ),
        _AvailabilityLine(
          label: 'Paired waveforms',
          value: _paired,
          online:
              state.status == TdoaLiveStatus.processed ||
              state.status == TdoaLiveStatus.calibrationRequired,
        ),
      ],
    );
  }
}

class _AvailabilityLine extends StatelessWidget {
  const _AvailabilityLine({
    required this.label,
    required this.value,
    required this.online,
  });
  final String label, value;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final color = online
        ? ThemeColors.getPrimary(context)
        : ThemeColors.getTextTertiary(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              online ? Icons.sensors_rounded : Icons.sensors_off_rounded,
              size: 14,
              color: color,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$label  ',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: ThemeColors.getTextPrimary(context),
                    ),
                  ),
                  TextSpan(text: value),
                ],
              ),
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: ThemeColors.getTextSecondary(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Simulation mode ────────────────────────────────────────────────────────

class _SimulationView extends StatelessWidget {
  const _SimulationView({
    required this.run,
    required this.scenario,
    required this.onScenario,
  });
  final _SimulationRun run;
  final TdoaSimulationScenario scenario;
  final ValueChanged<TdoaSimulationScenario> onScenario;

  @override
  Widget build(BuildContext context) {
    final simulation = run.simulation;
    final p = simulation.parameters;
    final truth = simulation.trueSourceFromAMeters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Notice(
          icon: Icons.science_outlined,
          color: ThemeColors.getSuspect(context),
          background: ThemeColors.getSuspectBackground(context),
          title: 'Simulation mode — not a measurement',
          message:
              'Recordings are generated in the app with illustrative values '
              '(${p.sensorSpacingMeters.toStringAsFixed(2)} m spacing, '
              '${p.propagationSpeedMetersPerSecond.toStringAsFixed(0)} m/s, '
              '${p.sampleRateHz.toStringAsFixed(0)} Hz). They are not '
              'calibrated hardware values, and nothing here is saved or '
              'mixed with live data.',
        ),
        const SizedBox(height: 14),
        const DashboardEyebrow('SCENARIO'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in TdoaSimulationScenario.values)
              _ChoicePill(
                label: s.label,
                selected: s == scenario,
                onTap: () => onScenario(s),
                compact: true,
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          scenario.description,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: ThemeColors.getTextSecondary(context),
          ),
        ),
        if (truth != null) ...[
          const SizedBox(height: 4),
          Text(
            'Simulated source: ${truth.toStringAsFixed(2)} m from Sensor A '
            '(known only in simulation).',
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: ThemeColors.getTextTertiary(context),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _ResultView(
          result: run.result,
          recording: simulation.recording,
          simulated: true,
          awaitingValidation: true,
          trueSourceFromAMeters: truth,
        ),
      ],
    );
  }
}

// ─── Result (shared by live and simulation) ─────────────────────────────────

class _ResultView extends StatelessWidget {
  const _ResultView({
    required this.result,
    required this.recording,
    required this.simulated,
    required this.awaitingValidation,
    this.calibration,
    this.trueSourceFromAMeters,
  });

  final TdoaResult result;
  final TdoaRecordingPair recording;
  final bool simulated;
  final bool awaitingValidation;
  final TdoaCalibration? calibration;
  final double? trueSourceFromAMeters;

  @override
  Widget build(BuildContext context) {
    final valid = result.isValid;
    final score = result.correlationScore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (simulated)
              _Tag(
                label: 'Simulated result',
                icon: Icons.science_outlined,
                color: ThemeColors.getSuspect(context),
              )
            else
              _Tag(
                label: 'Live measurement',
                icon: Icons.sensors_rounded,
                color: ThemeColors.getPrimary(context),
              ),
            if (!simulated && awaitingValidation)
              _Tag(
                label: 'Awaiting hardware validation',
                icon: Icons.pending_outlined,
                color: ThemeColors.getTextSecondary(context),
              ),
            valid
                ? _Tag(
                    label: 'Location estimated',
                    icon: Icons.my_location_rounded,
                    color: ThemeColors.getPrimary(context),
                  )
                : _Tag(
                    label: 'Rejected',
                    icon: Icons.block_rounded,
                    color: ThemeColors.getTextSecondary(context),
                  ),
          ],
        ),
        const SizedBox(height: 14),
        if (valid) ...[
          _PipeDiagram(
            spacingMeters: result.sensorSpacingMeters!,
            estimateFromAMeters: result.distanceFromAMeters!,
            distanceFromBMeters: result.distanceFromBMeters!,
            trueSourceFromAMeters: trueSourceFromAMeters,
          ),
          const SizedBox(height: 14),
          _MetricGrid(
            metrics: [
              _Metric('Delay (B − A)', _signedMs(result.delaySeconds!), 'ms'),
              _Metric(
                'Correlation score',
                score!.toStringAsFixed(2),
                '(−1 to 1)',
              ),
              _Metric(
                'From Sensor A',
                result.distanceFromAMeters!.toStringAsFixed(2),
                'm',
              ),
              _Metric(
                'From Sensor B',
                result.distanceFromBMeters!.toStringAsFixed(2),
                'm',
              ),
            ],
          ),
        ] else ...[
          Text(
            'No location: this recording failed the checks below.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: ThemeColors.getTextPrimary(context),
            ),
          ),
          const SizedBox(height: 8),
          _ReasonList(reasons: result.rejections),
          if (score != null) ...[
            const SizedBox(height: 4),
            Text(
              'Correlation score at the best alignment: '
              '${score.toStringAsFixed(2)} (−1 to 1).',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: ThemeColors.getTextTertiary(context),
              ),
            ),
          ],
        ],
        const SizedBox(height: 16),
        _RecordingDetails(
          recording: recording,
          simulated: simulated,
          calibration: calibration,
        ),
      ],
    );
  }

  static String _signedMs(double seconds) {
    final ms = seconds * 1000;
    final text = ms.abs().toStringAsFixed(2);
    if (text == '0.00') return text;
    return ms > 0 ? '+$text' : '−$text';
  }
}

class _Metric {
  const _Metric(this.label, this.value, this.unit);
  final String label, value, unit;
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.metrics});
  final List<_Metric> metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final twoColumns =
          constraints.maxWidth >= 300 &&
          MediaQuery.textScalerOf(context).scale(14) <= 18;
      Widget tile(_Metric m) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ThemeColors.getCardBackgroundAlt(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ThemeColors.getBorderColor(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              m.label,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: ThemeColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 4),
            ReadingValue(value: m.value, unit: m.unit, size: 20),
          ],
        ),
      );
      if (!twoColumns) {
        return Column(
          children: [
            for (var i = 0; i < metrics.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              tile(metrics[i]),
            ],
          ],
        );
      }
      return Column(
        children: [
          for (var i = 0; i < metrics.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tile(metrics[i])),
                  const SizedBox(width: 8),
                  Expanded(
                    child: i + 1 < metrics.length
                        ? tile(metrics[i + 1])
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Sensor A on the left, Sensor B on the right, the estimate as a filled
/// marker and (simulation only) the true source as a hollow ring.
class _PipeDiagram extends StatelessWidget {
  const _PipeDiagram({
    required this.spacingMeters,
    required this.estimateFromAMeters,
    required this.distanceFromBMeters,
    this.trueSourceFromAMeters,
  });

  final double spacingMeters;
  final double estimateFromAMeters;
  final double distanceFromBMeters;
  final double? trueSourceFromAMeters;

  @override
  Widget build(BuildContext context) {
    final labelStyle = TextStyle(
      fontSize: 11,
      height: 1.4,
      color: ThemeColors.getTextSecondary(context),
    );
    final truth = trueSourceFromAMeters;
    return Semantics(
      label:
          'Estimated source ${estimateFromAMeters.toStringAsFixed(2)} metres '
          'from Sensor A and ${distanceFromBMeters.toStringAsFixed(2)} metres '
          'from Sensor B',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 36,
              width: double.infinity,
              child: CustomPaint(
                painter: _PipePainter(
                  estimate: estimateFromAMeters / spacingMeters,
                  truth: truth == null ? null : truth / spacingMeters,
                  line: ThemeColors.getBorderColor(context),
                  node: ThemeColors.getTextSecondary(context),
                  marker: ThemeColors.getPrimary(context),
                  ring: ThemeColors.getSuspect(context),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text('Sensor A · 0 m', style: labelStyle)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Sensor B · ${spacingMeters.toStringAsFixed(2)} m',
                    textAlign: TextAlign.end,
                    style: labelStyle,
                  ),
                ),
              ],
            ),
            if (truth != null) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  _Legend(
                    filled: true,
                    color: ThemeColors.getPrimary(context),
                    label: 'Estimate',
                  ),
                  _Legend(
                    filled: false,
                    color: ThemeColors.getSuspect(context),
                    label: 'Simulated true source',
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PipePainter extends CustomPainter {
  _PipePainter({
    required this.estimate,
    required this.truth,
    required this.line,
    required this.node,
    required this.marker,
    required this.ring,
  });

  /// Positions as a fraction of the spacing, 0 = Sensor A, 1 = Sensor B.
  final double estimate;
  final double? truth;
  final Color line, node, marker, ring;

  @override
  void paint(Canvas canvas, Size size) {
    const nodeRadius = 6.0;
    final y = size.height / 2;
    final left = nodeRadius + 2;
    final right = size.width - nodeRadius - 2;
    double xAt(double fraction) =>
        left + (right - left) * fraction.clamp(0.0, 1.0);

    canvas.drawLine(
      Offset(left, y),
      Offset(right, y),
      Paint()
        ..color = line
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    final nodePaint = Paint()..color = node;
    canvas
      ..drawCircle(Offset(left, y), nodeRadius, nodePaint)
      ..drawCircle(Offset(right, y), nodeRadius, nodePaint);

    final t = truth;
    if (t != null) {
      canvas.drawCircle(
        Offset(xAt(t), y),
        10,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    canvas.drawCircle(Offset(xAt(estimate), y), 6.5, Paint()..color = marker);
  }

  @override
  bool shouldRepaint(covariant _PipePainter old) =>
      old.estimate != estimate ||
      old.truth != truth ||
      old.line != line ||
      old.node != node ||
      old.marker != marker ||
      old.ring != ring;
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.filled,
    required this.color,
    required this.label,
  });
  final bool filled;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? color : null,
          border: filled ? null : Border.all(color: color, width: 2),
        ),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            height: 1.4,
            color: ThemeColors.getTextSecondary(context),
          ),
        ),
      ),
    ],
  );
}

class _RecordingDetails extends StatelessWidget {
  const _RecordingDetails({
    required this.recording,
    this.simulated = false,
    this.calibration,
  });
  final TdoaRecordingPair recording;
  final bool simulated;
  final TdoaCalibration? calibration;

  static String _channel(TdoaChannel c) => c.available
      ? '${c.sensorId} · ${c.axis ?? '?'} axis · ${c.samples.length} samples '
            '(m/s²)'
      : '${c.sensorId} · unavailable during capture';

  @override
  Widget build(BuildContext context) {
    final fs = recording.sampleRateHz;
    final n = recording.sampleCount;
    final duration = fs > 0 && fs.isFinite
        ? ' · ${(n / fs).toStringAsFixed(2)} s'
        : '';
    final cal = calibration;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DashboardEyebrow('RECORDING'),
        const SizedBox(height: 8),
        _DetailLine(
          label: simulated ? 'Generated' : 'Measured',
          value: simulated
              ? '${Helpers.formatDateTime(recording.measuredAt)} (simulated)'
              : Helpers.formatDateTime(recording.measuredAt),
        ),
        if (!simulated && recording.uploadedAt != null)
          _DetailLine(
            label: 'Uploaded',
            value: Helpers.formatDateTime(recording.uploadedAt!),
          ),
        _DetailLine(
          label: 'Sampling',
          value: '${fs.toStringAsFixed(0)} Hz · $n samples$duration',
        ),
        _DetailLine(label: 'Sensor A', value: _channel(recording.a)),
        _DetailLine(label: 'Sensor B', value: _channel(recording.b)),
        if (cal != null)
          _DetailLine(
            label: 'Calibration',
            value:
                '${cal.sensorSpacingMeters.toStringAsFixed(2)} m spacing · '
                '${cal.propagationSpeedMetersPerSecond.toStringAsFixed(0)} m/s'
                ' · bias ${(cal.timingBiasSeconds * 1000).toStringAsFixed(2)}'
                ' ms${cal.hardwareValidated ? '' : ' · not yet validated'}',
          ),
      ],
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label  ',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: ThemeColors.getTextPrimary(context),
            ),
          ),
          TextSpan(text: value),
        ],
      ),
      style: TextStyle(
        fontSize: 12,
        height: 1.5,
        color: ThemeColors.getTextSecondary(context),
      ),
    ),
  );
}

// ─── Small building blocks ──────────────────────────────────────────────────

class _ReasonList extends StatelessWidget {
  const _ReasonList({required this.reasons});
  final List<TdoaRejection> reasons;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final reason in reasons)
        _Bullet(title: reason.code.label, text: reason.message),
    ],
  );
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text, this.title});
  final String? title;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(
            Icons.error_outline_rounded,
            size: 14,
            color: ThemeColors.getTextTertiary(context),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (title != null)
                  TextSpan(
                    text: '$title. ',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: ThemeColors.getTextPrimary(context),
                    ),
                  ),
                TextSpan(text: text),
              ],
            ),
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: ThemeColors.getTextSecondary(context),
            ),
          ),
        ),
      ],
    ),
  );
}

class _StateMessage extends StatelessWidget {
  const _StateMessage({
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title, message;

  @override
  Widget build(BuildContext context) => _Notice(
    icon: icon,
    color: ThemeColors.getTextSecondary(context),
    background: ThemeColors.getCardBackgroundAlt(context),
    title: title,
    message: message,
  );
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final Color color, background;
  final String title, message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: ThemeColors.getBorderColor(context)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: ThemeColors.getTextPrimary(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: ThemeColors.getTextSecondary(context),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.icon, required this.color});
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.compact = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final foreground = selected
        ? Colors.white
        : ThemeColors.getTextSecondary(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? ThemeColors.getPrimaryDark(context)
            : ThemeColors.getCardBackground(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: selected
                ? Colors.transparent
                : ThemeColors.getBorderColor(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 12 : 14,
                vertical: 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: foreground,
                        fontSize: compact ? 12 : 13,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote();

  @override
  Widget build(BuildContext context) => Text(
    'Correlation score shows how closely the two recordings match at the '
    'best alignment (−1 to 1). It is not the probability that a leak '
    'exists. Acceptance thresholds are provisional until hardware '
    'validation.',
    style: TextStyle(
      fontSize: 11,
      height: 1.5,
      color: ThemeColors.getTextTertiary(context),
    ),
  );
}
