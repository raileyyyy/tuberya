import 'package:cloud_firestore/cloud_firestore.dart';

enum ReportType { leak, pipeRepair }

extension ReportTypeX on ReportType {
  String get label => this == ReportType.leak ? 'Leak Detected' : 'Pipe Repair';

  /// Stored value, kept snake_case to match the rest of the Firestore schema.
  String get wireValue => this == ReportType.leak ? 'leak' : 'pipe_repair';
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

  String get wireValue {
    switch (this) {
      case PipeIssueSubtype.burst:
        return 'burst';
      case PipeIssueSubtype.jointLeak:
        return 'joint_leak';
      case PipeIssueSubtype.valveMalfunction:
        return 'valve_malfunction';
      case PipeIssueSubtype.corrosion:
        return 'corrosion';
      case PipeIssueSubtype.other:
        return 'other';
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

  /// When and by whom an admin last changed [status]; null until then.
  final DateTime? updatedAt;
  final String? updatedBy;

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
    this.updatedAt,
    this.updatedBy,
  });

  String get typeLabel => type == ReportType.pipeRepair && pipeSubtype != null
      ? '${type.label} · ${pipeSubtype!.label}'
      : type.label;

  factory ReportEntry.fromDocument(String id, Map<String, dynamic> row) {
    return ReportEntry(
      id: id,
      type: _typeFromWire(row['type']),
      pipeSubtype: _subtypeFromWire(row['pipe_subtype']),
      location: row['location'] as String? ?? '',
      description: row['description'] as String? ?? '',
      submittedAt: _asDateTime(row['submitted_at']) ?? DateTime.now(),
      status: row['status'] as String? ?? statusPending,
      householdId: row['household_id'] as String?,
      reportedBy: row['reported_by'] as String?,
      updatedAt: _asDateTime(row['updated_at']),
      updatedBy: row['updated_by'] as String?,
    );
  }

  Map<String, dynamic> toDocument() {
    return {
      'type': type.wireValue,
      'pipe_subtype': pipeSubtype?.wireValue,
      'location': location,
      'description': description,
      'status': status,
    };
  }

  static ReportType _typeFromWire(Object? value) {
    return value == ReportType.pipeRepair.wireValue
        ? ReportType.pipeRepair
        : ReportType.leak;
  }

  static PipeIssueSubtype? _subtypeFromWire(Object? value) {
    for (final subtype in PipeIssueSubtype.values) {
      if (subtype.wireValue == value) return subtype;
    }
    return null;
  }

  static DateTime? _asDateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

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
    DateTime? updatedAt,
    String? updatedBy,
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
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }
}
