import '../../../core/theme/theme_colors.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/utils/dialog_helper.dart';
import '../../../core/utils/helpers.dart';
import '../../../core/utils/report_generator.dart';
import '../../../models/leak_alert.dart';
import '../../../models/report_entry.dart';
import '../../../services/alert_repository.dart';
import '../../../services/report_service.dart';
import '../../auth/auth_service.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/app_header_banner.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/empty_state.dart';

class AdminReportsScreen extends StatefulWidget {
  const AdminReportsScreen({super.key});

  @override
  State<AdminReportsScreen> createState() => _AdminReportsScreenState();
}

class _AdminReportsScreenState extends State<AdminReportsScreen> {
  late final Stream<List<ReportEntry>> _reports = ReportService.instance
      .watchReports();
  bool _isExporting = false;

  /// Lets the admin pick sensor alerts and resident reports, then opens the
  /// report on them in the platform's print / save-as-PDF dialog.
  Future<void> _exportIncidentReport() async {
    const timeout = Duration(seconds: 20);
    setState(() => _isExporting = true);
    try {
      // Server alerts and incidents recorded on this device. Server
      // failures still allow exporting device incidents.
      final (feed, reports) = await (
        AlertRepository.instance
            .watch()
            .firstWhere((feed) => !feed.serverLoading)
            .timeout(timeout),
        ReportService.instance.watchReports().first.timeout(timeout),
      ).wait;
      final alerts = feed.alerts;
      if (!mounted) return;
      setState(() => _isExporting = false);
      final selected = await showDialog<_IncidentSelection>(
        context: context,
        builder: (context) =>
            _IncidentPickerDialog(alerts: alerts, reports: reports),
      );
      if (selected == null || !mounted) return;

      setState(() => _isExporting = true);
      // Names only label who reported or resolved an incident; the report
      // still builds without them.
      final names = await AuthService.instance
          .watchAllProfiles()
          .first
          .timeout(timeout)
          .then((users) => {for (final user in users) user.id: user.name})
          .catchError((Object _) => <String, String>{});
      final items = ReportGenerator.items(
        alerts: selected.alerts,
        reports: selected.reports,
        names: names,
      );
      final bytes = await ReportGenerator.buildIncidentReport(
        items: items,
        preparedBy: AuthService.instance.currentUser?.name ?? 'Administrator',
        assets: await ReportGenerator.loadAssets(),
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: ReportGenerator.fileName(items),
      );
    } catch (error) {
      debugPrint('Incident report export failed: $error');
      if (mounted) {
        DialogHelper.showSnackbarError(
          context,
          'Could not export the incident report. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: AppPageLayout(
        header: const AppHeaderBanner(
          title: 'Reports',
          subtitle: 'Leak and pipe repair reports from residents',
        ),
        child: AppContentCard(
          child: StreamBuilder<List<ReportEntry>>(
            stream: _reports,
            builder: (context, snapshot) {
              final reports = snapshot.data ?? const <ReportEntry>[];

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _IncidentReportCard(
                    isExporting: _isExporting,
                    onExport: _exportIncidentReport,
                  ),
                  const SizedBox(height: 24),
                  AppSectionHeader(
                    title: 'All Reports',
                    subtitle: '${reports.length} received',
                  ),
                  const SizedBox(height: 16),
                  if (reports.isEmpty)
                    const EmptyState(
                      icon: Icons.description_outlined,
                      message: 'No reports submitted yet.',
                    )
                  else
                    Column(
                      children: [
                        for (final report in reports)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _AdminReportCard(
                              report: report,
                              onTap: () => _showReportDetails(context, report),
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
    );
  }

  void _showReportDetails(BuildContext context, ReportEntry report) {
    showDialog(
      context: context,
      builder: (context) => _ReportDetailsDialog(report: report),
    );
  }
}

Color _statusColor(String status) {
  switch (status) {
    case ReportEntry.statusInProgress:
      return const Color(0xFF2563EB);
    case ReportEntry.statusResolved:
      return const Color(0xFF22C55E);
    case ReportEntry.statusPending:
    default:
      return const Color(0xFFF5A623);
  }
}

String _statusLabel(String status) {
  switch (status) {
    case ReportEntry.statusInProgress:
      return 'In Progress';
    case ReportEntry.statusResolved:
      return 'Resolved';
    case ReportEntry.statusPending:
    default:
      return 'Pending';
  }
}

String _formatDateTime(DateTime dt) {
  final month = _monthNames[dt.month - 1];
  final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  final period = dt.hour < 12 ? 'AM' : 'PM';
  return '$month ${dt.day}, ${dt.year} · $hour:$minute $period';
}

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

typedef _IncidentSelection = ({
  List<LeakAlert> alerts,
  List<ReportEntry> reports,
});

/// Lists every sensor alert and resident report, newest first, and returns
/// the ones ticked.
class _IncidentPickerDialog extends StatefulWidget {
  final List<LeakAlert> alerts;
  final List<ReportEntry> reports;

  const _IncidentPickerDialog({required this.alerts, required this.reports});

  @override
  State<_IncidentPickerDialog> createState() => _IncidentPickerDialogState();
}

class _IncidentPickerDialogState extends State<_IncidentPickerDialog> {
  // Alert and report ids come from different collections, so each key is
  // prefixed with its kind.
  final Set<String> _selected = {};

  static String _alertKey(LeakAlert alert) => 'alert:${alert.key}';
  static String _reportKey(ReportEntry report) => 'report:${report.id}';

  List<LeakAlert> get _liveAlerts =>
      widget.alerts.where((a) => !a.isSimulated).toList();
  List<LeakAlert> get _simulatedAlerts =>
      widget.alerts.where((a) => a.isSimulated).toList();

  /// "Select all" never includes simulated incidents; they must be ticked
  /// one by one and are labelled SIMULATED in the report.
  List<String> get _allKeys => [
    ..._liveAlerts.map(_alertKey),
    ...widget.reports.map(_reportKey),
  ];

  void _toggle(String key, bool? checked) {
    setState(() {
      if (checked == true) {
        _selected.add(key);
      } else {
        _selected.remove(key);
      }
    });
  }

  void _toggleAll(bool? checked) {
    setState(() {
      _selected.clear();
      if (checked == true) _selected.addAll(_allKeys);
    });
  }

  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: ThemeColors.getTextSecondary(context),
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _option(
    BuildContext context, {
    required String key,
    required String title,
    required String subtitle,
  }) {
    return CheckboxListTile(
      value: _selected.contains(key),
      onChanged: (checked) => _toggle(key, checked),
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(title, style: const TextStyle(fontSize: 13.5)),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: ThemeColors.getTextSecondary(context),
          fontSize: 12,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _allKeys.length;
    final count = _selected.length;
    final allSelected = _allKeys.every(_selected.contains) && total > 0;
    return AlertDialog(
      title: const Text('Choose incidents to export'),
      contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: total + _simulatedAlerts.length == 0
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No sensor alerts or resident reports yet.'),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    value: allSelected,
                    onChanged: _toggleAll,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      'Select all ($total)',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        if (_liveAlerts.isNotEmpty) ...[
                          _sectionLabel(
                            context,
                            'Sensor alerts (${_liveAlerts.length})',
                          ),
                          for (final alert in _liveAlerts)
                            _option(
                              context,
                              key: _alertKey(alert),
                              title:
                                  '${alert.isLeakDetected ? 'Leak detected' : 'Suspect condition'}'
                                  ' · ${Helpers.formatDateTime(alert.triggeredAt)}',
                              subtitle:
                                  '${alert.segmentLabel} · '
                                  '${alert.isResolved ? 'Resolved' : 'Active'} · '
                                  '${alert.isDeviceIncident ? 'this device' : 'server record'}',
                            ),
                        ],
                        if (_simulatedAlerts.isNotEmpty) ...[
                          _sectionLabel(
                            context,
                            'Simulated incidents, not measurements (${_simulatedAlerts.length})',
                          ),
                          for (final alert in _simulatedAlerts)
                            _option(
                              context,
                              key: _alertKey(alert),
                              title:
                                  'SIMULATED · ${alert.isLeakDetected ? 'Leak detected' : 'Suspect condition'}'
                                  ' · ${Helpers.formatDateTime(alert.triggeredAt)}',
                              subtitle:
                                  '${alert.segmentLabel} · '
                                  '${alert.isResolved ? 'Resolved' : 'Active'}',
                            ),
                        ],
                        if (widget.reports.isNotEmpty) ...[
                          _sectionLabel(
                            context,
                            'Resident reports (${widget.reports.length})',
                          ),
                          for (final report in widget.reports)
                            _option(
                              context,
                              key: _reportKey(report),
                              title:
                                  '${report.typeLabel}'
                                  ' · ${Helpers.formatDateTime(report.submittedAt)}',
                              subtitle:
                                  '${report.location} · '
                                  '${_statusLabel(report.status)}',
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: count == 0
              ? null
              : () => Navigator.pop<_IncidentSelection>(context, (
                  alerts: [
                    for (final alert in widget.alerts)
                      if (_selected.contains(_alertKey(alert))) alert,
                  ],
                  reports: [
                    for (final report in widget.reports)
                      if (_selected.contains(_reportKey(report))) report,
                  ],
                )),
          child: Text(count == 0 ? 'Export PDF' : 'Export $count to PDF'),
        ),
      ],
    );
  }
}

class _IncidentReportCard extends StatelessWidget {
  final bool isExporting;
  final VoidCallback onExport;

  const _IncidentReportCard({
    required this.isExporting,
    required this.onExport,
  });

  @override
  Widget build(BuildContext context) {
    final primary = ThemeColors.getPrimary(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ThemeColors.getCardBackground(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ThemeColors.getBorderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.picture_as_pdf_outlined, color: primary, size: 22),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Leak Incident Report',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Choose the sensor alerts and resident reports to export, past or '
            'present. The PDF covers each one\'s location, readings, '
            'detection time, recommended action and resolution.',
            style: TextStyle(
              color: ThemeColors.getTextSecondary(context),
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: isExporting ? null : onExport,
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: isExporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.file_download_outlined, size: 18),
              label: Text(
                isExporting ? 'Preparing report...' : 'Export PDF',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminReportCard extends StatelessWidget {
  final ReportEntry report;
  final VoidCallback onTap;

  const _AdminReportCard({required this.report, required this.onTap});

  String get _timeAgo {
    final diff = DateTime.now().difference(report.submittedAt);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(report.status);
    return Material(
      color: ThemeColors.getCardBackground(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border(left: BorderSide(color: color, width: 3)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0F000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    report.type == ReportType.leak
                        ? Icons.water_drop_rounded
                        : Icons.plumbing_rounded,
                    size: 16,
                    color: ThemeColors.getTextSecondary(context),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${report.typeLabel} · ${report.location}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _statusLabel(report.status),
                      style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                report.description,
                style: TextStyle(
                  color: ThemeColors.getTextPrimary(context),
                  fontSize: 12.5,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              Text(
                _timeAgo,
                style: TextStyle(
                  color: ThemeColors.getTextSecondary(context),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportDetailsDialog extends StatefulWidget {
  final ReportEntry report;

  const _ReportDetailsDialog({required this.report});

  @override
  State<_ReportDetailsDialog> createState() => _ReportDetailsDialogState();
}

class _ReportDetailsDialogState extends State<_ReportDetailsDialog> {
  static const _statuses = [
    ReportEntry.statusPending,
    ReportEntry.statusInProgress,
    ReportEntry.statusResolved,
  ];

  /// The live document, so the dialog follows a change made elsewhere while
  /// it is open.
  late final Stream<ReportEntry?> _report = ReportService.instance.watchReport(
    widget.report.id,
  );

  late String _pendingStatus = widget.report.status;
  bool _isSaving = false;

  Future<void> _saveStatus(String reportId) async {
    setState(() => _isSaving = true);
    try {
      await ReportService.instance.updateReportStatus(reportId, _pendingStatus);
      if (mounted) Navigator.of(context).pop();
    } on ReportException catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      DialogHelper.showSnackbarError(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: StreamBuilder<ReportEntry?>(
            stream: _report,
            initialData: widget.report,
            builder: (context, snapshot) {
              // Keep dialog in sync if the underlying report changes elsewhere.
              final latest = snapshot.data ?? widget.report;

              final pillColor = _statusColor(_pendingStatus);
              final hasPendingChange = _pendingStatus != latest.status;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        latest.type == ReportType.leak
                            ? Icons.water_drop_rounded
                            : Icons.plumbing_rounded,
                        color: ThemeColors.getPrimary(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          latest.typeLabel,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                        splashRadius: 20,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Divider(height: 24),
                  _DetailRow(
                    icon: Icons.location_on_outlined,
                    label: 'Location',
                    value: latest.location,
                  ),
                  const SizedBox(height: 14),
                  _DetailRow(
                    icon: Icons.schedule_outlined,
                    label: 'Submitted',
                    value: _formatDateTime(latest.submittedAt),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Description',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: ThemeColors.getTextSecondary(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    latest.description,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: ThemeColors.getTextPrimary(context),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),

                  Row(
                    children: [
                      Text(
                        'Status',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ThemeColors.getTextSecondary(context),
                        ),
                      ),

                      const SizedBox(width: 8),

                      // Status dropdown
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: pillColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _pendingStatus,
                            isDense: true,
                            icon: Icon(
                              Icons.arrow_drop_down,
                              color: pillColor,
                              size: 18,
                            ),
                            style: TextStyle(
                              color: pillColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                            dropdownColor: ThemeColors.getCardBackground(
                              context,
                            ),
                            items: _statuses
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(_statusLabel(s)),
                                  ),
                                )
                                .toList(),
                            onChanged: (newStatus) {
                              if (newStatus == null) return;

                              setState(() {
                                _pendingStatus = newStatus;
                              });
                            },
                          ),
                        ),
                      ),

                      const Spacer(),

                      // Confirm button
                      ElevatedButton.icon(
                        onPressed: hasPendingChange && !_isSaving
                            ? () => _saveStatus(latest.id)
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ThemeColors.getPrimary(context),
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: ThemeColors.getPrimary(
                            context,
                          ).withValues(alpha: 0.35),
                          disabledForegroundColor: Colors.white70,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          minimumSize: const Size(0, 38),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        icon: const Icon(Icons.check_circle_outline, size: 16),
                        label: Text(
                          hasPendingChange ? 'Confirm' : 'No changes',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: ThemeColors.getTextSecondary(context)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: ThemeColors.getTextSecondary(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
