import 'package:flutter/material.dart';

import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/alert_card.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/app_header_banner.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  // Created once so rebuilds do not reopen the Firestore listener.
  late final _alerts = AlertService.instance.watchAlerts(
    householdId: AlertService.instance.currentHouseholdId,
    status: LeakAlert.statusActive,
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => ResidentShell.switchTab(context, 0),
          ),
          title: 'Active Alerts',
          subtitle: 'Issues that need your attention',
        ),
        child: AppContentCard(
          child: StreamBuilder<List<LeakAlert>>(
            stream: _alerts,
            builder: (context, snapshot) {
              final alerts = snapshot.data ?? const <LeakAlert>[];
              final loading = !snapshot.hasData && !snapshot.hasError;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: 'Current Issues',
                    subtitle: snapshot.hasError
                        ? 'Alerts unavailable'
                        : loading
                        ? 'Loading alerts…'
                        : '${alerts.length} active alert${alerts.length == 1 ? '' : 's'}',
                  ),
                  const SizedBox(height: 16),
                  if (snapshot.hasError)
                    const EmptyState(
                      icon: Icons.cloud_off_outlined,
                      message:
                          'Alerts could not be loaded. Check your connection and try again.',
                    )
                  else if (loading)
                    const EmptyState(
                      icon: Icons.hourglass_empty_rounded,
                      message: 'Checking for active alerts…',
                    )
                  else if (alerts.isEmpty)
                    const EmptyState(
                      icon: Icons.check_circle_outline,
                      message:
                          'No active alerts. Your pipeline is currently normal.',
                    )
                  else
                    Column(
                      children: [
                        for (final alert in alerts)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: AlertCard(
                              alert: alert,
                              onTap: () => Navigator.pushNamed(
                                context,
                                AppRoutes.alertDetail,
                                arguments: alert,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
