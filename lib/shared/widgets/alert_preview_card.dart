import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/leak_alert.dart';

class AlertPreviewCard extends StatelessWidget {
  const AlertPreviewCard({super.key, required this.alert, this.onTap});
  final LeakAlert alert;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, alert.severity);
    return Material(
      color: ThemeColors.getStatusBackground(context, alert.severity),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color.withValues(alpha: 0.28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  alert.isLeakDetected
                      ? Icons.error_outline_rounded
                      : Icons.warning_amber_rounded,
                  color: color,
                  size: 20,
                ),
              ),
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
                        Text(
                          alert.isLeakDetected
                              ? 'Leak Detected'
                              : 'Unusual Activity',
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.5,
                            color: ThemeColors.getTextPrimary(context),
                          ),
                        ),
                        Text(
                          Helpers.formatTime(alert.triggeredAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: ThemeColors.getTextTertiary(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      alert.segmentLabel,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: ThemeColors.getTextSecondary(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      alert.explanation,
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
        ),
      ),
    );
  }
}
