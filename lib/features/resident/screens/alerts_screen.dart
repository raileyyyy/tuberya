import 'package:flutter/material.dart';

import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/alert_card.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/auth_content_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/resident_header_banner.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kResidentHeaderContentHeight - kResidentCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          ResidentHeaderBanner(
            leading: ResidentHeaderBackButton(
              onPressed: () => ResidentShell.switchTab(context, 0),
            ),
            title: 'Active Alerts',
            subtitle: 'Issues that need your attention',
          ),
          Positioned(
            top: cardTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: AuthContentCard(
              child: StreamBuilder<List<LeakAlert>>(
                stream: MockDataService.instance.watchAlerts(status: LeakAlert.statusActive),
                builder: (context, snapshot) {
                  final alerts = snapshot.data ?? const <LeakAlert>[];

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSectionHeader(
                        title: 'Current Issues',
                        subtitle: '${alerts.length} active alert${alerts.length == 1 ? '' : 's'}',
                      ),
                      const SizedBox(height: 16),
                      if (alerts.isEmpty)
                        const EmptyState(
                          icon: Icons.check_circle_outline,
                          message: 'No active alerts. Your pipeline is currently normal.',
                        )
                      else
                        Column(
                          children: [
                            for (final alert in alerts)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: AlertCard(
                                  alert: alert,
                                  onTap: () => Navigator.pushNamed(context, AppRoutes.alertDetail, arguments: alert),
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
        ],
      ),
    );
  }
}
