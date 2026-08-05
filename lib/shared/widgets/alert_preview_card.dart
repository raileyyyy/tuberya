import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';

/// Compact, severity-tinted alert summary used in the resident Dashboard's
/// Recent Alerts section. Distinct from [AlertCard] — that widget is the
/// neutral-background list item used on the Active Alerts / Alert History
/// screens; this one tints its whole background per severity, matching the
/// Dashboard Figma.
class AlertPreviewCard extends StatelessWidget {
  final LeakAlert alert;
  final VoidCallback? onTap;

  const AlertPreviewCard({super.key, required this.alert, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, alert.severity);
    final background = ThemeColors.getStatusBackground(context, alert.severity);
    final icon = alert.isLeakDetected ? Icons.error_outline_rounded : Icons.warning_amber_rounded;
    final title = alert.isLeakDetected ? 'Leak Detected' : 'Unusual Activity';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  Helpers.formatTime(alert.triggeredAt),
                  style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              alert.segmentLabel,
              style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 12),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              alert.explanation,
              style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 12),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
