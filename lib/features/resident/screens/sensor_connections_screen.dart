import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/sensor_node.dart';
import '../../../services/mock_data_service.dart';
import '../../auth/auth_service.dart';

class SensorConnectionsScreen extends StatelessWidget {
  const SensorConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final householdId = user?.householdId ?? MockDataService.defaultHouseholdId;

    return Scaffold(
      body: Column(
        children: [
          _Header(),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(color: Theme.of(context).scaffoldBackgroundColor),
              child: SafeArea(
                top: false,
                child: StreamBuilder<List<SensorNode>>(
                  stream: MockDataService.instance.watchSensorNodes(householdId),
                  initialData: MockDataService.instance.currentSensorNodes(householdId),
                  builder: (context, snapshot) {
                    final sensors = snapshot.data ?? const <SensorNode>[];

                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Connected Sensors',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (sensors.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              child: Text(
                                'No sensors are registered to this household yet.',
                                style: TextStyle(color: ThemeColors.getTextSecondary(context)),
                              ),
                            )
                          else
                            ...sensors.map(
                              (sensor) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _SensorConnectionCard(sensor: sensor),
                              ),
                            ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                side: BorderSide(color: ThemeColors.getBorderColor(context)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: const Text(
                                'Back to Dashboard',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, topInset + 12, 20, 32),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [ThemeColors.getPrimary(context), ThemeColors.getPrimaryDark(context)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => Navigator.pop(context),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 22),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Sensors',
            style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'Manage connectivity and devices',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13),
          ),
        ],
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
    final statusColor = sensor.isOnline ? ThemeColors.getNormal(context) : ThemeColors.getTextTertiary(context);
    final readingColor = _readingColor(context);
    final history = MockDataService.instance.sensorHistory(sensor.id);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(18),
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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            sensor.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          sensor.isOnline ? Icons.check_circle_rounded : Icons.cancel_rounded,
                          color: statusColor,
                          size: 16,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _typeLabel(sensor),
                      style: TextStyle(color: ThemeColors.getTextSecondary(context), fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ID: ${sensor.id}',
                      style: TextStyle(color: ThemeColors.getTextTertiary(context), fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  sensor.isOnline ? 'online' : 'offline',
                  style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                Helpers.formatReading(sensor.lastValue, sensor.unit),
                style: TextStyle(color: readingColor, fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: history.length < 2
                    ? Text(
                        'Collecting trend data...',
                        style: TextStyle(color: ThemeColors.getTextTertiary(context), fontSize: 12),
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
        return 'Flow Sensor';
      case SensorNode.typePressure:
        return 'Pressure Sensor';
      case SensorNode.typeVibration:
        return sensor.position != null
            ? 'Vibration Sensor (Position ${sensor.position!.toUpperCase()})'
            : 'Vibration Sensor';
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
    final range = (maxValue - minValue).abs() < 0.0001 ? 1.0 : maxValue - minValue;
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
