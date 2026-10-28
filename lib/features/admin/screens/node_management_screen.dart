import 'package:flutter/material.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensor_node.dart';
import '../../../services/monitoring_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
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
            title: 'Sensor Nodes',
            subtitle: 'Manage connectivity and devices',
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
                    _SegmentTopologyCard(segment: segment, sensors: sensors),
                    const SizedBox(height: 20),
                    Text(
                      'All Sensors',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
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

  String _labelFor(String id) {
    final match = sensors.where((s) => s.id == id);
    return match.isEmpty ? 'Unknown' : match.first.label;
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pipe Segment Topology',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(
              segment.label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            _TopologyRow(
              icon: Icons.login_rounded,
              label: 'Inlet Flow Sensor (before segment)',
              value: _labelFor(segment.inletFlowSensorId),
            ),
            _TopologyRow(
              icon: Icons.logout_rounded,
              label: 'Outlet Flow Sensor (after segment)',
              value: _labelFor(segment.outletFlowSensorId),
            ),
            _TopologyRow(
              icon: Icons.speed_outlined,
              label: 'Pressure Sensor',
              value: _labelFor(segment.pressureSensorId),
            ),
            _TopologyRow(
              icon: Icons.graphic_eq,
              label: 'Vibration Sensor A',
              value: _labelFor(segment.vibrationSensorAId),
            ),
            _TopologyRow(
              icon: Icons.graphic_eq,
              label: 'Vibration Sensor B',
              value: _labelFor(segment.vibrationSensorBId),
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
  final String value;

  const _TopologyRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
