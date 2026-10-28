import 'package:flutter/material.dart';
import 'package:tuberya/core/monitoring/monitoring_engine.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/models/sensor_node.dart';
import 'package:tuberya/shared/widgets/app_content_card.dart';
import 'package:tuberya/shared/widgets/app_header_banner.dart';
import 'package:tuberya/shared/widgets/dashboard_header.dart';
import 'package:tuberya/shared/widgets/monitoring_dashboard.dart';
import 'package:tuberya/shared/widgets/tuberya_navigation_bar.dart';

/// Sample values exist only in tests. Production obtains all data from its
/// existing services, and never imports this preview fixture.
class DashboardPreview extends StatelessWidget {
  const DashboardPreview({
    super.key,
    this.admin = false,
    this.offline = false,
    this.alerts = false,
    this.error = false,
    this.loading = false,
    this.monitoring,
  });
  final bool admin, offline, alerts, error, loading;
  final MonitoringSnapshot? monitoring;
  @override
  Widget build(BuildContext context) {
    final now = DateTime(2026, 10, 20, 14, 26);
    final sensors = [
      SensorNode(
        id: 'flow-in',
        householdId: 'preview',
        type: SensorNode.typeFlow,
        position: SensorNode.positionInlet,
        label: 'Inlet flow',
        lastValue: 13.3,
        unit: 'L/min',
        lastUpdated: now,
        isOnline: !offline,
      ),
      SensorNode(
        id: 'flow-out',
        householdId: 'preview',
        type: SensorNode.typeFlow,
        position: SensorNode.positionOutlet,
        label: 'Outlet flow',
        lastValue: 13.1,
        unit: 'L/min',
        lastUpdated: now,
        isOnline: !offline,
      ),
      SensorNode(
        id: 'pressure',
        householdId: 'preview',
        type: SensorNode.typePressure,
        label: 'Pressure',
        lastValue: 45.0,
        unit: 'PSI',
        lastUpdated: now,
        isSimulated: true,
      ),
      SensorNode(
        id: 'a',
        householdId: 'preview',
        type: SensorNode.typeVibration,
        position: 'a',
        label: 'Vibration A',
        lastValue: 0.32,
        unit: 'm/s²',
        lastUpdated: now,
        isOnline: !offline,
      ),
      SensorNode(
        id: 'b',
        householdId: 'preview',
        type: SensorNode.typeVibration,
        position: 'b',
        label: 'Vibration B',
        lastValue: 0.28,
        unit: 'm/s²',
        lastUpdated: now,
        isOnline: !offline,
      ),
    ];
    final alert = LeakAlert(
      id: 'preview',
      pipeSegmentId: 'preview',
      segmentLabel: 'Between Sensor A and Sensor B',
      severity: 'leak_detected',
      triggeredAt: now,
      status: LeakAlert.statusActive,
      explanation: 'A leak condition was reported on the monitored segment.',
      suggestedAction: 'Inspect the monitored pipe segment.',
    );
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: AppPageLayout(
        header: DashboardHeader(
          isAdmin: admin,
          actions: [
            DashboardThemeButton(dark: dark, onPressed: () {}),
            if (!admin)
              AppHeaderIconButton(
                icon: Icons.settings_outlined,
                tooltip: 'Settings',
                onPressed: () {},
              ),
          ],
        ),
        child: AppContentCard(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: MonitoringDashboard(
            monitoring: monitoring,
            sensors: sensors,
            alerts: alerts ? [alert] : [],
            telemetryError: error,
            alertsError: error,
            alertsLoading: loading,
            onManageSensors: () {},
            onOpenAlert: (_) {},
            onViewAllAlerts: admin ? null : () {},
            adminQueue: admin
                ? AdminReportsQueue(
                    pending: 3,
                    inProgress: 2,
                    onOpen: () {},
                    error: error,
                    loading: loading,
                  )
                : null,
          ),
        ),
      ),
      bottomNavigationBar: TuBeryaNavigationBar(
        currentIndex: 0,
        onTap: (_) {},
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.grid_view_outlined),
            activeIcon: Icon(Icons.grid_view_rounded),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(
              admin ? Icons.insights_outlined : Icons.notifications_outlined,
            ),
            label: admin ? 'Analysis' : 'Alerts',
          ),
          if (!admin)
            const BottomNavigationBarItem(
              icon: Icon(Icons.history_rounded),
              label: 'History',
            ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.description_outlined),
            label: 'Reports',
          ),
          if (admin) ...[
            const BottomNavigationBarItem(
              icon: Icon(Icons.tune_rounded),
              label: 'Config',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.settings_outlined),
              label: 'Settings',
            ),
          ],
        ],
      ),
    );
  }
}

class DashboardDesignGallery extends StatelessWidget {
  const DashboardDesignGallery({super.key});
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF071119),
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TuBerya',
            style: TextStyle(
              fontFamily: 'Poppins',
              fontSize: 28,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Dashboard direction · rendered Flutter UI · sample data',
            style: TextStyle(fontSize: 14, color: Color(0xFF9BB4C4)),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _phone(
                  'RESIDENT · LIGHT',
                  AppTheme.lightTheme,
                  const DashboardPreview(),
                ),
                const SizedBox(width: 22),
                _phone(
                  'RESIDENT · DARK',
                  AppTheme.darkTheme,
                  const DashboardPreview(alerts: true),
                ),
                const SizedBox(width: 22),
                _phone(
                  'ADMIN · DARK',
                  AppTheme.darkTheme,
                  const DashboardPreview(admin: true, alerts: true),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _phone(String label, ThemeData theme, Widget screen) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF92A9B9),
            fontSize: 11,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(padding: const EdgeInsets.only(top: 18)),
                child: child!,
              ),
              home: screen,
            ),
          ),
        ),
      ],
    ),
  );
}
