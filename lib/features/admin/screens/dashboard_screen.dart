import 'package:flutter/material.dart';
import '../../../models/leak_alert.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/admin_scaffold.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/segment_status_banner.dart';
import '../widgets/system_stat_card.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = MockDataService.instance;
    const householdId = MockDataService.defaultHouseholdId;

    return AdminScaffold(
      title: 'System Overview',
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
              final onlineCount = sensors.where((s) => s.isOnline).length;

              return StreamBuilder<List<LeakAlert>>(
                stream: data.watchAlerts(status: LeakAlert.statusActive),
                builder: (context, alertSnapshot) {
                  final activeAlerts = alertSnapshot.data ?? const <LeakAlert>[];

                  return SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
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
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
