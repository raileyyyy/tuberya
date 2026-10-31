import 'package:flutter/material.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/helpers.dart';
import '../../models/sensor_node.dart';

/// Displays a single sensor's latest reading — flow, pressure, or one of
/// the two vibration sensors used for TDOA.
class SensorReadingCard extends StatelessWidget {
  final SensorNode sensor;

  const SensorReadingCard({super.key, required this.sensor});

  IconData get _icon {
    switch (sensor.type) {
      case SensorNode.typeFlow:
        return Icons.water_drop_outlined;
      case SensorNode.typePressure:
        return Icons.speed_outlined;
      case SensorNode.typeVibration:
      default:
        return Icons.graphic_eq;
    }
  }

  String get _statusLine {
    if (sensor.isSimulated) return 'Simulated, not a measurement';
    if (!sensor.isOnline) return sensor.detail ?? 'Offline';
    return 'Updated ${Helpers.getRelativeTime(sensor.lastUpdated)}'
        '${sensor.detail == null ? '' : ' · ${sensor.detail}'}';
  }

  Color _color(BuildContext context) {
    switch (sensor.type) {
      case SensorNode.typeFlow:
        return ThemeColors.getFlowColor(context);
      case SensorNode.typePressure:
        return ThemeColors.getPressureColor(context);
      case SensorNode.typeVibration:
      default:
        return ThemeColors.getVibrationColor(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _color(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(_icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sensor.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _statusLine,
                    style: TextStyle(
                      color: ThemeColors.getTextTertiary(context),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              // Same rule as the dashboard: an offline sensor's last value is
              // not shown as if it were current.
              sensor.hasValue && (sensor.isOnline || sensor.isSimulated)
                  ? Helpers.formatReading(sensor.lastValue!, sensor.unit)
                  : '— ${sensor.unit}',
              style: TextStyle(
                color: color,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
