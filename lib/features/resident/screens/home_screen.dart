import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../models/leak_alert.dart';
import '../../../models/sensor_node.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_service.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/dashboard_header.dart';
import '../../../shared/widgets/monitoring_dashboard.dart';
import '../../auth/auth_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final _data = MockDataService.instance;
  late final _household =
      AuthService.instance.currentUser?.householdId ??
      MockDataService.defaultHouseholdId;
  late final _sensors = _data.watchSensorNodes(_household);
  late final _alerts = AlertService.instance.watchAlerts(
    householdId: _household,
    status: LeakAlert.statusActive,
  );

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return AppPageLayout(
      header: DashboardHeader(
        actions: [
          AppHeaderIconButton(
            icon: Icons.notifications_outlined,
            tooltip: 'Notifications',
            onPressed: () =>
                Navigator.pushNamed(context, AppRoutes.notifications),
          ),
          DashboardThemeButton(
            dark: theme.isDarkMode,
            onPressed: theme.toggleTheme,
          ),
          AppHeaderIconButton(
            icon: Icons.settings_outlined,
            tooltip: 'Account settings',
            onPressed: () => Navigator.pushNamed(context, AppRoutes.settings),
          ),
        ],
      ),
      child: AppContentCard(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: StreamBuilder<List<SensorNode>>(
          stream: _sensors,
          initialData: _data.currentSensorNodes(_household),
          builder: (context, sensors) => StreamBuilder<List<LeakAlert>>(
            stream: _alerts,
            builder: (context, alerts) => MonitoringDashboard(
              sensors: sensors.data ?? const [],
              alerts: alerts.data ?? const [],
              alertsLoading: !alerts.hasData && !alerts.hasError,
              alertsError: alerts.hasError,
              telemetryError: sensors.hasError,
              onManageSensors: () =>
                  Navigator.pushNamed(context, AppRoutes.sensorConnections),
              onViewAllAlerts: () => ResidentShell.switchTab(context, 1),
              onOpenAlert: (alert) => Navigator.pushNamed(
                context,
                AppRoutes.alertDetail,
                arguments: alert,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
