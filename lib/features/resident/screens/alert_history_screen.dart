import 'package:flutter/material.dart';
import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_scaffold.dart';
import '../../../shared/widgets/alert_card.dart';
import '../../../shared/widgets/empty_state.dart';

class AlertHistoryScreen extends StatelessWidget {
  const AlertHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResidentScaffold(
      title: 'History',
      currentIndex: 2,
      body: StreamBuilder<List<LeakAlert>>(
        stream: MockDataService.instance.watchAlerts(),
        builder: (context, snapshot) {
          final alerts = snapshot.data ?? const <LeakAlert>[];

          return SafeArea(
            child: alerts.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: EmptyState(
                      icon: Icons.history,
                      message: 'No system activity recorded yet.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: alerts.length,
                    itemBuilder: (context, index) {
                      final alert = alerts[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AlertCard(
                          alert: alert,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.alertDetail, arguments: alert),
                        ),
                      );
                    },
                  ),
          );
        },
      ),
    );
  }
}
