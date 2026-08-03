import 'package:flutter/material.dart';

import '../../../core/constants/sensor_thresholds.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_scaffold.dart';
import '../../auth/auth_service.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const List<_AlertItem> _alerts = [
    _AlertItem(
      severity: SensorThresholds.statusSuspect,
      title: 'Unusual Activity',
      time: '20:59',
      location: 'Between Sensor A and Sensor B',
      detail: 'Check pipe joint near kitchen',
    ),
    _AlertItem(
      severity: SensorThresholds.statusLeakDetected,
      title: 'Leak Detected',
      time: '22:59',
      location: 'Main water line - Sensor C',
      detail: 'Inspect connection at bathroom',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final data = MockDataService.instance;
    final user = AuthService.instance.currentUser;
    final householdId = user?.householdId ?? MockDataService.defaultHouseholdId;

    return ResidentScaffold(
      title: 'Dashboard',
      currentIndex: 0,
      body: StreamBuilder<PipeSegment?>(
        stream: data.watchPipeSegment(MockDataService.defaultSegmentId),
        initialData: data.currentSegment(MockDataService.defaultSegmentId),
        builder: (context, segmentSnapshot) {
          final segment = segmentSnapshot.data;

          return StreamBuilder<List<SensorNode>>(
            stream: data.watchSensorNodes(householdId),
            initialData: data.currentSensorNodes(householdId),
            builder: (context, sensorSnapshot) {
              final sensors = sensorSnapshot.data ?? const <SensorNode>[];

              return SafeArea(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Header(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'System Status',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _StatusRow(segment: segment),
                            const SizedBox(height: 26),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Live Sensor Data',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () => Navigator.pushNamed(
                                    context,
                                    AppRoutes.sensorConnections,
                                  ),
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(0, 0),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.sensors_rounded, color: Colors.white, size: 16),
                                  label: const Text(
                                    'Manage',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isCompact = constraints.maxWidth < 420;

                                if (isCompact) {
                                  return Column(
                                    children: [
                                      _SensorCard(
                                        icon: Icons.water_drop_rounded,
                                        label: 'Flow Rate',
                                        value: _readingFor(sensors, SensorNode.typeFlow),
                                        unit: 'L/min',
                                      ),
                                      const SizedBox(height: 14),
                                      _SensorCard(
                                        icon: Icons.speed_rounded,
                                        label: 'Pressure',
                                        value: _readingFor(sensors, SensorNode.typePressure),
                                        unit: 'PSI',
                                      ),
                                    ],
                                  );
                                }

                                return Row(
                                  children: [
                                    Expanded(
                                      child: _SensorCard(
                                        icon: Icons.water_drop_rounded,
                                        label: 'Flow Rate',
                                        value: _readingFor(sensors, SensorNode.typeFlow),
                                        unit: 'L/min',
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: _SensorCard(
                                        icon: Icons.speed_rounded,
                                        label: 'Pressure',
                                        value: _readingFor(sensors, SensorNode.typePressure),
                                        unit: 'PSI',
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 14),
                            _SensorCard(
                              icon: Icons.graphic_eq_rounded,
                              label: 'Vibration Intensity',
                              value: _readingFor(sensors, SensorNode.typeVibration),
                              unit: 'Hz',
                            ),
                            const SizedBox(height: 26),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Recent Alerts',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {},
                                  style: TextButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(0, 0),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'View All',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ..._alerts.map(
                              (a) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _AlertCard(alert: a),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  static String _readingFor(List<SensorNode> sensors, String type) {
    for (final sensor in sensors) {
      if (sensor.type == type) {
        return Helpers.formatReading(sensor.lastValue, sensor.unit);
      }
    }
    return '--';
  }
}

class _AlertItem {
  final String severity;
  final String title;
  final String time;
  final String location;
  final String detail;

  const _AlertItem({
    required this.severity,
    required this.title,
    required this.time,
    required this.location,
    required this.detail,
  });
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 56, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TuBerya',
            style: TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Real-time monitoring',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  final PipeSegment? segment;

  const _StatusRow({required this.segment});

  @override
  Widget build(BuildContext context) {
    final status = segment?.currentStatus ?? SensorThresholds.statusNormal;
    final color = ThemeColors.getStatusColor(context, status);
    final background = ThemeColors.getStatusBackground(context, status);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_circle_outline_rounded, color: color, size: 16),
              const SizedBox(width: 6),
              Text(
                _statusLabel(status),
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: ThemeColors.getCardBackground(context),
            shape: BoxShape.circle,
            border: Border.all(color: ThemeColors.getBorderColor(context)),
          ),
          child: const Icon(
            Icons.refresh_rounded,
            color: Colors.white70,
            size: 18,
          ),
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

class _SensorCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String unit;

  const _SensorCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) {
    final accent = ThemeColors.getPrimary(context);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  'Updated just now',
                  style: TextStyle(
                    color: ThemeColors.getTextTertiary(context),
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Text(
            '$value $unit',
            style: TextStyle(
              color: accent,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _AlertCard extends StatelessWidget {
  final _AlertItem alert;

  const _AlertCard({required this.alert});

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, alert.severity);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 44,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  alert.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ThemeColors.getTextSecondary(context),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${alert.time} · ${alert.location}',
                  style: TextStyle(
                    color: ThemeColors.getTextTertiary(context),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              alert.severity == SensorThresholds.statusLeakDetected ? 'Danger' : 'Warning',
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
