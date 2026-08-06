import 'package:flutter/material.dart';
import '../../../models/sensing_schedule.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';

class SystemConfigScreen extends StatefulWidget {
  const SystemConfigScreen({super.key});

  @override
  State<SystemConfigScreen> createState() => _SystemConfigScreenState();
}

class _SystemConfigScreenState extends State<SystemConfigScreen> {
  static const String _householdId = MockDataService.defaultHouseholdId;

  late SensingSchedule _schedule = MockDataService.instance.getSchedule(_householdId);

  Future<void> _pickTime({required bool isStart}) async {
    final initial = isStart ? _schedule.inactiveStart : _schedule.inactiveEnd;
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;

    setState(() {
      _schedule = isStart ? _schedule.copyWith(inactiveStart: picked) : _schedule.copyWith(inactiveEnd: picked);
    });
    await MockDataService.instance.updateSchedule(_schedule);
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          AppHeaderBanner(
            leading: AppHeaderBackButton(onPressed: () => AdminShell.switchTab(context, 0)),
            title: 'System Configuration',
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
                  Text('Sensing Schedule', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Boost sensing frequency during inactive hours, when any flow is unexpected.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text('Enable Boosted Sensing'),
                          value: _schedule.isEnabled,
                          onChanged: (value) async {
                            setState(() => _schedule = _schedule.copyWith(isEnabled: value));
                            await MockDataService.instance.updateSchedule(_schedule);
                          },
                        ),
                        ListTile(
                          title: const Text('Inactive Hours Start'),
                          trailing: Text(_schedule.inactiveStart.format(context)),
                          onTap: () => _pickTime(isStart: true),
                        ),
                        ListTile(
                          title: const Text('Inactive Hours End'),
                          trailing: Text(_schedule.inactiveEnd.format(context)),
                          onTap: () => _pickTime(isStart: false),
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
