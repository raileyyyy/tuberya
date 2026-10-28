import 'package:flutter/material.dart';

import '../../core/theme/theme_colors.dart';
import '../../models/sensor_node.dart';
import 'sensor_metric_card.dart';

/// The "Live Sensor Data" tile grid, shared by the resident home screen and
/// the admin dashboard.
class LiveSensorCards extends StatelessWidget {
  static const double _stackBelowWidth = 260;

  final List<SensorNode> sensors;

  const LiveSensorCards({super.key, required this.sensors});

  @override
  Widget build(BuildContext context) {
    final flow =
        _find(SensorNode.typeFlow, position: SensorNode.positionInlet) ??
        _find(SensorNode.typeFlow);
    final pressure = _find(SensorNode.typePressure);
    final vibrationA = _find(SensorNode.typeVibration, position: 'a');
    final vibrationB = _find(SensorNode.typeVibration, position: 'b');

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < _stackBelowWidth ||
            MediaQuery.textScalerOf(context).scale(14) > 20;

        return Column(
          children: [
            _pair(
              stacked: stacked,
              first: _card(
                context,
                sensor: flow,
                icon: Icons.water_drop_outlined,
                label: 'Flow Rate',
                fallbackUnit: 'L/min',
                color: ThemeColors.getFlowColor(context),
              ),
              second: _card(
                context,
                sensor: pressure,
                icon: Icons.speed_outlined,
                label: 'Pressure',
                fallbackUnit: 'PSI',
                color: ThemeColors.getPressureColor(context),
              ),
            ),
            const SizedBox(height: 14),
            _pair(
              stacked: stacked,
              first: _card(
                context,
                sensor: vibrationA,
                icon: Icons.graphic_eq_rounded,
                label: 'Vibration A',
                fallbackUnit: 'm/s²',
                color: ThemeColors.getVibrationColor(context),
              ),
              second: _card(
                context,
                sensor: vibrationB,
                icon: Icons.graphic_eq_rounded,
                label: 'Vibration B',
                fallbackUnit: 'm/s²',
                color: ThemeColors.getVibrationColor(context),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _pair({
    required bool stacked,
    required Widget first,
    required Widget second,
  }) {
    if (stacked) {
      return Column(children: [first, const SizedBox(height: 14), second]);
    }
    return Row(
      children: [
        Expanded(child: first),
        const SizedBox(width: 14),
        Expanded(child: second),
      ],
    );
  }

  Widget _card(
    BuildContext context, {
    required SensorNode? sensor,
    required IconData icon,
    required String label,
    required String fallbackUnit,
    required Color color,
  }) {
    return SensorMetricCard(
      icon: icon,
      label: label,
      unit: sensor?.unit ?? fallbackUnit,
      value: sensor == null || !sensor.hasValue
          ? '--'
          : sensor.lastValue!.toStringAsFixed(1),
      color: color,
      isSimulated: sensor?.isSimulated ?? false,
      isOffline: sensor != null && !sensor.isOnline && !sensor.isSimulated,
    );
  }

  SensorNode? _find(String type, {String? position}) {
    for (final sensor in sensors) {
      if (sensor.type != type) continue;
      if (position != null && sensor.position != position) continue;
      return sensor;
    }
    return null;
  }
}
