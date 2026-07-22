import 'package:flutter/material.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../models/sensing_schedule.dart';
import '../../../models/threshold_config.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/admin_scaffold.dart';
import '../../../shared/widgets/custom_button.dart';

class SystemConfigScreen extends StatefulWidget {
  const SystemConfigScreen({super.key});

  @override
  State<SystemConfigScreen> createState() => _SystemConfigScreenState();
}

class _SystemConfigScreenState extends State<SystemConfigScreen> {
  static const String _householdId = MockDataService.defaultHouseholdId;

  late ThresholdConfig _thresholds = MockDataService.instance.getThresholds(_householdId);
  late SensingSchedule _schedule = MockDataService.instance.getSchedule(_householdId);
  bool _isSaving = false;

  Future<void> _saveThresholds() async {
    setState(() => _isSaving = true);
    try {
      await MockDataService.instance.updateThresholds(_thresholds);
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, 'Thresholds updated.');
    } catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.toString());
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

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
    return AdminScaffold(
      title: 'System Configuration',
      currentIndex: 2,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Alert Thresholds', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Values above the suspect threshold flag a warning; above the leak threshold confirms a leak.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _ThresholdField(
              label: 'Flow — Suspect (L/min)',
              value: _thresholds.flowSuspect,
              onChanged: (v) => setState(() => _thresholds = _thresholds.copyWith(flowSuspect: v)),
            ),
            _ThresholdField(
              label: 'Flow — Leak (L/min)',
              value: _thresholds.flowLeak,
              onChanged: (v) => setState(() => _thresholds = _thresholds.copyWith(flowLeak: v)),
            ),
            _ThresholdField(
              label: 'Pressure Drop — Suspect (PSI)',
              value: _thresholds.pressureDropSuspect,
              onChanged: (v) => setState(() => _thresholds = _thresholds.copyWith(pressureDropSuspect: v)),
            ),
            _ThresholdField(
              label: 'Pressure Drop — Leak (PSI)',
              value: _thresholds.pressureDropLeak,
              onChanged: (v) => setState(() => _thresholds = _thresholds.copyWith(pressureDropLeak: v)),
            ),
            _ThresholdField(
              label: 'Vibration — Suspect (Hz)',
              value: _thresholds.vibrationSuspect,
              onChanged: (v) => setState(() => _thresholds = _thresholds.copyWith(vibrationSuspect: v)),
            ),
            _ThresholdField(
              label: 'Vibration — Leak (Hz)',
              value: _thresholds.vibrationLeak,
              onChanged: (v) => setState(() => _thresholds = _thresholds.copyWith(vibrationLeak: v)),
            ),
            const SizedBox(height: 8),
            CustomButton(label: 'Save Thresholds', isLoading: _isSaving, onPressed: _saveThresholds),
            const SizedBox(height: 28),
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
    );
  }
}

class _ThresholdField extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _ThresholdField({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        initialValue: value.toString(),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: label),
        onChanged: (text) {
          final parsed = double.tryParse(text);
          if (parsed != null) onChanged(parsed);
        },
      ),
    );
  }
}
