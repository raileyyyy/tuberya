import 'package:flutter/material.dart';
import '../../../core/monitoring/monitoring_engine.dart';
import '../../../core/theme/theme_colors.dart';
import '../../auth/auth_service.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../services/monitoring_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/device_wifi_card.dart';
import '../../../shared/widgets/sensor_reading_card.dart';

/// Reached via the "Manage" button on the admin dashboard's Live Sensor
/// Data section, mirroring how the resident SensorConnectionsScreen is
/// pushed from the resident home screen rather than living in the tab bar.
class NodeManagementScreen extends StatelessWidget {
  const NodeManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = MonitoringService.instance;

    return Scaffold(
      body: SizedBox.expand(
        child: AppPageLayout(
          header: AppHeaderBanner(
            leading: AppHeaderBackButton(
              onPressed: () => Navigator.pop(context),
            ),
            title: 'Sensor nodes',
            subtitle: 'Which sensor fills each role on the segment',
          ),
          child: AppContentCard(
            child: StreamBuilder<List<SensorNode>>(
              stream: data.watchSensorNodes(),
              initialData: data.sensorNodes(),
              builder: (context, snapshot) {
                final sensors = snapshot.data ?? const <SensorNode>[];
                final segment = data.segment;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    StreamBuilder<MonitoringSnapshot>(
                      stream: data.watch(),
                      initialData: data.current,
                      builder: (context, monitoring) => DeviceWifiCard(
                        snapshot: monitoring.data ?? data.current,
                        canRequestSetup:
                            AuthService.instance.currentUser?.isAdmin == true,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _SegmentTopologyCard(segment: segment, sensors: sensors),
                    const SizedBox(height: 20),
                    const AppSectionHeader(title: 'All sensors'),
                    const SizedBox(height: 10),
                    ...sensors.map(
                      (sensor) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SensorReadingCard(sensor: sensor),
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

class _SegmentTopologyCard extends StatelessWidget {
  final PipeSegment segment;
  final List<SensorNode> sensors;

  const _SegmentTopologyCard({required this.segment, required this.sensors});

  bool _assigned(String id) => sensors.any((s) => s.id == id);

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Segment topology',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 2),
            Text(
              segment.label,
              style: TextStyle(
                fontSize: 12,
                color: ThemeColors.getTextSecondary(context),
              ),
            ),
            const SizedBox(height: 8),
            _TopologyRow(
              icon: Icons.login_rounded,
              label: 'Inlet flow, before segment',
              sensorId: segment.inletFlowSensorId,
              assigned: _assigned(segment.inletFlowSensorId),
            ),
            _TopologyRow(
              icon: Icons.logout_rounded,
              label: 'Outlet flow, after segment',
              sensorId: segment.outletFlowSensorId,
              assigned: _assigned(segment.outletFlowSensorId),
            ),
            _TopologyRow(
              icon: Icons.speed_outlined,
              label: 'Line pressure',
              sensorId: segment.pressureSensorId,
              assigned: _assigned(segment.pressureSensorId),
            ),
            _TopologyRow(
              icon: Icons.graphic_eq,
              label: 'Vibration, Sensor A',
              sensorId: segment.vibrationSensorAId,
              assigned: _assigned(segment.vibrationSensorAId),
            ),
            _TopologyRow(
              icon: Icons.graphic_eq,
              label: 'Vibration, Sensor B',
              sensorId: segment.vibrationSensorBId,
              assigned: _assigned(segment.vibrationSensorBId),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopologyRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sensorId;
  final bool assigned;

  const _TopologyRow({
    required this.icon,
    required this.label,
    required this.sensorId,
    required this.assigned,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: ThemeColors.getTextTertiary(context)),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Text(
            assigned ? sensorId : 'Not found: $sensorId',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: assigned
                  ? ThemeColors.getTextSecondary(context)
                  : ThemeColors.getSuspect(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
