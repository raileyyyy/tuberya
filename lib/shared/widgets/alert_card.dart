import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';
import 'monitoring_status_card.dart';

class AlertCard extends StatelessWidget {
  final LeakAlert alert;
  final VoidCallback? onTap;

  const AlertCard({super.key, required this.alert, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, alert.severity);

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 44,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(alert.segmentLabel, style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                      alert.explanation,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${Helpers.getRelativeTime(alert.triggeredAt)} · ${sourceBadge(alert)}',
                      style: TextStyle(color: ThemeColors.getTextTertiary(context), fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (alert.isActive)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                  child: Text('Active', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
