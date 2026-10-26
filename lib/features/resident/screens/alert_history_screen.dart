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

class AlertHistoryScreen extends StatefulWidget {
  const AlertHistoryScreen({super.key});

  @override
  State<AlertHistoryScreen> createState() => _AlertHistoryScreenState();
}

class _AlertHistoryScreenState extends State<AlertHistoryScreen> {
  // Created once so rebuilds do not reopen the Firestore listener.
  late final _alerts = AlertService.instance.watchAlerts(
    householdId: AlertService.instance.currentHouseholdId,
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => ResidentShell.switchTab(context, 0),
          ),
          title: 'Alert History',
          subtitle: 'Past leak and anomaly events',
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
                    title: 'All Events',
                    subtitle: snapshot.hasError
                        ? 'Alert history unavailable'
                        : loading
                        ? 'Loading alert history…'
                        : '${alerts.length} recorded event${alerts.length == 1 ? '' : 's'}',
                  ),
                  const SizedBox(height: 16),
                  if (snapshot.hasError)
                    const EmptyState(
                      icon: Icons.cloud_off_outlined,
                      message:
                          'Alert history could not be loaded. Check your connection and try again.',
                    )
                  else if (loading)
                    const EmptyState(
                      icon: Icons.hourglass_empty_rounded,
                      message: 'Loading alert history…',
                    )
                  else if (alerts.isEmpty)
                    const EmptyState(
                      icon: Icons.history,
                      message: 'No system activity recorded yet.',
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
