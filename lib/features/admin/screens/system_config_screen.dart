import 'package:flutter/material.dart';

import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/monitoring/monitoring_engine.dart';
import '../../../models/detection_settings.dart';
import '../../../models/sensing_schedule.dart';
import '../../../models/threshold_config.dart';
import '../../auth/auth_service.dart';
import '../../../services/config_service.dart';
import '../../../services/monitoring_service.dart';
import '../../../shared/layouts/admin_shell.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/dashboard_surface.dart';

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
  String? _detectionWarning;
  final _formKey = GlobalKey<FormState>();
  Map<String, double>? _savedThresholdValues;
  Map<String, String>? _savedDetectionText;
  late final _monitoring = MonitoringService.instance.watch();

  late final _thresholdControllers = <String, TextEditingController>{
    for (final entry in ThresholdConfig.defaults(
      _householdId,
    ).toDocument().entries)
      entry.key: TextEditingController(text: entry.value.toString()),
  };
  late final _detectionControllers = <String, TextEditingController>{
    for (final entry in _detectionText(DetectionSettings.defaults).entries)
      entry.key: TextEditingController(text: entry.value),
  };

  static const _evidenceLabels = {
    'pressure_baseline_psi': 'Pressure baseline (PSI)',
    'pressure_drop_suspect_psi': 'Pressure-drop evidence (PSI)',
    'pressure_drop_leak_psi': 'Pressure-drop strong level (PSI)',
    'vibration_suspect_m_s2': 'Vibration evidence (m/s²)',
    'vibration_leak_m_s2': 'Vibration strong level (m/s²)',
  };
  static const _legacyLabels = {
    'flow_suspect_lpm': 'Server inlet-flow warning (L/min)',
    'flow_leak_lpm': 'Server inlet-flow leak (L/min)',
  };
  static const _detectionLabels = {
    'abs': 'Absolute flow tolerance, low-flow guard (L/min)',
    'rel': 'Relative flow tolerance (% of larger flow)',
    'sustained': 'Sustained duration (s)',
    'gap': 'Continuity gap (s)',
    'stale': 'Stale after (s)',
    'rearm': 'Normal time before re-alerting (s)',
    'settling': 'Settling window (s)',
  };

  static Map<String, String> _detectionText(DetectionSettings s) => {
    'abs': s.flowAbsoluteToleranceLpm.toString(),
    'rel': (s.flowRelativeTolerance * 100).toString(),
    'sustained': s.sustainedDuration.inSeconds.toString(),
    'gap': s.continuityGap.inSeconds.toString(),
    'stale': s.staleAfter.inSeconds.toString(),
    'rearm': s.rearmAfter.inSeconds.toString(),
    'settling': s.settlingWindow.inSeconds.toString(),
  };

  DetectionSettings? _detectionFromFields() {
    double? number(String key) =>
        double.tryParse(_detectionControllers[key]!.text.trim());
    int? whole(String key) =>
        int.tryParse(_detectionControllers[key]!.text.trim());
    final abs = number('abs');
    final rel = number('rel');
    final sustained = whole('sustained');
    final gap = whole('gap');
    final stale = whole('stale');
    final rearm = whole('rearm');
    final settling = whole('settling');
    if ([abs, rel, sustained, gap, stale, rearm, settling].contains(null)) {
      return null;
    }
    return DetectionSettings(
      flowAbsoluteToleranceLpm: abs!,
      flowRelativeTolerance: rel! / 100,
      sustainedDuration: Duration(seconds: sustained!),
      continuityGap: Duration(seconds: gap!),
      staleAfter: Duration(seconds: stale!),
      rearmAfter: Duration(seconds: rearm!),
      settlingWindow: Duration(seconds: settling!),
    );
  }

  @override
  void dispose() {
    for (final controller in [
      ..._thresholdControllers.values,
      ..._detectionControllers.values,
    ]) {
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
        _detectionWarning = config.detectionWarning;
        _savedThresholdValues = config.thresholds.toDocument();
        for (final entry in config.thresholds.toDocument().entries) {
          _thresholdControllers[entry.key]!.text = entry.value.toString();
        }
        _savedDetectionText = _detectionText(config.detection);
        for (final entry in _savedDetectionText!.entries) {
          _detectionControllers[entry.key]!.text = entry.value;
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
    final detection = _detectionFromFields();
    final problem =
        thresholds.validate() ??
        (detection == null
            ? 'Enter whole seconds and numeric tolerances.'
            : detection.validate());
    if (problem != null) {
      DialogHelper.showSnackbarError(context, problem);
      return;
    }
    setState(() => _isSaving = true);
    try {
      final outcome = await ConfigService.instance.saveConfiguration(
        _schedule,
        thresholds,
        detection: detection,
      );
      if (!mounted) return;
      setState(() {
        _savedSchedule = _schedule;
        _savedThresholdValues = thresholds.toDocument();
        if (outcome == ConfigSaveOutcome.complete) {
          _savedDetectionText = _detectionText(detection!);
          _detectionWarning = null;
        }
      });
      if (outcome == ConfigSaveOutcome.complete) {
        DialogHelper.showSnackbarSuccess(context, 'Configuration saved.');
      } else {
        DialogHelper.showSnackbarError(
          context,
          'Inactive hours and thresholds were saved. The differential-flow '
          'settings were not: the published Firestore rules do not accept '
          'them yet. Deploy the updated firestore.rules first.',
        );
      }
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
      for (final entry
          in (_savedDetectionText ?? _detectionText(DetectionSettings.defaults))
              .entries) {
        _detectionControllers[entry.key]!.text = entry.value;
      }
    });
    AdminShell.switchTab(context, 0);
  }

  bool get _editable => !_loading && !_isSaving && _loadError == null;

  Widget _numberField(
    TextEditingController controller,
    String label, {
    bool whole = false,
    bool allowZero = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: TextFormField(
      controller: controller,
      enabled: _editable,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      keyboardType: TextInputType.numberWithOptions(decimal: !whole),
      validator: (text) {
        final raw = text?.trim() ?? '';
        final value = whole
            ? int.tryParse(raw)?.toDouble()
            : double.tryParse(raw);
        if (value == null || !value.isFinite) {
          return whole ? 'Enter whole seconds.' : 'Enter a finite number.';
        }
        if (allowZero ? value < 0 : value <= 0) {
          return allowZero ? 'Enter 0 or more.' : 'Enter a positive number.';
        }
        return null;
      },
    ),
  );

  Widget _sectionNote(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(
        color: ThemeColors.getTextSecondary(context),
        fontSize: 12.5,
        height: 1.45,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.titleMedium;
    return SizedBox.expand(
      child: AppPageLayout(
        header: AppHeaderBanner(
          leading: AppHeaderBackButton(
            onPressed: () => AdminShell.switchTab(context, 0),
          ),
          title: 'Detection settings',
          subtitle:
              'Thresholds and schedules the app uses to classify readings',
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (_loadError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: DashboardSurface(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.cloud_off_outlined,
                          color: ThemeColors.getTextSecondary(context),
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Configuration could not be loaded',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: ThemeColors.getTextPrimary(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Editing is locked so the saved settings '
                                'are not overwritten with defaults. Check '
                                'your connection and try again.',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                  color: ThemeColors.getTextSecondary(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _loadError!,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.4,
                                  color: ThemeColors.getTextTertiary(context),
                                ),
                              ),
                              TextButton(
                                onPressed: _loading ? null : _loadSchedule,
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(48, 40),
                                ),
                                child: const Text('Try again'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_detectionWarning != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _detectionWarning!,
                    style: TextStyle(color: ThemeColors.getSuspect(context)),
                  ),
                ),
              Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Differential flow detection', style: titleStyle),
                    _sectionNote(
                      context,
                      'The app compares interval-average inlet and outlet flow. '
                      'Leak evidence when inlet − outlet > max(absolute, '
                      'relative × larger flow). Outlet higher than inlet by the '
                      'same margin is reported as a sensor inconsistency, not a '
                      'leak. All values are provisional until rig experiments. '
                      'These settings change how the app evaluates readings; '
                      'they do not change how often the ESP32 samples (~20 ms) '
                      'or uploads (~5 s).',
                    ),
                    for (final key in ['abs', 'rel'])
                      _numberField(
                        _detectionControllers[key]!,
                        _detectionLabels[key]!,
                        allowZero: key == 'rel',
                      ),
                    for (final key in [
                      'sustained',
                      'gap',
                      'stale',
                      'rearm',
                      'settling',
                    ])
                      _numberField(
                        _detectionControllers[key]!,
                        _detectionLabels[key]!,
                        whole: true,
                        allowZero: key == 'rearm' || key == 'settling',
                      ),
                    _sectionNote(
                      context,
                      'Household time zone: ${DetectionSettings.defaults.timeZone.label}. '
                      'Inactive hours use this clock, including windows that '
                      'cross midnight.',
                    ),
                    const SizedBox(height: 24),
                    Text('Pressure and vibration evidence', style: titleStyle),
                    _sectionNote(
                      context,
                      'Pressure drop = baseline − measured pressure. Leak '
                      'Detected requires flow imbalance, pressure-drop evidence '
                      'and vibration evidence together. The strong levels are '
                      'reported in explanations only. Confirm the baseline '
                      'against the rig\'s real line pressure.',
                    ),
                    for (final entry in _evidenceLabels.entries)
                      _numberField(
                        _thresholdControllers[entry.key]!,
                        entry.value,
                      ),
                    const SizedBox(height: 24),
                    Text('Legacy server thresholds', style: titleStyle),
                    _sectionNote(
                      context,
                      'Absolute inlet-flow levels used only by the undeployed '
                      'server function. The app never reinterprets them as '
                      'differential tolerances.',
                    ),
                    for (final entry in _legacyLabels.entries)
                      _numberField(
                        _thresholdControllers[entry.key]!,
                        entry.value,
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
                      'Set hours when minimal water usage is expected. During '
                      'these hours the app divides the flow tolerances and the '
                      'pressure and vibration evidence levels by the multiplier, '
                      'so it is more sensitive. Detection stays active at all '
                      'other times.',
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
                child: StreamBuilder<MonitoringSnapshot>(
                  stream: _monitoring,
                  initialData: MonitoringService.instance.current,
                  builder: (context, snapshot) {
                    final monitoring = snapshot.data;
                    final sensors = MonitoringService.instance.sensorNodes();
                    final reporting = sensors.where((s) => s.isOnline).length;
                    final seen = monitoring?.latestSeenAt;
                    return Column(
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
                        _InfoRow(
                          label: 'Telemetry source',
                          value: monitoring?.isSimulated == true
                              ? 'Simulation (not a measurement)'
                              : 'Live device',
                        ),
                        const SizedBox(height: 12),
                        _InfoRow(
                          label: 'Sensors reporting',
                          value: '$reporting of ${sensors.length}',
                        ),
                        const SizedBox(height: 12),
                        _InfoRow(
                          label: 'Latest frame',
                          value: seen == null
                              ? '—'
                              : Helpers.getRelativeTime(seen),
                        ),
                        const SizedBox(height: 12),
                        _InfoRow(
                          label: 'Active configuration',
                          value: monitoring?.config.version ?? '—',
                        ),
                      ],
                    );
                  },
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
