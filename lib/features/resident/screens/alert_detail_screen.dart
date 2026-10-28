import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/report_generator.dart';
import '../../../models/leak_alert.dart';
import '../../../services/alert_repository.dart';
import '../../../services/alert_service.dart';
import '../../auth/auth_service.dart';

class AlertDetailScreen extends StatefulWidget {
  final LeakAlert alert;

  const AlertDetailScreen({super.key, required this.alert});

  @override
  State<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends State<AlertDetailScreen> {
  late LeakAlert _alert = widget.alert;
  bool _isResolving = false;
  bool _unavailable = false;
  StreamSubscription<LeakAlert?>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant AlertDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.alert, widget.alert)) return;
    // A newer copy of the record, or a different record: show it now.
    _alert = widget.alert;
    if (oldWidget.alert.key != widget.alert.key) {
      _unavailable = false;
      _subscription?.cancel();
      _subscribe();
    }
  }

  void _subscribe() {
    _subscription = AlertRepository.instance
        .watchOne(widget.alert)
        .listen(
          (alert) {
            if (!mounted) return;
            setState(() {
              _unavailable = alert == null;
              if (alert != null) _alert = alert;
            });
          },
          onError: (Object error) {
            if (mounted) setState(() => _unavailable = true);
          },
        );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _resolve() async {
    setState(() => _isResolving = true);
    try {
      await AlertRepository.instance.resolve(_alert);
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, 'Marked as resolved.');
    } on AlertException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _isResolving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final alert = _alert;
    final color = ThemeColors.getStatusColor(context, alert.severity);
    final user = AuthService.instance.currentUser;
    final isAdmin = user?.isAdmin == true && user?.isApproved == true;
    final evidence = alert.evidence;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          alert.isDeviceIncident ? 'Incident Details' : 'Alert Details',
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_unavailable)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'The latest details could not be loaded. Showing the previously loaded record.',
                  ),
                ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          alert.isLeakDetected
                              ? Icons.error_outline
                              : Icons.warning_amber_outlined,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            alert.isLeakDetected
                                ? 'Leak Detected'
                                : 'Suspect Condition',
                            style: TextStyle(
                              color: color,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      alert.segmentLabel,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      alert.originLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: alert.isSimulated
                            ? FontWeight.w700
                            : FontWeight.normal,
                        color: ThemeColors.getTextSecondary(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _DetailRow(
                icon: Icons.schedule,
                label: 'Timestamp of Detection',
                value: Helpers.formatDateTime(alert.triggeredAt),
              ),
              if (alert.escalatedAt != null)
                _DetailRow(
                  icon: Icons.trending_up_rounded,
                  label: 'Escalated to Leak Detected',
                  value: Helpers.formatDateTime(alert.escalatedAt!),
                ),
              if (alert.lastObservedAt != null)
                _DetailRow(
                  icon: Icons.update_rounded,
                  label: 'Last Observed',
                  value:
                      '${Helpers.formatDateTime(alert.lastObservedAt!)}'
                      '${alert.recurrenceCount > 0 ? ' · returned ${alert.recurrenceCount}× after recovery' : ''}',
                ),
              _DetailRow(
                icon: Icons.linear_scale_rounded,
                label: 'Monitored Segment',
                value: alert.segmentDescription,
              ),
              _DetailRow(
                icon: Icons.my_location,
                label: 'Localization (TDOA)',
                value: alert.localizationDescription,
              ),
              if (alert.tdoaLagMs != null)
                _DetailRow(
                  icon: Icons.timelapse,
                  label: 'TDOA Lag',
                  value: '${alert.tdoaLagMs!.toStringAsFixed(2)} ms',
                ),
              _DetailRow(
                icon: Icons.info_outline,
                label: 'Explanation',
                value: alert.explanation.isEmpty
                    ? 'Not recorded'
                    : alert.explanation,
              ),
              _DetailRow(
                icon: Icons.sensors_rounded,
                label: alert.isDeviceIncident
                    ? 'Readings at detection (interval averages)'
                    : 'Readings at detection',
                value: ReportGenerator.readingsText(alert.readings),
              ),
              if (evidence != null) ...[
                _DetailRow(
                  icon: Icons.fact_check_outlined,
                  label: 'Evidence',
                  value: evidence.reasons.join('\n'),
                ),
                if (evidence.missingEvidence.isNotEmpty)
                  _DetailRow(
                    icon: Icons.do_not_disturb_on_outlined,
                    label: 'Not Evaluated',
                    value: evidence.missingEvidence.join('\n'),
                  ),
                if (evidence.diagnostics.isNotEmpty)
                  _DetailRow(
                    icon: Icons.build_outlined,
                    label: 'Check',
                    value: evidence.diagnostics.join('\n'),
                  ),
                _DetailRow(
                  icon: Icons.tune_rounded,
                  label: 'Classifier',
                  value:
                      '${evidence.algorithmVersion} · ${evidence.configVersion}'
                      '${evidence.inactiveHours ? ' · inactive hours' : ''}. '
                      'Provisional thresholds; an application classification, '
                      'not an independently verified leak.',
                ),
              ],
              _DetailRow(
                icon: Icons.checklist_outlined,
                label: 'Suggested Action',
                value: alert.suggestedAction.isEmpty
                    ? 'Not recorded'
                    : alert.suggestedAction,
              ),
              _DetailRow(
                icon: Icons.flag_outlined,
                label: 'Status',
                value: alert.isActive ? 'Active' : 'Resolved',
              ),
              if (alert.resolvedAt != null)
                _DetailRow(
                  icon: Icons.check_circle_outline,
                  label: 'Resolved At',
                  value: Helpers.formatDateTime(alert.resolvedAt!),
                ),
              const SizedBox(height: 12),
              if (isAdmin && alert.isActive && !_unavailable)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isResolving ? null : _resolve,
                    icon: const Icon(Icons.check),
                    label: Text(
                      _isResolving ? 'Resolving...' : 'Mark as Resolved',
                    ),
                  ),
                )
              else if (!isAdmin && alert.isActive)
                Text(
                  alert.isDeviceIncident
                      ? 'Only an administrator can resolve incidents. This '
                            'incident was recorded on this device and is not '
                            'shared with other devices.'
                      : 'Only an administrator can resolve alerts.',
                  style: TextStyle(
                    fontSize: 12,
                    color: ThemeColors.getTextSecondary(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: ThemeColors.getTextTertiary(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: ThemeColors.getTextTertiary(context),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 2),
                Text(value, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
