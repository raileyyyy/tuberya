enum ReportType { leak, pipeRepair }

extension ReportTypeX on ReportType {
  String get label => this == ReportType.leak ? 'Leak Detected' : 'Pipe Repair';
}

enum PipeIssueSubtype { burst, jointLeak, valveMalfunction, corrosion, other }

extension PipeIssueSubtypeX on PipeIssueSubtype {
  String get label {
    switch (this) {
      case PipeIssueSubtype.burst:
        return 'Pipe Burst';
      case PipeIssueSubtype.jointLeak:
        return 'Joint Leak';
      case PipeIssueSubtype.valveMalfunction:
        return 'Valve Malfunction';
      case PipeIssueSubtype.corrosion:
        return 'Corrosion / Rust';
      case PipeIssueSubtype.other:
        return 'Other';
    }
  }
}

class ReportEntry {
  static const String statusPending = 'pending';
  static const String statusInProgress = 'in_progress';
  static const String statusResolved = 'resolved';

  final String id;
  final ReportType type;
  final PipeIssueSubtype? pipeSubtype;
  final String location;
  final String description;
  final DateTime submittedAt;
  final String status;
  final String? householdId;
  final String? reportedBy;

  const ReportEntry({
    required this.id,
    required this.type,
    this.pipeSubtype,
    required this.location,
    required this.description,
    required this.submittedAt,
    this.status = statusPending,
    this.householdId,
    this.reportedBy,
  });

  String get typeLabel => type == ReportType.pipeRepair && pipeSubtype != null
      ? '${type.label} · ${pipeSubtype!.label}'
      : type.label;

  ReportEntry copyWith({
    String? id,
    ReportType? type,
    PipeIssueSubtype? pipeSubtype,
    String? location,
    String? description,
    DateTime? submittedAt,
    String? status,
    String? householdId,
    String? reportedBy,
  }) {
    return ReportEntry(
      id: id ?? this.id,
      type: type ?? this.type,
      pipeSubtype: pipeSubtype ?? this.pipeSubtype,
      location: location ?? this.location,
      description: description ?? this.description,
      submittedAt: submittedAt ?? this.submittedAt,
      status: status ?? this.status,
      householdId: householdId ?? this.householdId,
      reportedBy: reportedBy ?? this.reportedBy,
    );
  }
}