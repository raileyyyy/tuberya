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
  final double? distanceFromAMeters;
  final bool locationHardwareValidated;
  final String explanation;
  final String suggestedAction;

  /// The sensor frame that raised the alert, or last escalated it.
  final AlertReadings? readings;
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
    this.distanceFromAMeters,
    this.locationHardwareValidated = false,
    required this.explanation,
    required this.suggestedAction,
    this.readings,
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
    final location = row['location_estimate'];
    final candidate = location is Map && location['kind'] == 'tdoa'
        ? _finiteNumber(location['distance_from_a_m'])
        : null;
    final length = location is Map
        ? _finiteNumber(location['segment_length_m'])
        : null;
    final distance =
        candidate != null &&
            length != null &&
            length > 0 &&
            candidate >= 0 &&
            candidate <= length
        ? candidate
        : null;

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
      tdoaLagMs: _finiteNumber(row['tdoa_lag_ms']),
      distanceFromAMeters: distance,
      locationHardwareValidated:
          distance != null &&
          location is Map &&
          location['hardware_validated'] == true,
      explanation: row['explanation'] as String? ?? '',
      suggestedAction: row['suggested_action'] as String? ?? '',
      readings: AlertReadings.fromMap(row['readings']),
      createdBy: row['created_by'] as String?,
      resolvedBy: row['resolved_by'] as String?,
    );
  }

  static double? _finiteNumber(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  String get locationDescription => distanceFromAMeters == null
      ? '$segmentLabel — segment only; precise location unavailable.'
      : 'Approximately ${distanceFromAMeters!.toStringAsFixed(2)} m from Sensor A along $segmentLabel.';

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
    double? distanceFromAMeters,
    bool? locationHardwareValidated,
    String? explanation,
    String? suggestedAction,
    AlertReadings? readings,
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
      distanceFromAMeters: distanceFromAMeters ?? this.distanceFromAMeters,
      locationHardwareValidated:
          locationHardwareValidated ?? this.locationHardwareValidated,
      explanation: explanation ?? this.explanation,
      suggestedAction: suggestedAction ?? this.suggestedAction,
      readings: readings ?? this.readings,
      createdBy: createdBy ?? this.createdBy,
      resolvedBy: resolvedBy ?? this.resolvedBy,
    );
  }
}

/// The `readings` map the Cloud Function stores on an alert: the sensor
/// values in the frame that raised or escalated it. A value the board did
/// not report, such as an unavailable pressure sensor, is null.
class AlertReadings {
  final double? flowInLpm;
  final double? flowOutLpm;
  final double? pressurePsi;
  final double? vibrationARms;
  final double? vibrationBRms;

  const AlertReadings({
    this.flowInLpm,
    this.flowOutLpm,
    this.pressurePsi,
    this.vibrationARms,
    this.vibrationBRms,
  });

  /// Null when [value] is not a map or holds no usable reading.
  static AlertReadings? fromMap(Object? value) {
    if (value is! Map) return null;
    final readings = AlertReadings(
      flowInLpm: LeakAlert._finiteNumber(value['flow_in_lpm']),
      flowOutLpm: LeakAlert._finiteNumber(value['flow_out_lpm']),
      pressurePsi: LeakAlert._finiteNumber(value['pressure_psi']),
      vibrationARms: LeakAlert._finiteNumber(value['vibration_a_rms_m_s2']),
      vibrationBRms: LeakAlert._finiteNumber(value['vibration_b_rms_m_s2']),
    );
    return readings.isEmpty ? null : readings;
  }

  bool get isEmpty =>
      flowInLpm == null &&
      flowOutLpm == null &&
      pressurePsi == null &&
      vibrationARms == null &&
      vibrationBRms == null;
}
