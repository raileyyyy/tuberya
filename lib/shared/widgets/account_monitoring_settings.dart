import 'package:flutter/material.dart';

import '../../core/monitoring/monitoring_engine.dart';
import '../../core/monitoring/telemetry_simulator.dart';
import '../../core/theme/theme_colors.dart';
import '../../core/utils/auth_validation.dart';
import '../../core/utils/dialog_helper.dart';
import '../../features/auth/auth_service.dart';
import '../../services/monitoring_service.dart';

/// Opens a dialog to change the signed-in user's display name. Returns true
/// when the name changed.
Future<bool> showEditDisplayNameDialog(BuildContext context) async {
  final user = AuthService.instance.currentUser;
  if (user == null) return false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => _EditNameDialog(initial: user.name),
  );
  return saved == true;
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog({required this.initial});
  final String initial;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AuthService.instance.updateDisplayName(_controller.text);
      if (mounted) Navigator.pop(context, true);
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit display name'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: _controller,
            enabled: !_saving,
            autofocus: true,
            maxLength: 80,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Display name'),
            validator: AuthValidation.name,
            onFieldSubmitted: (_) => _save(),
          ),
          const Text(
            'Your email and verified phone number are not changed here. '
            'A phone number changes only through SMS verification.',
            style: TextStyle(fontSize: 12),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Save'),
      ),
    ],
  );
}

/// The explicit simulation (demonstration) switch. Simulated readings,
/// incidents and notifications are labelled and stored apart from live
/// ones.
class SimulationModeCard extends StatefulWidget {
  const SimulationModeCard({super.key});

  @override
  State<SimulationModeCard> createState() => _SimulationModeCardState();
}

class _SimulationModeCardState extends State<SimulationModeCard> {
  late final _monitoring = MonitoringService.instance.watch();
  bool _busy = false;

  Future<void> _toggle(bool enabled) async {
    setState(() => _busy = true);
    try {
      await MonitoringService.instance.setSimulationEnabled(enabled);
    } catch (_) {
      if (mounted) {
        DialogHelper.showSnackbarError(
          context,
          'Could not change simulation mode.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<MonitoringSnapshot>(
    stream: _monitoring,
    initialData: MonitoringService.instance.current,
    builder: (context, snapshot) {
      final service = MonitoringService.instance;
      final enabled = service.simulationEnabled;
      final signedIn = service.scope != null;
      return Card(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                title: const Text('Simulation mode (demo)'),
                subtitle: const Text(
                  'Replace live telemetry with generated frames on this device. '
                  'Simulated readings and incidents are labelled, kept apart '
                  'from live records, and are not measurements.',
                ),
                value: enabled,
                onChanged: _busy || !signedIn ? null : _toggle,
              ),
              if (enabled)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<SimulationScenario>(
                    initialValue: service.scenario,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Scenario'),
                    items: [
                      for (final scenario in SimulationScenario.values)
                        DropdownMenuItem(
                          value: scenario,
                          child: Text(
                            scenario.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (scenario) {
                            if (scenario != null) {
                              service.setSimulationScenario(scenario);
                            }
                          },
                  ),
                ),
              if (enabled)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'A new frame arrives about every 5 s. A condition must be '
                    'sustained for ${snapshot.data?.requiredDuration.inSeconds ?? 30} s '
                    'before an incident opens.',
                    style: TextStyle(
                      fontSize: 12,
                      color: ThemeColors.getTextSecondary(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
