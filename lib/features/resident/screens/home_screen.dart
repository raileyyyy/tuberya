import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/leak_alert.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_scaffold.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/segment_status_banner.dart';
import '../../../shared/widgets/sensor_reading_card.dart';
import '../../../shared/widgets/status_pill.dart';
import '../../auth/auth_service.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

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
                          AppSectionHeader(
                            title: Helpers.getGreeting(),
                            subtitle: Helpers.formatDateTime(DateTime.now()),
                            trailing: StatusPill(
                              label: 'Live',
                              color: ThemeColors.getNormal(context),
                              backgroundColor: ThemeColors.getNormalBackground(context),
                              icon: Icons.sensors,
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (segment != null) SegmentStatusBanner(segment: segment),
                          if (activeAlerts.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            _ActiveAlertBanner(count: activeAlerts.length),
                          ],
                          const SizedBox(height: 24),
                          Text('Live Sensor Readings', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 12),
                          ...sensors.map((sensor) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: SensorReadingCard(sensor: sensor),
                              )),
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

class _ActiveAlertBanner extends StatelessWidget {
  final int count;

  const _ActiveAlertBanner({required this.count});

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getLeakDetected(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: ThemeColors.getLeakBackground(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.notifications_active, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$count active ${count == 1 ? 'alert needs' : 'alerts need'} your attention',
              style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
