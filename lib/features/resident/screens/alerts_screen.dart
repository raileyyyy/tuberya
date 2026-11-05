import 'package:flutter/material.dart';

import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/alert_repository.dart';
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
  late final _alerts = AlertRepository.instance.watch(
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
          title: 'Active alerts',
          subtitle: 'Issues that need your attention',
        ),
        child: AppContentCard(
          child: StreamBuilder<AlertFeed>(
            stream: _alerts,
            builder: (context, snapshot) {
              final feed = snapshot.data;
              final alerts = feed?.alerts ?? const <LeakAlert>[];
              final loading = !snapshot.hasData && !snapshot.hasError;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSectionHeader(
                    title: 'Open alerts',
                    subtitle:
                        snapshot.hasError ||
                            (feed?.serverUnavailable == true && alerts.isEmpty)
                        ? 'Alerts unavailable'
                        : loading
                        ? 'Loading alerts…'
                        : '${alerts.length} active alert${alerts.length == 1 ? '' : 's'}'
                              '${feed?.serverUnavailable == true ? ' on this device' : ''}',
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
                    EmptyState(
                      icon: Icons.notifications_none_rounded,
                      actionLabel: 'Open dashboard',
                      onAction: () => ResidentShell.switchTab(context, 0),
                      message: feed?.serverUnavailable == true
                          ? 'No open incidents are recorded on this device, and '
                                'server alerts could not be loaded. Check the '
                                'dashboard for the current monitoring condition.'
                          : 'No open alerts are recorded. This alone does not '
                                'confirm the pipe is normal; check the dashboard '
                                'for the current monitoring condition.',
                    )
                  else
                    Column(
                      children: [
                        if (feed?.serverUnavailable == true)
                          const _ServerNote(),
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

class _ServerNote extends StatelessWidget {
  const _ServerNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      'Server alerts could not be loaded; showing incidents recorded on this device.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}
