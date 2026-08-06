import 'package:flutter/material.dart';
import '../../../core/constants/sensor_thresholds.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';

class SystemDiagnosticsScreen extends StatelessWidget {
  const SystemDiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          AppHeaderBanner(
            leading: AppHeaderBackButton(onPressed: () => AdminShell.switchTab(context, 0)),
            title: 'Diagnostics',
          ),
          Positioned(
            top: cardTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: AppContentCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Connectivity', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.wifi),
                      title: Text('ESP32 nodes reporting normally'),
                      subtitle: Text('Last sync a few seconds ago'),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Scenario Simulation', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Not part of the production system — lets you exercise the alert flow without live hardware or a backend yet.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.warning_amber_outlined),
                          title: const Text('Simulate Suspect Condition'),
                          onTap: () {
                            MockDataService.instance.simulateLeakEvent(severity: SensorThresholds.statusSuspect);
                            DialogHelper.showSnackbarSuccess(context, 'Suspect condition simulated.');
                          },
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.error_outline),
                          title: const Text('Simulate Leak Detected'),
                          onTap: () {
                            MockDataService.instance.simulateLeakEvent(severity: SensorThresholds.statusLeakDetected);
                            DialogHelper.showSnackbarSuccess(context, 'Leak event simulated.');
                          },
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.check_circle_outline),
                          title: const Text('Restore to Normal'),
                          onTap: () async {
                            await MockDataService.instance.restoreToNormal();
                            if (context.mounted) {
                              DialogHelper.showSnackbarSuccess(context, 'Segment restored to normal.');
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}