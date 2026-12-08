import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/monitoring/monitoring_engine.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../models/leak_alert.dart';
import '../../../models/report_entry.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_repository.dart';
import '../../../services/monitoring_service.dart';
import '../../../services/report_service.dart';
import '../../auth/auth_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/dashboard_header.dart';
import '../../../shared/widgets/monitoring_dashboard.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Created once so rebuilds do not reopen listeners or advance counters.
  late final _monitoring = MonitoringService.instance.watch();
  late final _alerts = AlertRepository.instance.watch(
    status: LeakAlert.statusActive,
  );
  late final _reports = ReportService.instance.watchReports();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return AppPageLayout(
      header: DashboardHeader(
        name: AuthService.instance.currentUser?.name,
        isAdmin: true,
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
            tooltip: 'Settings',
            onPressed: () =>
                AdminShell.switchTab(context, AdminShell.settingsTab),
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
                  Navigator.pushNamed(context, AppRoutes.adminNodeManagement),
              onOpenAlert: (alert) => Navigator.pushNamed(
                context,
                AppRoutes.alertDetail,
                arguments: alert,
              ),
              adminQueue: StreamBuilder<List<ReportEntry>>(
                stream: _reports,
                builder: (context, reports) => AdminReportsQueue(
                  pending:
                      reports.data
                          ?.where((r) => r.status == ReportEntry.statusPending)
                          .length ??
                      0,
                  inProgress:
                      reports.data
                          ?.where(
                            (r) => r.status == ReportEntry.statusInProgress,
                          )
                          .length ??
                      0,
                  loading: !reports.hasData && !reports.hasError,
                  error: reports.hasError,
                  onOpen: () => AdminShell.switchTab(context, 2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
