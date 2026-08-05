import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/report_generator.dart';
import '../../../models/leak_alert.dart';
import '../../../routes/app_routes.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/alert_card.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/auth_content_card.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/resident_header_banner.dart';
import '../../../shared/widgets/sensor_metric_card.dart';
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
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kResidentHeaderContentHeight - kResidentCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          ResidentHeaderBanner(
            leading: ResidentHeaderBackButton(
              onPressed: () => ResidentShell.switchTab(context, 0),
            ),
            title: 'Reports',
            subtitle: 'leak detection reports',
          ),
          Positioned(
            top: cardTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: AuthContentCard(
              child: StreamBuilder<List<LeakAlert>>(
                stream: MockDataService.instance.watchAlerts(),
                builder: (context, snapshot) {
                  final alerts = snapshot.data ?? const <LeakAlert>[];
                  final leakCount = alerts.where((a) => a.isLeakDetected).length;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: SensorMetricCard(
                              icon: Icons.description_outlined,
                              label: 'Reports Logged',
                              value: '${alerts.length}',
                              unit: '',
                              color: ThemeColors.getPrimary(context),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: SensorMetricCard(
                              icon: Icons.warning_amber_rounded,
                              label: 'Leaks Detected',
                              value: '$leakCount',
                              unit: '',
                              color: ThemeColors.getLeakDetected(context),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 26),
                      AppSectionHeader(
                        title: 'Leak History Log',
                        subtitle: '${alerts.length} recorded event${alerts.length == 1 ? '' : 's'}',
                      ),
                      const SizedBox(height: 16),
                      CustomButton(
                        label: 'Export as PDF',
                        icon: Icons.picture_as_pdf_outlined,
                        onPressed: alerts.isEmpty ? null : () => _exportPdf(context, alerts),
                      ),
                      const SizedBox(height: 16),
                      if (alerts.isEmpty)
                        const EmptyState(icon: Icons.description_outlined, message: 'Nothing to report yet.')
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
