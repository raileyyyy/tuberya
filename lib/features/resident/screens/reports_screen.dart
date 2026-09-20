import 'package:flutter/material.dart';

import '../../../models/report_entry.dart';
import '../../../services/report_service.dart';
import '../../../shared/layouts/resident_shell.dart';
import '../../../shared/widgets/app_section_header.dart';
import '../../../shared/widgets/app_content_card.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/app_header_banner.dart';

class ReportsScreen extends StatefulWidget {
  final VoidCallback? onBack;

  const ReportsScreen({super.key, this.onBack});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _locationController = TextEditingController();
  final _descriptionController = TextEditingController();

  ReportType _selectedType = ReportType.leak;
  PipeIssueSubtype? _selectedPipeSubtype;
  bool _isSubmitting = false;

  late final Stream<List<ReportEntry>> _myReports =
      ReportService.instance.watchMyReports();

  @override
  void dispose() {
    _locationController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedType == ReportType.pipeRepair &&
        _selectedPipeSubtype == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please specify the type of pipe issue')),
      );
      return;
    }

    final report = ReportEntry(
      id: '', // assigned by Firestore when the document is created
      type: _selectedType,
      pipeSubtype: _selectedType == ReportType.pipeRepair
          ? _selectedPipeSubtype
          : null,
      location: _locationController.text.trim(),
      description: _descriptionController.text.trim(),
      submittedAt: DateTime.now(),
    );

    setState(() => _isSubmitting = true);
    try {
      await ReportService.instance.submitReport(report);
      _locationController.clear();
      _descriptionController.clear();
      setState(() {
        _selectedType = ReportType.leak;
        _selectedPipeSubtype = null;
      });
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Report sent to admin')));
      }
    } on ReportException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    final cardTop = topInset + kAppHeaderContentHeight - kAppCardOverlap;

    return SizedBox.expand(
      child: Stack(
        children: [
          AppHeaderBanner(
            leading: AppHeaderBackButton(
              onPressed: widget.onBack ?? () => ResidentShell.switchTab(context, 0),
            ),
            title: 'Reports',
            subtitle: 'Report a leak or request a pipe repair',
          ),
          Positioned(
            top: cardTop,
            left: 0,
            right: 0,
            bottom: 0,
            child: AppContentCard(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppSectionHeader(
                        title: 'Report an Issue',
                        subtitle: 'This goes straight to the admin.',
                      ),
                      const SizedBox(height: 16),
                      _TypeSelector(
                        selected: _selectedType,
                        onChanged: (type) => setState(() {
                          _selectedType = type;
                          if (type == ReportType.leak) {
                            _selectedPipeSubtype = null;
                          }
                        }),
                      ),
                      if (_selectedType == ReportType.pipeRepair) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<PipeIssueSubtype>(
                          initialValue: _selectedPipeSubtype,
                          decoration: const InputDecoration(
                            labelText: 'Type of pipe issue',
                            prefixIcon: Icon(Icons.build_outlined),
                            border: OutlineInputBorder(),
                          ),
                          items: PipeIssueSubtype.values
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(s.label),
                                ),
                              )
                              .toList(),
                          onChanged: (s) =>
                              setState(() => _selectedPipeSubtype = s),
                          validator: (s) => s == null ? 'Required' : null,
                        ),
                      ],
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _locationController,
                        decoration: const InputDecoration(
                          labelText: 'Location',
                          hintText: 'e.g. Main line - Sensor A',
                          prefixIcon: Icon(Icons.location_on_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Required'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _descriptionController,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          hintText: 'Describe what you noticed...',
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Required'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _isSubmitting ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0B84A5),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                          icon: _isSubmitting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.send_rounded, size: 18),
                          label: Text(
                            _isSubmitting ? 'Sending...' : 'Send to Admin',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      StreamBuilder<List<ReportEntry>>(
                        stream: _myReports,
                        builder: (context, snapshot) {
                          final reports = snapshot.data ?? const <ReportEntry>[];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppSectionHeader(
                                title: 'My Reports',
                                subtitle: '${reports.length} submitted',
                              ),
                              const SizedBox(height: 12),
                              if (reports.isEmpty)
                                const EmptyState(
                                  icon: Icons.description_outlined,
                                  message: 'No reports yet',
                                )
                              else
                                ...reports.map((report) => _ReportCard(report: report)),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TypeSelector extends StatelessWidget {
  final ReportType selected;
  final ValueChanged<ReportType> onChanged;

  const _TypeSelector({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: ReportType.values.map((type) {
        final bool isSelected = type == selected;
        final icon = type == ReportType.leak
            ? Icons.water_drop_rounded
            : Icons.plumbing_rounded;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              right: type == ReportType.leak ? 8 : 0,
              left: type == ReportType.pipeRepair ? 8 : 0,
            ),
            child: InkWell(
              onTap: () => onChanged(type),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF0B84A5).withValues(alpha: 0.1)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected
                        ? const Color(0xFF0B84A5)
                        : const Color(0xFFE0E4E8),
                    width: isSelected ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      icon,
                      color: isSelected
                          ? const Color(0xFF0B84A5)
                          : Colors.black45,
                      size: 22,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      type.label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: isSelected
                            ? const Color(0xFF0B84A5)
                            : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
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

class _ReportCard extends StatelessWidget {
  final ReportEntry report;

  const _ReportCard({required this.report});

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
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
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
                color: Colors.black54,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${report.typeLabel} · ${report.location}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
            style: const TextStyle(color: Colors.black87, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          Text(
            _timeAgo,
            style: const TextStyle(color: Colors.black38, fontSize: 11),
          ),
        ],
      ),
    );
  }
} 