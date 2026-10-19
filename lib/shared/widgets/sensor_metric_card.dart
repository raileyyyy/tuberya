import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';

class SensorMetricCard extends StatelessWidget {
  const SensorMetricCard({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
    this.isSimulated = false,
    this.isOffline = false,
  });
  final IconData icon;
  final String label, value, unit;
  final Color color;
  final bool isSimulated, isOffline;
  @override
  Widget build(BuildContext context) {
    final accent = ThemeColors.getPrimary(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const Spacer(),
              if (isSimulated || isOffline)
                Flexible(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      isSimulated ? 'Sample' : 'Offline',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.4,
                        color: ThemeColors.getTextTertiary(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            label,
            style: TextStyle(
              color: ThemeColors.getTextSecondary(context),
              fontSize: 13,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 4,
            children: [
              Text(
                isOffline ? '—' : value,
                style: TextStyle(
                  fontSize: 28,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.8,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: ThemeColors.getTextPrimary(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  unit,
                  style: TextStyle(
                    color: ThemeColors.getTextTertiary(context),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
