import 'package:flutter/material.dart';

import '../../core/constants/sensor_thresholds.dart';
import '../../core/theme/theme_colors.dart';
import '../../models/pipe_segment.dart';
import 'status_pill.dart';

/// The status pill + refresh affordance shown at the top of both the
/// resident and admin dashboards.
class SegmentStatusRow extends StatelessWidget {
  final PipeSegment? segment;

  const SegmentStatusRow({super.key, required this.segment});

  @override
  Widget build(BuildContext context) {
    final status = segment?.currentStatus ?? SensorThresholds.statusNormal;
    final color = ThemeColors.getStatusColor(context, status);
    final background = ThemeColors.getStatusBackground(context, status);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        StatusPill(label: _statusLabel(status), color: color, backgroundColor: background, icon: Icons.circle),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: ThemeColors.getCardBackground(context),
            shape: BoxShape.circle,
            border: Border.all(color: ThemeColors.getBorderColor(context)),
          ),
          child: Icon(Icons.refresh_rounded, color: ThemeColors.getTextSecondary(context), size: 18),
        ),
      ],
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case SensorThresholds.statusLeakDetected:
        return 'Leak Detected';
      case SensorThresholds.statusSuspect:
        return 'Suspect';
      default:
        return 'Normal';
    }
  }
}
