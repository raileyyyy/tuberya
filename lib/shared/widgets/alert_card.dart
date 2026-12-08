import 'package:flutter/material.dart';
import '../../core/theme/app_styles.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';

class AlertCard extends StatelessWidget {
  final LeakAlert alert;
  final VoidCallback? onTap;

  const AlertCard({super.key, required this.alert, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, alert.severity);
    final status = alert.isActive ? 'Open' : 'Resolved';
    final statusColor = alert.isActive
        ? color
        : ThemeColors.getTextSecondary(context);

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.largeAll,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  alert.isLeakDetected
                      ? Icons.error_outline_rounded
                      : Icons.warning_amber_rounded,
                  size: 20,
                  color: color,
                ),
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
                    if (alert.explanation.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        alert.explanation,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(context),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      Helpers.getRelativeTime(alert.triggeredAt),
                      style: AppText.caption(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: AppRadius.smallAll,
                ),
                child: Text(
                  status,
                  style: AppText.label(
                    context,
                    color: statusColor,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
