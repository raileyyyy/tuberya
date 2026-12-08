import 'package:flutter/material.dart';
import '../../core/theme/app_styles.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';
import 'dashboard_surface.dart';

class DashboardAlertList extends StatefulWidget {
  const DashboardAlertList({
    super.key,
    required this.alerts,
    required this.onOpen,
    this.loading = false,
    this.error = false,
    this.serverUnavailable = false,
    this.onViewAll,
  });
  final List<LeakAlert> alerts;
  final ValueChanged<LeakAlert> onOpen;
  final VoidCallback? onViewAll;
  final bool loading, error, serverUnavailable;
  @override
  State<DashboardAlertList> createState() => _DashboardAlertListState();
}

class _DashboardAlertListState extends State<DashboardAlertList> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    final alerts = List<LeakAlert>.of(widget.alerts)
      ..sort((a, b) {
        final severity = (b.isLeakDetected ? 1 : 0).compareTo(
          a.isLeakDetected ? 1 : 0,
        );
        return severity != 0
            ? severity
            : b.triggeredAt.compareTo(a.triggeredAt);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DashboardSectionTitle(
          alerts.isEmpty && !widget.error && !widget.loading
              ? 'Alerts'
              : 'Needs attention',
          action: widget.onViewAll == null
              ? null
              : TextButton(
                  onPressed: widget.onViewAll,
                  child: const Text('All alerts'),
                ),
        ),
        const SizedBox(height: 10),
        if (widget.error)
          const DashboardMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Alerts unavailable',
            message: 'The alert list could not be loaded. Try again later.',
          )
        else if (widget.loading)
          const DashboardMessage(
            icon: Icons.hourglass_empty_rounded,
            title: 'Loading alerts',
            message: 'Checking for open incidents.',
          )
        else if (alerts.isEmpty)
          DashboardMessage(
            icon: Icons.notifications_none_rounded,
            title: 'No open incidents recorded',
            message: widget.serverUnavailable
                ? 'Shared alerts could not be loaded, so only incidents from '
                      'this phone are shown. See the pipe condition above for '
                      'current readings.'
                : 'This does not by itself mean the pipe is normal. See the '
                      'pipe condition above for current readings.',
          )
        else ...[
          if (widget.serverUnavailable)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Shared alerts could not be loaded; showing incidents from '
                'this phone.',
                style: AppText.caption(context),
              ),
            ),
          for (final alert in alerts.take(_expanded ? alerts.length : 2))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _AlertTile(
                alert: alert,
                prominent: alert == alerts.first,
                onTap: () => widget.onOpen(alert),
              ),
            ),
          if (widget.onViewAll == null && alerts.length > 2)
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(
                _expanded ? 'Show fewer' : 'Show all ${alerts.length} alerts',
              ),
            ),
        ],
      ],
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({
    required this.alert,
    required this.onTap,
    required this.prominent,
  });
  final LeakAlert alert;
  final VoidCallback onTap;
  final bool prominent;
  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, alert.severity);
    return Material(
      color: prominent
          ? ThemeColors.getStatusBackground(context, alert.severity)
          : ThemeColors.getCardBackground(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: prominent
              ? color.withValues(alpha: 0.3)
              : ThemeColors.getBorderColor(context),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                alert.isLeakDetected
                    ? Icons.error_outline_rounded
                    : Icons.warning_amber_rounded,
                size: 22,
                color: color,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      alert.isLeakDetected ? 'Leak Detected' : 'Suspected Leak',
                      style: AppText.cardTitle(context),
                    ),
                    const SizedBox(height: 2),
                    Text(alert.segmentLabel, style: AppText.secondary(context)),
                    Text(
                      Helpers.formatDateTime(alert.triggeredAt),
                      style: AppText.caption(context),
                    ),
                    if (prominent) ...[
                      const SizedBox(height: 10),
                      Text(alert.suggestedAction, style: AppText.body(context)),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'View details',
                            style: AppText.label(context, color: color)
                                .copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: color,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (!prominent) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: ThemeColors.getTextTertiary(context),
                  size: 20,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
