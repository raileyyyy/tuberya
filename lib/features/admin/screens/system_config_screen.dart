import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensing_schedule.dart';
import '../../../models/threshold_config.dart';
import '../../auth/auth_service.dart';
import '../../../models/sensor_node.dart';
import '../../../services/config_service.dart';
import '../../../services/mock_data_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';

const String _deviceId = 'Unavailable';
const String _firmwareVersion = 'Unavailable';

class SystemConfigScreen extends StatefulWidget {
  const SystemConfigScreen({super.key});

  @override
  State<SystemConfigScreen> createState() => _SystemConfigScreenState();
}

class _SystemConfigScreenState extends State<SystemConfigScreen> {
  late final String _householdId = ConfigService.instance.currentHouseholdId;

  late SensingSchedule _schedule = SensingSchedule.defaults(_householdId);

  late SensingSchedule _savedSchedule = _schedule;

  bool _isSaving = false;
  bool _loading = true;
  String? _loadError;
  final _formKey = GlobalKey<FormState>();
  Map<String, double>? _savedThresholdValues;
  late final _thresholdControllers = <String, TextEditingController>{
    for (final entry in ThresholdConfig.defaults(
      _householdId,
    ).toDocument().entries)
      entry.key: TextEditingController(text: entry.value.toString()),
  };
  static const _labels = {
    'flow_suspect_lpm': 'Flow warning (L/min)',
    'flow_leak_lpm': 'Flow leak (L/min)',
    'pressure_baseline_psi': 'Pressure baseline (PSI)',
    'pressure_drop_suspect_psi': 'Pressure-drop warning (PSI)',
    'pressure_drop_leak_psi': 'Pressure-drop leak (PSI)',
    'vibration_suspect_m_s2': 'Vibration warning (m/s²)',
    'vibration_leak_m_s2': 'Vibration leak (m/s²)',
  };

  @override
  void dispose() {
    for (final controller in _thresholdControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadSchedule();
  }

  Future<void> _loadSchedule() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final config = await ConfigService.instance.loadConfiguration(
        _householdId,
      );
      final schedule = config.schedule;
      if (!mounted) return;
      setState(() {
        _schedule = schedule;
        _savedSchedule = schedule;
        _savedThresholdValues = config.thresholds.toDocument();
        for (final entry in config.thresholds.toDocument().entries) {
          _thresholdControllers[entry.key]!.text = entry.value.toString();
        }
      });
    } on ConfigException catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initial = isStart ? _schedule.inactiveStart : _schedule.inactiveEnd;
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;

    setState(() {
      _schedule = isStart
          ? _schedule.copyWith(inactiveStart: picked)
          : _schedule.copyWith(inactiveEnd: picked);
    });
  }

  Future<void> _handleSave() async {
    if (_loading ||
        _isSaving ||
        _loadError != null ||
        !_formKey.currentState!.validate()) {
      return;
    }
    final thresholds = ThresholdConfig.fromDocument(_householdId, {
      'alert_thresholds': {
        for (final entry in _thresholdControllers.entries)
          entry.key: double.parse(entry.value.text.trim()),
      },
    });
    final problem = thresholds.validate();
    if (problem != null) {
      DialogHelper.showSnackbarError(context, problem);
      return;
    }
    setState(() => _isSaving = true);
    try {
      await ConfigService.instance.saveConfiguration(_schedule, thresholds);
      if (!mounted) return;
      setState(() {
        _savedSchedule = _schedule;
        _savedThresholdValues = thresholds.toDocument();
      });
      DialogHelper.showSnackbarSuccess(context, 'Configuration saved.');
    } on ConfigException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } on AuthException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _handleCancel() {
    setState(() {
      _schedule = _savedSchedule;
      for (final entry
          in (_savedThresholdValues ??
                  ThresholdConfig.defaults(_householdId).toDocument())
              .entries) {
        _thresholdControllers[entry.key]!.text = entry.value.toString();
      }
    });
    AdminShell.switchTab(context, 0);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => AdminShell.switchTab(context, 0),
          ),
          title: 'Parameter Configuration',
          subtitle: 'Customize system settings',
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (_loadError != null) ...[
                Text(_loadError!),
                TextButton(
                  onPressed: _loadSchedule,
                  child: const Text('Retry loading configuration'),
                ),
              ],
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Detection parameters',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Initial values are provisional. Confirm the pressure baseline and thresholds through controlled experiments before relying on detection. Changes affect server detection within about one minute.',
                    ),
                    for (final entry in _thresholdControllers.entries)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: TextFormField(
                          controller: entry.value,
                          enabled:
                              !_loading && !_isSaving && _loadError == null,
                          decoration: InputDecoration(
                            labelText: _labels[entry.key],
                            border: const OutlineInputBorder(),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          validator: (text) {
                            final value = double.tryParse(text?.trim() ?? '');
                            return value == null ||
                                    !value.isFinite ||
                                    value <= 0
                                ? 'Enter a positive, finite number.'
                                : null;
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Enable inactive-hours sensitivity'),
                value: _schedule.isEnabled,
                onChanged: _loading || _isSaving
                    ? null
                    : (value) => setState(
                        () => _schedule = _schedule.copyWith(isEnabled: value),
                      ),
              ),
              DropdownButtonFormField<double>(
                initialValue: _schedule.boostMultiplier,
                key: ValueKey(_schedule.boostMultiplier),
                decoration: const InputDecoration(
                  labelText: 'Inactive-hours sensitivity multiplier',
                ),
                items: {1.0, 1.5, 2.0, 3.0, _schedule.boostMultiplier}
                    .where((v) => v.isFinite && v >= 1)
                    .map((v) => DropdownMenuItem(value: v, child: Text('$v×')))
                    .toList(),
                onChanged: _loading || _isSaving
                    ? null
                    : (value) => setState(
                        () => _schedule = _schedule.copyWith(
                          boostMultiplier: value,
                        ),
                      ),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ThemeColors.getCardBackground(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: ThemeColors.getBorderColor(context),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.access_time_rounded,
                          color: ThemeColors.getPrimary(context),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Inactive Hours',
                          style: TextStyle(
                            color: ThemeColors.getTextPrimary(context),
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Set hours when minimal water usage is expected. Alerts are more sensitive during these times.',
                      style: TextStyle(
                        color: ThemeColors.getTextSecondary(context),
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _TimeField(
                            label: 'Start Time',
                            time: _schedule.inactiveStart,
                            onTap: () => _pickTime(isStart: true),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _TimeField(
                            label: 'End Time',
                            time: _schedule.inactiveEnd,
                            onTap: () => _pickTime(isStart: false),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ThemeColors.getCardBackground(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: ThemeColors.getBorderColor(context),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'System Information',
                      style: TextStyle(
                        color: ThemeColors.getTextPrimary(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _InfoRow(label: 'Device ID', value: _deviceId),
                    const SizedBox(height: 12),
                    _InfoRow(
                      label: 'Firmware Version',
                      value: _firmwareVersion,
                    ),
                    const SizedBox(height: 12),
                    StreamBuilder<List<SensorNode>>(
                      stream: MockDataService.instance.watchSensorNodes(
                        _householdId,
                      ),
                      initialData: MockDataService.instance.currentSensorNodes(
                        _householdId,
                      ),
                      builder: (context, snapshot) {
                        final sensors = snapshot.data ?? const <SensorNode>[];
                        final onlineCount = sensors
                            .where((s) => s.isOnline)
                            .length;
                        return _InfoRow(
                          label: 'Connected Sensors',
                          value: '$onlineCount Active',
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    StreamBuilder<PipeSegment?>(
                      stream: MockDataService.instance.watchPipeSegment(
                        MockDataService.defaultSegmentId,
                      ),
                      initialData: MockDataService.instance.currentSegment(
                        MockDataService.defaultSegmentId,
                      ),
                      builder: (context, snapshot) {
                        final updatedAt = snapshot.data?.updatedAt;
                        final value = updatedAt == null
                            ? '—'
                            : Helpers.getRelativeTime(updatedAt);
                        return _InfoRow(label: 'Last update', value: value);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              CustomButton(
                label: 'Save Configuration',
                icon: Icons.save_outlined,
                isLoading: _isSaving,
                onPressed: _loading || _isSaving || _loadError != null
                    ? null
                    : _handleSave,
              ),
              const SizedBox(height: 12),
              CustomButton(
                label: 'Cancel',
                isOutlined: true,
                onPressed: _isSaving ? null : _handleCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  final String label;
  final TimeOfDay time;
  final VoidCallback onTap;

  const _TimeField({
    required this.label,
    required this.time,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: ThemeColors.getTextSecondary(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: ThemeColors.getCardBackgroundAlt(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ThemeColors.getBorderColor(context)),
            ),
            child: Text(
              time.format(context),
              style: TextStyle(
                color: ThemeColors.getTextPrimary(context),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelWidget = Text(
          label,
          style: TextStyle(
            color: ThemeColors.getTextSecondary(context),
            fontSize: 13,
          ),
        );
        final valueWidget = Text(
          value,
          style: TextStyle(
            color: ThemeColors.getTextPrimary(context),
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        );
        if (constraints.maxWidth < 260 ||
            MediaQuery.textScalerOf(context).scale(13) > 19.5) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelWidget, const SizedBox(height: 4), valueWidget],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: labelWidget),
            const SizedBox(width: 12),
            Flexible(child: valueWidget),
          ],
        );
      },
    );
  }
}
