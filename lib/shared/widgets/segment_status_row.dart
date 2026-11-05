import 'package:flutter/material.dart';
import '../../core/constants/sensor_thresholds.dart';
import '../../core/theme/theme_colors.dart';
import '../../models/pipe_segment.dart';
import 'status_pill.dart';

class SegmentStatusRow extends StatelessWidget {
  const SegmentStatusRow({super.key, required this.segment});
  final PipeSegment? segment;
  @override
  Widget build(BuildContext context) {
    final status = segment?.currentStatus;
    final known =
        status == SensorThresholds.statusNormal ||
        status == SensorThresholds.statusSuspect ||
        status == SensorThresholds.statusWarning ||
        status == SensorThresholds.statusLeakDetected;
    final color = known
        ? ThemeColors.getStatusColor(context, status!)
        : ThemeColors.getTextSecondary(context);
    final label = !known
        ? 'Unavailable'
        : status == SensorThresholds.statusLeakDetected
        ? 'Leak Detected'
        : status == SensorThresholds.statusSuspect
        ? 'Suspected Leak'
        : status == SensorThresholds.statusWarning
        ? 'Warning'
        : 'Normal';
    return Align(
      alignment: Alignment.centerLeft,
      child: StatusPill(
        label: label,
        color: color,
        backgroundColor: color.withValues(alpha: 0.12),
        icon: !known
            ? Icons.help_outline_rounded
            : status == SensorThresholds.statusNormal
            ? Icons.check_circle_outline_rounded
            : Icons.warning_amber_rounded,
      ),
    );
  }
}
