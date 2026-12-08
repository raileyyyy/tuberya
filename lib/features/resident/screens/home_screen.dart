import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/monitoring/monitoring_engine.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_repository.dart';
import '../../../services/monitoring_service.dart';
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
  late final _household =
      AuthService.instance.currentUser?.householdId ??
      AppConstants.defaultHouseholdId;
  // Created once so rebuilds do not reopen listeners or advance counters.
  late final _monitoring = MonitoringService.instance.watch();
  late final _alerts = AlertRepository.instance.watch(
    householdId: _household,
    status: LeakAlert.statusActive,
  );

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return AppPageLayout(
      header: DashboardHeader(
        name: AuthService.instance.currentUser?.name,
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
        child: StreamBuilder<MonitoringSnapshot>(
          stream: _monitoring,
          initialData: MonitoringService.instance.current,
          builder: (context, monitoring) => StreamBuilder<AlertFeed>(
            stream: _alerts,
            builder: (context, alerts) => MonitoringDashboard(
              monitoring: monitoring.data,
              sensors: MonitoringService.instance.sensorNodes(),
              alerts: alerts.data?.alerts ?? const [],
              alertsLoading: !alerts.hasData && !alerts.hasError,
              alertsError: alerts.hasError,
              serverAlertsUnavailable: alerts.data?.serverUnavailable ?? false,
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
