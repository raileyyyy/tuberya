import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/theme_colors.dart';
import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../models/leak_alert.dart';
import '../../../services/alert_service.dart';
import '../../auth/auth_service.dart';

class AlertDetailScreen extends StatefulWidget {
  final LeakAlert alert;

  const AlertDetailScreen({super.key, required this.alert});

  @override
  State<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends State<AlertDetailScreen> {
  late LeakAlert _alert = widget.alert;
  bool _isResolving = false;
  bool _unavailable = false;
  StreamSubscription<LeakAlert?>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = AlertService.instance
        .watchAlert(widget.alert.id)
        .listen(
          (alert) {
            if (!mounted) return;
            setState(() {
              _unavailable = alert == null;
              if (alert != null) _alert = alert;
            });
          },
          onError: (Object error) {
            if (mounted) setState(() => _unavailable = true);
          },
        );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _resolve() async {
    setState(() => _isResolving = true);
    try {
      await AlertService.instance.resolveAlert(
        _alert.id,
        resolvedBy: AuthService.instance.currentUser?.id,
      );
      if (!mounted) return;
      DialogHelper.showSnackbarSuccess(context, 'Alert marked as resolved.');
    } on AlertException catch (error) {
      if (!mounted) return;
      DialogHelper.showSnackbarError(context, error.message);
    } finally {
      if (mounted) setState(() => _isResolving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = ThemeColors.getStatusColor(context, _alert.severity);
    final isAdmin = AuthService.instance.currentUser?.isAdmin ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('Alert Details')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_unavailable)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'The latest alert details could not be loaded. Showing the previously loaded record.',
                  ),
                ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _alert.isLeakDetected
                              ? Icons.error_outline
                              : Icons.warning_amber_outlined,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _alert.isLeakDetected
                                ? 'Leak Detected'
                                : 'Suspect Condition',
                            style: TextStyle(
                              color: color,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _alert.segmentLabel,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _DetailRow(
                icon: Icons.schedule,
                label: 'Timestamp of Detection',
                value: Helpers.formatDateTime(_alert.triggeredAt),
              ),
              _DetailRow(
                icon: Icons.my_location,
                label: 'Estimated Location',
                value: _alert.locationDescription,
              ),
              if (_alert.distanceFromAMeters != null &&
                  !_alert.locationHardwareValidated)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'This location estimate is awaiting hardware validation.',
                  ),
                ),
              if (_alert.tdoaLagMs != null)
                _DetailRow(
                  icon: Icons.timelapse,
                  label: 'TDOA Lag',
                  value: '${_alert.tdoaLagMs!.toStringAsFixed(2)} ms',
                ),
              _DetailRow(
                icon: Icons.info_outline,
                label: 'Explanation',
                value: _alert.explanation,
              ),
              _DetailRow(
                icon: Icons.checklist_outlined,
                label: 'Suggested Action',
                value: _alert.suggestedAction,
              ),
              _DetailRow(
                icon: Icons.flag_outlined,
                label: 'Status',
                value: _alert.isActive ? 'Active' : 'Resolved',
              ),
              if (_alert.resolvedAt != null)
                _DetailRow(
                  icon: Icons.check_circle_outline,
                  label: 'Resolved At',
                  value: Helpers.formatDateTime(_alert.resolvedAt!),
                ),
              const SizedBox(height: 12),
              if (isAdmin && _alert.isActive && !_unavailable)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isResolving ? null : _resolve,
                    icon: const Icon(Icons.check),
                    label: Text(
                      _isResolving ? 'Resolving...' : 'Mark as Resolved',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: ThemeColors.getTextTertiary(context)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: ThemeColors.getTextTertiary(context),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 2),
                Text(value, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
