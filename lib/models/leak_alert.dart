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
