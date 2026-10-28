import 'package:flutter/material.dart';
import '../../core/monitoring/monitoring_engine.dart';
import '../../core/theme/theme_colors.dart';
import '../../models/leak_alert.dart';
import '../../models/sensor_node.dart';
import 'dashboard_alert_list.dart';
import 'dashboard_surface.dart';
import 'grouped_sensor_readings.dart';
import 'monitoring_status_card.dart';

/// Presentation only. Data loading, role access and actions stay with callers.
///
/// The monitoring condition (from current readings) and open incidents
/// (records that stay open until resolved) are shown separately.
class MonitoringDashboard extends StatelessWidget {
  const MonitoringDashboard({
    super.key,
    required this.sensors,
    required this.alerts,
    required this.onManageSensors,
    required this.onOpenAlert,
    this.monitoring,
    this.onViewAllAlerts,
    this.alertsLoading = false,
    this.alertsError = false,
    this.serverAlertsUnavailable = false,
    this.telemetryError = false,
    this.adminQueue,
  });
  final List<SensorNode> sensors;

  /// Active alerts and incidents.
  final List<LeakAlert> alerts;
  final MonitoringSnapshot? monitoring;
  final VoidCallback onManageSensors;
  final ValueChanged<LeakAlert> onOpenAlert;
  final VoidCallback? onViewAllAlerts;
  final bool alertsLoading, alertsError, telemetryError;

  /// Server alerts could not be read; device incidents are still listed.
  final bool serverAlertsUnavailable;
  final Widget? adminQueue;
  @override
  Widget build(BuildContext context) {
    final showAlertsFirst = alerts.isNotEmpty || alertsLoading || alertsError;
    final alertList = DashboardAlertList(
      alerts: alerts,
      onOpen: onOpenAlert,
      onViewAll: onViewAllAlerts,
      loading: alertsLoading,
      error: alertsError,
      serverUnavailable: serverAlertsUnavailable,
    );
    final monitoring = this.monitoring;
    final sections = <Widget>[
      if (monitoring != null)
        MonitoringStatusCard(
          snapshot: monitoring,
          openIncidents: [
            for (final alert in alerts)
              if (alert.isActive) alert,
          ],
          onOpenIncident: onOpenAlert,
        ),
      if (telemetryError)
        const DashboardMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Readings unavailable',
          message: 'Readings are hidden until sensor information is available.',
        ),
      ?adminQueue,
      if (showAlertsFirst) alertList,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardSectionTitle(
            'Sensor readings',
            action: TextButton(
              onPressed: onManageSensors,
              child: const Text('Manage', style: TextStyle(fontSize: 12)),
            ),
          ),
          const SizedBox(height: 10),
          GroupedSensorReadings(sensors: telemetryError ? const [] : sensors),
        ],
      ),
      if (!showAlertsFirst) alertList,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < sections.length; index++) ...[
          if (index > 0) const SizedBox(height: 22),
          sections[index],
        ],
      ],
    );
  }
}

class AdminReportsQueue extends StatelessWidget {
  const AdminReportsQueue({
    super.key,
    required this.pending,
    required this.inProgress,
    required this.onOpen,
    this.loading = false,
    this.error = false,
  });
  final int pending, inProgress;
  final bool loading, error;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) => Material(
    color: ThemeColors.getCardBackground(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: ThemeColors.getBorderColor(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: ThemeColors.getPrimary(context).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.assignment_outlined,
                size: 20,
                color: ThemeColors.getPrimary(context),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const DashboardEyebrow('REPORTS QUEUE'),
                  const SizedBox(height: 4),
                  Text(
                    error
                        ? 'Reports unavailable'
                        : loading
                        ? 'Loading reports…'
                        : '$pending pending · $inProgress in progress',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: ThemeColors.getTextPrimary(context),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Review resident reports',
                    style: TextStyle(
                      fontSize: 11,
                      color: ThemeColors.getTextSecondary(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_outward_rounded,
              size: 18,
              color: ThemeColors.getPrimary(context),
            ),
          ],
        ),
      ),
    ),
  );
}
