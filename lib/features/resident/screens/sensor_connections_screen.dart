import 'package:flutter/material.dart';

import '../../../core/monitoring/monitoring_engine.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/sensor_node.dart';
import '../../../services/monitoring_service.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/device_wifi_card.dart';

class SensorConnectionsScreen extends StatelessWidget {
  const SensorConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SizedBox.expand(
        child: AppPageLayout(
          header: AppHeaderBanner(
            leading: AppHeaderBackButton(
              onPressed: () => Navigator.pop(context),
            ),
            title: 'Sensors',
            subtitle: 'Status of the sensors on your pipe',
          ),
          child: AppContentCard(
            child: StreamBuilder<List<SensorNode>>(
              stream: MonitoringService.instance.watchSensorNodes(),
              initialData: MonitoringService.instance.sensorNodes(),
              builder: (context, snapshot) {
                final sensors = snapshot.data ?? const <SensorNode>[];

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StreamBuilder<MonitoringSnapshot>(
                      stream: MonitoringService.instance.watch(),
                      initialData: MonitoringService.instance.current,
                      builder: (context, monitoring) => DeviceWifiCard(
                        snapshot:
                            monitoring.data ??
                            MonitoringService.instance.current,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const AppSectionHeader(
                      title: 'Your sensors',
                      subtitle:
                          'Your installer adds and replaces sensors. Contact '
                          'them if one stays offline.',
                    ),
                    const SizedBox(height: 12),
                    if (sensors.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No sensors are registered to this household yet.',
                          style: TextStyle(
                            color: ThemeColors.getTextSecondary(context),
                          ),
                        ),
                      )
                    else
                      ...sensors.map(
                        (sensor) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _SensorConnectionCard(sensor: sensor),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SensorConnectionCard extends StatelessWidget {
  final SensorNode sensor;

  const _SensorConnectionCard({required this.sensor});

  Color _readingColor(BuildContext context) {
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
    final statusColor = sensor.isOnline
        ? ThemeColors.getNormal(context)
        : ThemeColors.getTextTertiary(context);
    final statusLabel = sensor.isOnline ? 'Online' : 'Offline';
    final readingColor = _readingColor(context);
    final history = MonitoringService.instance.recentValues(sensor.id);
    final live = sensor.hasValue && sensor.isOnline;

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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sensor.label,
                      style: TextStyle(
                        color: ThemeColors.getTextPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _typeLabel(sensor),
                      style: TextStyle(
                        color: ThemeColors.getTextSecondary(context),
                        fontSize: 13,
                      ),
                    ),
                    if (sensor.detail != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        sensor.detail!,
                        style: TextStyle(
                          color: ThemeColors.getTextTertiary(context),
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      'ID: ${sensor.id}',
                      style: TextStyle(
                        color: ThemeColors.getTextTertiary(context),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                live
                    ? Helpers.formatReading(sensor.lastValue!, sensor.unit)
                    : '— ${sensor.unit}',
                style: TextStyle(
                  color: readingColor,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: history.length < 2
                    ? Text(
                        live ? 'Collecting trend data…' : 'No recent readings',
                        style: TextStyle(
                          color: ThemeColors.getTextTertiary(context),
                          fontSize: 12,
                        ),
                      )
                    : _Sparkline(values: history, color: readingColor),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _typeLabel(SensorNode sensor) {
    switch (sensor.type) {
      case SensorNode.typeFlow:
        return sensor.position == SensorNode.positionOutlet
            ? 'G1 flow sensor (outlet, after segment)'
            : 'G1 flow sensor (inlet, before segment)';
      case SensorNode.typePressure:
        return 'Pressure sensor';
      case SensorNode.typeVibration:
        return sensor.position != null
            ? 'Vibration sensor (position ${sensor.position!.toUpperCase()})'
            : 'Vibration sensor';
      default:
        return 'Sensor';
    }
  }
}

/// Minimal trend line for a sensor's recent readings — no charting
/// dependency needed for a single-series sparkline.
class _Sparkline extends StatelessWidget {
  final List<double> values;
  final Color color;

  const _Sparkline({required this.values, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 32,
      child: CustomPaint(
        size: Size.infinite,
        painter: _SparklinePainter(values: values, color: color),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _SparklinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final minValue = values.reduce((a, b) => a < b ? a : b);
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final range = (maxValue - minValue).abs() < 0.0001
        ? 1.0
        : maxValue - minValue;
    final stepX = size.width / (values.length - 1);

    final line = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i * stepX;
      final y = size.height - ((values[i] - minValue) / range) * size.height;
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..color = color.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.color != color;
  }
}
