import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';
import 'dashboard_surface.dart';
import 'monitoring_status_card.dart';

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
                  child: const Text(
                    'All alerts',
                    style: TextStyle(fontSize: 12),
                  ),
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
            message: 'Checking the latest reported incidents.',
          )
        else if (alerts.isEmpty)
          DashboardMessage(
            icon: Icons.notifications_none_rounded,
            title: 'No open incidents recorded',
            message: widget.serverUnavailable
                ? 'Server alerts could not be loaded, so only incidents from '
                      'this device are checked. The monitoring condition above '
                      'shows what current readings say.'
                : 'This does not by itself mean the pipe is normal. The '
                      'monitoring condition above shows what current readings say.',
          )
        else ...[
          if (widget.serverUnavailable)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Server alerts could not be loaded; showing incidents from this device.',
                style: TextStyle(
                  fontSize: 11,
                  color: ThemeColors.getTextSecondary(context),
                ),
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
        borderRadius: BorderRadius.circular(18),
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
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          alert.isLeakDetected
                              ? 'Leak detected'
                              : 'Unusual activity',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: ThemeColors.getTextPrimary(context),
                          ),
                        ),
                        Text(
                          '${Helpers.formatTime(alert.triggeredAt)} · ${sourceBadge(alert)}',
                          style: TextStyle(
                            fontSize: 10,
                            color: ThemeColors.getTextSecondary(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      alert.segmentLabel,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: ThemeColors.getTextSecondary(context),
                      ),
                    ),
                    if (prominent) ...[
                      const SizedBox(height: 8),
                      Text(
                        alert.suggestedAction,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: ThemeColors.getTextPrimary(context),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'View details →',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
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
