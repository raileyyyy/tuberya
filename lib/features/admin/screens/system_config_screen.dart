import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/pipe_segment.dart';
import '../../../models/sensing_schedule.dart';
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

  @override
  void initState() {
    super.initState();
    _loadSchedule();
  }

  Future<void> _loadSchedule() async {
    try {
      final schedule = await ConfigService.instance.loadSchedule(_householdId);
      if (!mounted) return;
      setState(() {
        _schedule = schedule;
        _savedSchedule = schedule;
      });
    } on ConfigException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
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
    setState(() => _isSaving = true);
    try {
      await ConfigService.instance.saveSchedule(_schedule);
      if (!mounted) return;
      setState(() => _savedSchedule = _schedule);
      DialogHelper.showSnackbarSuccess(context, 'Configuration saved.');
    } on ConfigException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _handleCancel() {
    setState(() => _schedule = _savedSchedule);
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
                onPressed: _handleSave,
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
