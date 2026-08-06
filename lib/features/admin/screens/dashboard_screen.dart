import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../models/leak_alert.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/segment_status_banner.dart';
import '../widgets/system_stat_card.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = MockDataService.instance;
    const householdId = MockDataService.defaultHouseholdId;
    final themeProvider = context.watch<ThemeProvider>();
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          AppHeaderBanner(
            title: 'System Overview',
            subtitle: 'Admin monitoring',
            actions: [
              AppHeaderIconButton(
                onPressed: themeProvider.toggleTheme,
                tooltip: themeProvider.isDarkMode ? 'Light Mode' : 'Dark Mode',
                icon: themeProvider.isDarkMode ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              ),
              AppHeaderIconButton(
                onPressed: () => Navigator.pushNamed(context, AppRoutes.adminSettings),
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
                      final onlineCount = sensors.where((s) => s.isOnline).length;

                      return StreamBuilder<List<LeakAlert>>(
                        stream: data.watchAlerts(status: LeakAlert.statusActive),
                        builder: (context, alertSnapshot) {
                          final activeAlerts = alertSnapshot.data ?? const <LeakAlert>[];

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const AppSectionHeader(
                                title: 'Green Peak Heights',
                                subtitle: 'Household-wide pipeline status',
                              ),
                              const SizedBox(height: 20),
                              if (segment != null) SegmentStatusBanner(segment: segment),
                              const SizedBox(height: 20),
                              Row(
                                children: [
                                  Expanded(
                                    child: SystemStatCard(
                                      icon: Icons.sensors,
                                      label: 'Sensors Online',
                                      value: '$onlineCount/${sensors.length}',
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: SystemStatCard(
                                      icon: Icons.notifications_active_outlined,
                                      label: 'Active Alerts',
                                      value: '${activeAlerts.length}',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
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
}