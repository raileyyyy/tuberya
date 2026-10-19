import '../../../core/theme/theme_colors.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/theme_provider.dart';
import '../../../models/leak_alert.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/alert_preview_card.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/live_sensor_cards.dart';
import '../../../shared/widgets/segment_status_row.dart';
import '../../auth/auth_service.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = MockDataService.instance;
    final user = AuthService.instance.currentUser;
    final householdId = user?.householdId ?? MockDataService.defaultHouseholdId;
    final themeProvider = context.watch<ThemeProvider>();

    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          title: 'TuBerya',
          subtitle: 'Real-time monitoring',
          actions: [
            AppHeaderIconButton(
              onPressed: themeProvider.toggleTheme,
              tooltip: themeProvider.isDarkMode ? 'Light Mode' : 'Dark Mode',
              icon: themeProvider.isDarkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
            AppHeaderIconButton(
              onPressed: () => Navigator.pushNamed(context, AppRoutes.settings),
              tooltip: 'Settings',
              icon: Icons.settings_outlined,
            ),
          ],
        ),
        child: AppContentCard(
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
                      SegmentStatusRow(segment: segment),
                      if (sensors
                              .where((sensor) => !sensor.isSimulated)
                              .isNotEmpty &&
                          sensors
                              .where((sensor) => !sensor.isSimulated)
                              .every((sensor) => !sensor.isOnline)) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Sensors are offline. Status may be out of date.',
                          style: TextStyle(
                            color: ThemeColors.getTextSecondary(context),
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ],
                      const SizedBox(height: 26),
                      AppSectionHeader(
                        title: 'Live Sensor Data',
                        trailing: TextButton.icon(
                          onPressed: () => Navigator.pushNamed(
                            context,
                            AppRoutes.sensorConnections,
                          ),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 0),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(Icons.sensors_rounded, size: 16),
                          label: const Text(
                            'Manage',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      LiveSensorCards(sensors: sensors),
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
                          child: const Text(
                            'View All',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      StreamBuilder<List<LeakAlert>>(
                        stream: data.watchAlerts(
                          status: LeakAlert.statusActive,
                        ),
                        builder: (context, alertSnapshot) {
                          final alerts =
                              (alertSnapshot.data ?? const <LeakAlert>[])
                                  .take(2)
                                  .toList();

                          if (alerts.isEmpty) {
                            return const EmptyState(
                              icon: Icons.check_circle_outline,
                              message: 'No active alerts to display.',
                            );
                          }

                          return Column(
                            children: [
                              for (final alert in alerts)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: AlertPreviewCard(
                                    alert: alert,
                                    onTap: () => Navigator.pushNamed(
                                      context,
                                      AppRoutes.alertDetail,
                                      arguments: alert,
                                    ),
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
    );
  }
}
