import 'package:flutter/material.dart';

import '../../core/detection/leak_classifier.dart';
import '../../core/monitoring/monitoring_engine.dart';
import '../../core/theme/app_styles.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';
import 'dashboard_surface.dart';

/// The current monitoring condition, kept separate from open incidents.
///
/// Normal / Suspected Leak / Leak Detected use green / yellow / red. The
/// advisory Hydraulic Warning and Vibration Anomaly use the warning colour
/// without a filled background, because they never open an incident.
/// Offline, stale, waiting and insufficient-data states are neutral and
/// never shown as Normal. Without a sustained condition, an unusual reading
/// is shown as "checking" with its progress.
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
      MonitoringDisplay.hydraulicWarning => (
        icon: Icons.water_drop_outlined,
        color: ThemeColors.getSuspect(context),
        background: null,
      ),
      MonitoringDisplay.vibrationAnomaly => (
        icon: Icons.graphic_eq_rounded,
        color: ThemeColors.getSuspect(context),
        background: null,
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

  /// One plain sentence for residents. The classifier's technical
  /// headline and reasons are under "Why this condition?".
  String _description(MonitoringSnapshot s) {
    final seen = s.latestSeenAt;
    final sustained = s.abnormalFor == null
        ? ''
        : ' This has lasted ${s.abnormalFor!.inSeconds} s.';
    switch (s.display) {
      case MonitoringDisplay.offline:
        return s.detail ??
            'The app cannot reach the sensors, so the pipe condition is '
                'unknown.';
      case MonitoringDisplay.paused:
        return 'Monitoring is paused while the app is in the background. '
            'Leaks are not detected while the app is closed.';
      case MonitoringDisplay.waiting:
        return s.detail ??
            'No recent readings from the device yet, so the pipe condition '
                'is unknown.';
      case MonitoringDisplay.stale:
        return seen == null
            ? 'The latest reading is too old to use.'
            : 'The latest reading is from ${Helpers.getRelativeTime(seen)}. '
                  'Waiting for fresh readings.';
      case MonitoringDisplay.insufficientData:
        return 'Not enough valid readings to judge the pipe condition.';
      case MonitoringDisplay.confirming:
        final so = s.confirmingFor;
        return so == null
            ? 'An unusual reading is being checked before it is reported.'
            : 'An unusual reading is being checked: ${so.inSeconds} of '
                  '${s.requiredDuration.inSeconds} s before it is reported.';
      case MonitoringDisplay.hydraulicWarning:
        return 'Flow or pressure is unusual, but vibration does not confirm '
            'a leak. Advisory only: no incident is opened.';
      case MonitoringDisplay.vibrationAnomaly:
        return 'Vibration is above normal, but its source could not be '
            'located. Advisory only: no incident is opened.';
      case MonitoringDisplay.normal:
        return 'Readings are within normal limits.';
      case MonitoringDisplay.suspect:
        return 'Readings point to a possible leak between Sensor A and '
            'Sensor B. Check the pipe for dripping or damp spots.$sustained';
      case MonitoringDisplay.leakDetected:
        return 'A leak is likely between Sensor A and Sensor B. Inspect the '
            'pipe and close the valve if water is escaping.$sustained';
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
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(style.icon, color: style.color, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const DashboardEyebrow('Pipe condition'),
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
            const SizedBox(height: 10),
            Text(_description(s).trim(), style: AppText.body(context)),
            if (s.settling) ...[
              const SizedBox(height: 6),
              Text(
                'Settling after a restart or configuration change: readings '
                'are shown but not yet counted toward a sustained condition.',
                style: AppText.caption(context),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              [
                if (s.latestSeenAt != null)
                  'Updated ${Helpers.formatDateTime(s.latestSeenAt!)}',
                'Live device',
                if (c?.inactiveHours == true) 'Inactive hours',
              ].join(' · '),
              style: AppText.caption(context),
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
                    style: const TextStyle(fontSize: 13),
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
          Text(
            '•  ',
            style: AppText.secondary(context).copyWith(color: color ?? primary),
          ),
          Expanded(
            child: Text(
              text,
              style: AppText.secondary(
                context,
              ).copyWith(color: color ?? primary),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c.headline.isNotEmpty) ...[
          Text(c.headline, style: AppText.secondary(context)),
          const SizedBox(height: 8),
        ],
        for (final reason in c.reasons) line(reason),
        if (c.missingEvidence.isNotEmpty) ...[
          const SizedBox(height: 6),
          const DashboardEyebrow('Not evaluated'),
          const SizedBox(height: 2),
          for (final missing in c.missingEvidence)
            line(missing, color: secondary),
        ],
        if (c.diagnostics.isNotEmpty) ...[
          const SizedBox(height: 6),
          const DashboardEyebrow('Check'),
          const SizedBox(height: 2),
          for (final note in c.diagnostics)
            line(note, color: ThemeColors.getSuspect(context)),
        ],
        const SizedBox(height: 6),
        Text(
          'Provisional thresholds · ${c.algorithmVersion} · '
          '${c.configVersion} · ${c.policyVersion}. Rule ${c.outcome.rule}. '
          'This is an application classification, not an independently '
          'verified physical leak. TDOA correlation measures waveform '
          'similarity, not the probability of a leak.',
          style: AppText.caption(context, color: secondary),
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
    final label = incident.isLeakDetected ? 'Leak Detected' : 'Suspected Leak';
    return InkWell(
      onTap: onOpen == null ? null : () => onOpen!(incident),
      borderRadius: BorderRadius.circular(8),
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
                '$label since ${Helpers.formatDateTime(incident.triggeredAt)}. '
                'Only an administrator can close it.',
                style: AppText.secondary(
                  context,
                ).copyWith(color: ThemeColors.getTextPrimary(context)),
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
