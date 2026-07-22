import 'package:flutter/material.dart';
import '../../core/constants/sensor_thresholds.dart';
import '../../core/theme/theme_colors.dart';
import '../../models/pipe_segment.dart';

/// The color-coded Normal / Suspect / Leak Detected banner described in the
/// manuscript's Dashboard Module.
class SegmentStatusBanner extends StatelessWidget {
  final PipeSegment segment;

  const SegmentStatusBanner({super.key, required this.segment});

  ({IconData icon, String label, String description}) get _content {
    switch (segment.currentStatus) {
      case SensorThresholds.statusLeakDetected:
        return (
          icon: Icons.error_outline,
          label: 'Leak Detected',
          description: 'A confirmed leak was found between Sensor A and Sensor B.',
        );
      case SensorThresholds.statusSuspect:
        return (
          icon: Icons.warning_amber_outlined,
          label: 'Suspect Condition',
          description: 'Unusual readings detected — not yet confirmed as a leak.',
        );
      case SensorThresholds.statusNormal:
      default:
        return (
          icon: Icons.check_circle_outline,
          label: 'Normal',
          description: 'Flow, pressure, and vibration are all within normal range.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, segment.currentStatus);
    final background = ThemeColors.getStatusBackground(context, segment.currentStatus);
    final content = _content;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Icon(content.icon, color: color, size: 28),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  content.label,
                  style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(content.description, style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
