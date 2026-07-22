import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/report_generator.dart';
import '../../../models/leak_alert.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_scaffold.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../auth/auth_service.dart';

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  Future<void> _exportPdf(BuildContext context, List<LeakAlert> alerts) async {
    final household = MockDataService.instance.getHousehold(
      AuthService.instance.currentUser?.householdId ?? MockDataService.defaultHouseholdId,
    );

    final bytes = await ReportGenerator.buildAlertHistoryReport(
      householdName: household?.name ?? 'TuBerya Household',
      alerts: alerts,
    );

    await Printing.layoutPdf(onLayout: (_) async => bytes);

    if (context.mounted) {
      DialogHelper.showSnackbarSuccess(context, 'Report ready — choose Print or Save from the preview.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResidentScaffold(
      title: 'Reports',
      currentIndex: 3,
      body: StreamBuilder<List<LeakAlert>>(
        stream: MockDataService.instance.watchAlerts(),
        builder: (context, snapshot) {
          final alerts = snapshot.data ?? const <LeakAlert>[];

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Leak History Log', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    '${alerts.length} recorded event${alerts.length == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: alerts.isEmpty ? null : () => _exportPdf(context, alerts),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Export as PDF'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: alerts.isEmpty
                        ? const EmptyState(icon: Icons.description_outlined, message: 'Nothing to report yet.')
                        : ListView.separated(
                            itemCount: alerts.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final alert = alerts[index];
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(alert.segmentLabel),
                                subtitle: Text('${alert.severity} • ${Helpers.formatDateTime(alert.triggeredAt)}'),
                                trailing: Text(alert.status),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
