import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/sensor_thresholds.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../models/leak_alert.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/alert_preview_card.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/auth_content_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/resident_header_banner.dart';
import '../../../shared/widgets/sensor_metric_card.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/auth_service.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = MockDataService.instance;
    final user = AuthService.instance.currentUser;
    final householdId = user?.householdId ?? MockDataService.defaultHouseholdId;
    final themeProvider = context.watch<ThemeProvider>();
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kResidentHeaderContentHeight - kResidentCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
            ResidentHeaderBanner(
              title: 'TuBerya',
              subtitle: 'Real-time monitoring',
              actions: [
                _HeaderIconButton(
                  onPressed: themeProvider.toggleTheme,
                  tooltip: themeProvider.isDarkMode ? 'Light Mode' : 'Dark Mode',
                  icon: themeProvider.isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                ),
                _HeaderIconButton(
                  onPressed: () => Navigator.pushNamed(context, AppRoutes.settings),
                  tooltip: 'Settings',
                  icon: Icons.settings_outlined,
                ),
              ],
            ),
            Positioned(
              top: cardTop,
              left: 0,
              right: 0,
              bottom: 0,
              child: AuthContentCard(
                child: StreamBuilder<PipeSegment?>(
                  stream: data.watchPipeSegment(MockDataService.defaultSegmentId),
                  initialData: data.currentSegment(MockDataService.defaultSegmentId),
                  builder: (context, segmentSnapshot) {
                    final segment = segmentSnapshot.data;

                    return StreamBuilder<List<SensorNode>>(
                      stream: data.watchSensorNodes(householdId),
                      initialData: data.currentSensorNodes(householdId),
                      builder: (context, sensorSnapshot) {
                        final sensors = sensorSnapshot.data ?? const <SensorNode>[];

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppSectionHeader(title: 'System Status'),
                            const SizedBox(height: 12),
                            _StatusRow(segment: segment),
                            const SizedBox(height: 26),
                            AppSectionHeader(
                              title: 'Live Sensor Data',
                              trailing: TextButton.icon(
                                onPressed: () => Navigator.pushNamed(context, AppRoutes.sensorConnections),
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 0),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.sensors_rounded, size: 16),
                                label: const Text('Manage', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              ),
                            ),
                            const SizedBox(height: 12),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final flowCard = SensorMetricCard(
                                  icon: Icons.water_drop_rounded,
                                  label: 'Flow Rate',
                                  value: _readingValue(sensors, SensorNode.typeFlow),
                                  unit: 'L/min',
                                  color: ThemeColors.getFlowColor(context),
                                );
                                final pressureCard = SensorMetricCard(
                                  icon: Icons.speed_rounded,
                                  label: 'Pressure',
                                  value: _readingValue(sensors, SensorNode.typePressure),
                                  unit: 'PSI',
                                  color: ThemeColors.getPressureColor(context),
                                );

                                if (constraints.maxWidth < 420) {
                                  return Column(children: [flowCard, const SizedBox(height: 14), pressureCard]);
                                }

                                return Row(
                                  children: [
                                    Expanded(child: flowCard),
                                    const SizedBox(width: 14),
                                    Expanded(child: pressureCard),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 14),
                            SensorMetricCard(
                              icon: Icons.graphic_eq_rounded,
                              label: 'Vibration Intensity',
                              value: _readingValue(sensors, SensorNode.typeVibration),
                              unit: 'Hz',
                              color: ThemeColors.getVibrationColor(context),
                            ),
                            const SizedBox(height: 26),
                            AppSectionHeader(
                              title: 'Recent Alerts',
                              trailing: TextButton(
                                onPressed: () => ResidentShell.switchTab(context, 1),
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 0),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text('View All', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              ),
                            ),
                            const SizedBox(height: 12),
                            StreamBuilder<List<LeakAlert>>(
                              stream: data.watchAlerts(status: LeakAlert.statusActive),
                              builder: (context, alertSnapshot) {
                                final alerts = (alertSnapshot.data ?? const <LeakAlert>[]).take(2).toList();

                                if (alerts.isEmpty) {
                                  return const EmptyState(
                                    icon: Icons.check_circle_outline,
                                    message: 'No active alerts. Your pipeline is currently normal.',
                                  );
                                }

                                return Column(
                                  children: [
                                    for (final alert in alerts)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 10),
                                        child: AlertPreviewCard(
                                          alert: alert,
                                          onTap: () => Navigator.pushNamed(context, AppRoutes.alertDetail, arguments: alert),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _readingValue(List<SensorNode> sensors, String type) {
    for (final sensor in sensors) {
      if (sensor.type == type) {
        return sensor.lastValue.toStringAsFixed(1);
      }
    }
    return '--';
  }
}

/// A compact 32x32 icon button for [ResidentHeaderBanner]'s action row —
/// smaller than Material's default 48x48 [IconButton] tap target so four
/// icons fit the header row at the height [kResidentHeaderContentHeight]
/// assumes.
class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _HeaderIconButton({required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, color: Colors.white, size: 20),
      iconSize: 20,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      visualDensity: VisualDensity.compact,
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
