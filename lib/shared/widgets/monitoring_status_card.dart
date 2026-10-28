import 'package:flutter/material.dart';

import '../../core/detection/leak_classifier.dart';
import '../../core/monitoring/monitoring_engine.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';
import 'dashboard_surface.dart';

/// The current monitoring condition, kept separate from open incidents.
///
/// Normal / Suspect / Leak Detected use green / yellow / red. Offline,
/// stale, waiting and insufficient-data states are neutral and never shown
/// as Normal. Without a sustained condition, an abnormal reading is shown as
/// "checking" with its progress.
class MonitoringStatusCard extends StatefulWidget {
  const MonitoringStatusCard({
    super.key,
    required this.snapshot,
    this.openIncidents = const [],
    this.onOpenIncident,
  });

  final MonitoringSnapshot snapshot;

  /// Incidents still active, from any origin.
  final List<LeakAlert> openIncidents;
  final ValueChanged<LeakAlert>? onOpenIncident;

  @override
  State<MonitoringStatusCard> createState() => _MonitoringStatusCardState();
}

class _MonitoringStatusCardState extends State<MonitoringStatusCard> {
  bool _expanded = false;

  ({IconData icon, Color color, Color? background}) _style(
    BuildContext context,
    MonitoringDisplay display,
  ) {
    final neutral = ThemeColors.getTextSecondary(context);
    return switch (display) {
      MonitoringDisplay.normal => (
        icon: Icons.check_circle_outline_rounded,
        color: ThemeColors.getNormal(context),
        background: ThemeColors.getNormalBackground(context),
      ),
      MonitoringDisplay.suspect => (
        icon: Icons.warning_amber_rounded,
        color: ThemeColors.getSuspect(context),
        background: ThemeColors.getSuspectBackground(context),
      ),
      MonitoringDisplay.leakDetected => (
        icon: Icons.error_outline_rounded,
        color: ThemeColors.getLeakDetected(context),
        background: ThemeColors.getLeakBackground(context),
      ),
      MonitoringDisplay.confirming => (
        icon: Icons.hourglass_top_rounded,
        color: ThemeColors.getSuspect(context),
        background: null,
      ),
      MonitoringDisplay.insufficientData => (
        icon: Icons.help_outline_rounded,
        color: neutral,
        background: null,
      ),
      MonitoringDisplay.stale => (
        icon: Icons.history_toggle_off_rounded,
        color: neutral,
        background: null,
      ),
      MonitoringDisplay.offline => (
        icon: Icons.cloud_off_outlined,
        color: neutral,
        background: null,
      ),
      MonitoringDisplay.waiting => (
        icon: Icons.sensors_rounded,
        color: neutral,
        background: null,
      ),
      MonitoringDisplay.paused => (
        icon: Icons.pause_circle_outline_rounded,
        color: neutral,
        background: null,
      ),
    };
  }

  String _description(MonitoringSnapshot s) {
    final c = s.classification;
    final seen = s.latestSeenAt;
    switch (s.display) {
      case MonitoringDisplay.offline:
        return s.detail ??
            'Live telemetry cannot be read, so the pipe condition is unknown.';
      case MonitoringDisplay.paused:
        return 'Monitoring pauses while the app is in the background. '
            'The app does not detect leaks while it is closed.';
      case MonitoringDisplay.waiting:
        return s.detail ??
            'No recent sensor frame has been received, so the pipe condition '
                'is unknown.';
      case MonitoringDisplay.stale:
        return seen == null
            ? 'The latest frame is too old to classify.'
            : 'The latest frame is from ${Helpers.getRelativeTime(seen)}. '
                  'The pipe condition is unknown until fresh readings arrive.';
      case MonitoringDisplay.insufficientData:
        return c?.headline ??
            'Not enough valid readings to classify the pipe condition.';
      case MonitoringDisplay.confirming:
        final so = s.abnormalFor;
        final progress = so == null
            ? ''
            : ' It has lasted ${so.inSeconds} s of the '
                  '${s.requiredDuration.inSeconds} s required before it is reported.';
        return '${c?.level.label ?? 'Unusual'} reading.$progress '
            '${c?.headline ?? ''}';
      case MonitoringDisplay.normal:
      case MonitoringDisplay.suspect:
      case MonitoringDisplay.leakDetected:
        final sustained =
            s.display == MonitoringDisplay.normal || s.abnormalFor == null
            ? ''
            : ' Sustained for ${s.abnormalFor!.inSeconds} s.';
        return '${c?.headline ?? ''}$sustained';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final display = s.display;
    final style = _style(context, display);
    final c = s.classification;
    final hasEvidence =
        c != null &&
        display != MonitoringDisplay.offline &&
        display != MonitoringDisplay.waiting;
    final open = [...widget.openIncidents]
      ..sort((a, b) {
        final severity = (b.isLeakDetected ? 1 : 0).compareTo(
          a.isLeakDetected ? 1 : 0,
        );
        return severity != 0
            ? severity
            : b.triggeredAt.compareTo(a.triggeredAt);
      });
    final secondary = ThemeColors.getTextSecondary(context);

    return DashboardSurface(
      color: style.background,
      borderColor: style.background == null
          ? null
          : style.color.withValues(alpha: 0.35),
      child: Semantics(
        container: true,
        label: 'Monitoring condition: ${display.label}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(style.icon, color: style.color, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const DashboardEyebrow('MONITORING CONDITION'),
                          if (s.isSimulated) const _SimulationChip(),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        display.label,
                        style: TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 20,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: style.color,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _description(s).trim(),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: ThemeColors.getTextPrimary(context),
              ),
            ),
            if (s.settling) ...[
              const SizedBox(height: 6),
              Text(
                'Settling after a restart or configuration change: readings '
                'are shown but not yet counted toward a sustained condition.',
                style: TextStyle(fontSize: 11.5, height: 1.4, color: secondary),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              [
                if (s.latestSeenAt != null)
                  'Latest frame ${Helpers.formatDateTime(s.latestSeenAt!)}',
                s.isSimulated ? 'Simulated data' : 'Live device',
                if (c?.inactiveHours == true) 'Inactive hours',
              ].join(' · '),
              style: TextStyle(fontSize: 11, height: 1.4, color: secondary),
            ),
            if (hasEvidence) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(48, 40),
                  ),
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _expanded ? 'Hide explanation' : 'Why this condition?',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (_expanded) _Explanation(classification: c),
            ],
            if (open.isNotEmpty) ...[
              const SizedBox(height: 8),
              Divider(color: ThemeColors.getBorderColor(context), height: 1),
              const SizedBox(height: 10),
              _OpenIncidentLine(
                incident: open.first,
                count: open.length,
                onOpen: widget.onOpenIncident,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Explanation extends StatelessWidget {
  const _Explanation({required this.classification});
  final Classification classification;

  @override
  Widget build(BuildContext context) {
    final c = classification;
    final secondary = ThemeColors.getTextSecondary(context);
    final primary = ThemeColors.getTextPrimary(context);
    Widget line(String text, {Color? color}) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•  ', style: TextStyle(fontSize: 12, color: color ?? primary)),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: color ?? primary,
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final reason in c.reasons) line(reason),
        if (c.missingEvidence.isNotEmpty) ...[
          const SizedBox(height: 4),
          const DashboardEyebrow('NOT EVALUATED'),
          const SizedBox(height: 4),
          for (final missing in c.missingEvidence)
            line(missing, color: secondary),
        ],
        if (c.diagnostics.isNotEmpty) ...[
          const SizedBox(height: 4),
          const DashboardEyebrow('CHECK'),
          const SizedBox(height: 4),
          for (final note in c.diagnostics)
            line(note, color: ThemeColors.getSuspect(context)),
        ],
        const SizedBox(height: 6),
        Text(
          'Provisional thresholds · ${c.algorithmVersion} · ${c.configVersion}. '
          'This is an application classification, not an independently '
          'verified physical leak. Changing sensitivity changes how the app '
          'evaluates readings, not how often the sensors sample.',
          style: TextStyle(fontSize: 10.5, height: 1.4, color: secondary),
        ),
      ],
    );
  }
}

class _OpenIncidentLine extends StatelessWidget {
  const _OpenIncidentLine({
    required this.incident,
    required this.count,
    this.onOpen,
  });
  final LeakAlert incident;
  final int count;
  final ValueChanged<LeakAlert>? onOpen;

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, incident.severity);
    final label = incident.isLeakDetected ? 'Leak Detected' : 'Suspect';
    return InkWell(
      onTap: onOpen == null ? null : () => onOpen!(incident),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.flag_outlined, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${count == 1 ? 'An incident remains open' : '$count incidents remain open'}: '
                '$label since ${Helpers.formatDateTime(incident.triggeredAt)}'
                '${incident.isSimulated ? ' (simulated)' : ''}. '
                'Open incidents stay open until an administrator resolves '
                'them, even if readings return to normal or telemetry stops.',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: ThemeColors.getTextPrimary(context),
                ),
              ),
            ),
            if (onOpen != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: ThemeColors.getTextTertiary(context),
              ),
          ],
        ),
      ),
    );
  }
}

class _SimulationChip extends StatelessWidget {
  const _SimulationChip();

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getSuspect(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'SIMULATION',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
          color: color,
        ),
      ),
    );
  }
}

/// Short label for a source, used in lists.
String sourceBadge(LeakAlert alert) => switch ((alert.origin, alert.source)) {
  (AlertOrigin.server, _) => 'Server record',
  (AlertOrigin.device, TelemetrySource.live) => 'This device',
  (AlertOrigin.device, TelemetrySource.simulation) => 'Simulated',
};
