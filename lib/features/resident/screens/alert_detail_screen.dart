import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/report_generator.dart';
import '../../../models/leak_alert.dart';
import '../../../services/alert_repository.dart';
import '../../../services/alert_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/dashboard_surface.dart';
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
      body: SizedBox.expand(
        child: AppPageLayout(
          header: AppHeaderBanner(
            leading: AppHeaderBackButton(
              onPressed: () => Navigator.maybePop(context),
            ),
            title: alert.isDeviceIncident
                ? 'Incident details'
                : 'Alert details',
            subtitle: 'Detected ${Helpers.formatDateTime(alert.triggeredAt)}',
          ),
          child: AppContentCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_unavailable)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.cloud_off_outlined,
                          size: 18,
                          color: ThemeColors.getTextSecondary(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'The latest details could not be loaded. '
                            'Showing the last loaded record.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: ThemeColors.getTextSecondary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                DashboardSurface(
                  color: ThemeColors.getStatusBackground(
                    context,
                    alert.severity,
                  ),
                  borderColor: color.withValues(alpha: 0.35),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            alert.isLeakDetected
                                ? Icons.error_outline_rounded
                                : Icons.warning_amber_rounded,
                            color: color,
                            size: 26,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              alert.isLeakDetected
                                  ? 'Leak Detected'
                                  : 'Suspect',
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                color: color,
                                fontSize: 20,
                                height: 1.3,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        alert.segmentLabel,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.45,
                          fontWeight: FontWeight.w600,
                          color: ThemeColors.getTextPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${alert.originLabel} · '
                        '${alert.isActive ? 'Active' : 'Resolved'}',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          fontWeight: alert.isSimulated
                              ? FontWeight.w700
                              : FontWeight.normal,
                          color: ThemeColors.getTextSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Divider(height: 1, color: color.withValues(alpha: 0.25)),
                      const SizedBox(height: 14),
                      Text(
                        'What to do',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          fontWeight: FontWeight.w600,
                          color: ThemeColors.getTextSecondary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        alert.suggestedAction.isEmpty
                            ? 'No action was recorded. Inspect the pipe '
                                  'segment named above.'
                            : alert.suggestedAction,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: ThemeColors.getTextPrimary(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (isAdmin && alert.isActive && !_unavailable)
                  CustomButton(
                    label: 'Mark as resolved',
                    icon: Icons.check_rounded,
                    isLoading: _isResolving,
                    onPressed: _resolve,
                  )
                else if (!isAdmin && alert.isActive)
                  Text(
                    alert.isDeviceIncident
                        ? 'An administrator resolves incidents. This incident '
                              'was recorded on this device and is not shared '
                              'with other devices.'
                        : 'An administrator resolves alerts once the pipe '
                              'is checked.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: ThemeColors.getTextSecondary(context),
                    ),
                  ),
                const SizedBox(height: 24),
                const AppSectionHeader(title: 'When and where'),
                const SizedBox(height: 12),
                _DetailGroup(
                  children: [
                    _DetailRow(
                      icon: Icons.schedule_rounded,
                      label: 'Detected',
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
                        label: 'Last observed',
                        value:
                            '${Helpers.formatDateTime(alert.lastObservedAt!)}'
                            '${alert.recurrenceCount > 0 ? ' · returned ${alert.recurrenceCount}× after recovery' : ''}',
                      ),
                    if (alert.resolvedAt != null)
                      _DetailRow(
                        icon: Icons.check_circle_outline_rounded,
                        label: 'Resolved',
                        value: Helpers.formatDateTime(alert.resolvedAt!),
                      ),
                    _DetailRow(
                      icon: Icons.linear_scale_rounded,
                      label: 'Monitored segment',
                      value: alert.segmentLabel,
                    ),
                    _DetailRow(
                      icon: Icons.my_location_rounded,
                      label: 'Localization (TDOA)',
                      value: alert.localizationDescription,
                    ),
                    if (alert.tdoaLagMs != null)
                      _DetailRow(
                        icon: Icons.timelapse_rounded,
                        label: 'TDOA lag',
                        value: '${alert.tdoaLagMs!.toStringAsFixed(2)} ms',
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                const AppSectionHeader(title: 'Why it was flagged'),
                const SizedBox(height: 12),
                _DetailGroup(
                  children: [
                    _DetailRow(
                      icon: Icons.info_outline_rounded,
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
                          label: 'Not evaluated',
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
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailGroup extends StatelessWidget {
  const _DetailGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DashboardSurface(
    padding: 16,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Divider(height: 24, color: ThemeColors.getDividerColor(context)),
          children[i],
        ],
      ],
    ),
  );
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
    return MergeSemantics(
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
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: ThemeColors.getTextPrimary(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
