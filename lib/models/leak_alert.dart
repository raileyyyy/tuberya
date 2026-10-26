import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/sensor_thresholds.dart';

class LeakAlert {
  static const String statusActive = 'active';
  static const String statusResolved = 'resolved';

  final String id;
  final String pipeSegmentId;
  final String segmentLabel;
  final String severity; // suspect | leak_detected
  final DateTime triggeredAt;
  final String status;
  final DateTime? resolvedAt;
  final double? tdoaLagMs;
  final String explanation;
  final String suggestedAction;
  final String? createdBy;
  final String? resolvedBy;

  const LeakAlert({
    required this.id,
    required this.pipeSegmentId,
    required this.segmentLabel,
    required this.severity,
    required this.triggeredAt,
    required this.status,
    this.resolvedAt,
    this.tdoaLagMs,
    required this.explanation,
    required this.suggestedAction,
    this.createdBy,
    this.resolvedBy,
  });

  /// Parses an `alerts/{id}` document written by the evaluateLeakAlerts
  /// Cloud Function (functions/src/alert_document.ts).
  ///
  /// Returns null when the document lacks a trigger time, so one bad row
  /// cannot break an alert list. Unknown severities read as "suspect" and
  /// unknown statuses as "active", so nothing is hidden or overstated.
  static LeakAlert? fromDocument(String id, Map<String, dynamic> row) {
    final triggeredAt = _asDateTime(row['triggered_at']);
    if (triggeredAt == null) return null;

    return LeakAlert(
      id: id,
      pipeSegmentId: row['pipe_segment_id'] as String? ?? '',
      segmentLabel: row['segment_label'] as String? ?? 'Monitored segment',
      severity: row['severity'] == SensorThresholds.statusLeakDetected
          ? SensorThresholds.statusLeakDetected
          : SensorThresholds.statusSuspect,
      triggeredAt: triggeredAt,
      status: row['status'] == statusResolved ? statusResolved : statusActive,
      resolvedAt: _asDateTime(row['resolved_at']),
      explanation: row['explanation'] as String? ?? '',
      suggestedAction: row['suggested_action'] as String? ?? '',
      createdBy: row['created_by'] as String?,
      resolvedBy: row['resolved_by'] as String?,
    );
  }

  static DateTime? _asDateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }

  bool get isActive => status == statusActive;
  bool get isResolved => status == statusResolved;
  bool get isLeakDetected => severity == SensorThresholds.statusLeakDetected;

  LeakAlert copyWith({
    String? id,
    String? pipeSegmentId,
    String? segmentLabel,
    String? severity,
    DateTime? triggeredAt,
    String? status,
    DateTime? resolvedAt,
    double? tdoaLagMs,
    String? explanation,
    String? suggestedAction,
    String? createdBy,
    String? resolvedBy,
  }) {
    return LeakAlert(
      id: id ?? this.id,
      pipeSegmentId: pipeSegmentId ?? this.pipeSegmentId,
      segmentLabel: segmentLabel ?? this.segmentLabel,
      severity: severity ?? this.severity,
      triggeredAt: triggeredAt ?? this.triggeredAt,
      status: status ?? this.status,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      tdoaLagMs: tdoaLagMs ?? this.tdoaLagMs,
      explanation: explanation ?? this.explanation,
      suggestedAction: suggestedAction ?? this.suggestedAction,
      createdBy: createdBy ?? this.createdBy,
      resolvedBy: resolvedBy ?? this.resolvedBy,
    );
  }
}
