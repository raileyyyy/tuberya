import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/sensor_thresholds.dart';
import '../core/detection/leak_classifier.dart';
import 'incident_evidence.dart';

/// Where an alert record lives.
enum AlertOrigin {
  /// Firestore `alerts`, written by the server function (not deployed).
  server,

  /// Created by this app's classifier and stored only on this device.
  device,
}

/// A leak alert or incident, from the server or from this device.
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

  final AlertOrigin origin;

  /// Live telemetry or simulation. Simulated records are always labelled
  /// and excluded from live analytics by default.
  final TelemetrySource source;
  final String? householdId;
  final DateTime? escalatedAt;

  /// The latest observation of the condition while the incident was open.
  final DateTime? lastObservedAt;

  /// Times the condition returned after recovery while still open.
  final int recurrenceCount;

  /// Classification evidence (device incidents only).
  final IncidentEvidence? evidence;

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
    this.origin = AlertOrigin.server,
    this.source = TelemetrySource.live,
    this.householdId,
    this.escalatedAt,
    this.lastObservedAt,
    this.recurrenceCount = 0,
    this.evidence,
  });

  /// Unique across origins, so the same record is never listed twice and
  /// server and device records never collide.
  String get key => '${origin.name}:$id';

  bool get isDeviceIncident => origin == AlertOrigin.device;
  bool get isSimulated => source == TelemetrySource.simulation;

  /// Parses an `alerts/{id}` document written by the evaluateLeakAlerts
  /// Cloud Function (functions/src/alert_document.ts).
  ///
  /// Returns null when the document lacks a trigger time, so one bad row
  /// cannot break an alert list. Optional fields of the wrong type are
  /// ignored rather than thrown on. Unknown severities read as "suspect"
  /// and unknown statuses as "active", so nothing is hidden or overstated.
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
      pipeSegmentId: _string(row['pipe_segment_id']) ?? '',
      segmentLabel: _string(row['segment_label']) ?? 'Monitored segment',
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
      explanation: _string(row['explanation']) ?? '',
      suggestedAction: _string(row['suggested_action']) ?? '',
      readings: AlertReadings.fromMap(row['readings']),
      createdBy: _string(row['created_by']),
      resolvedBy: _string(row['resolved_by']),
      householdId: _string(row['household_id']),
      escalatedAt: _asDateTime(row['escalated_at']),
      lastObservedAt: _asDateTime(row['last_triggered_at']),
    );
  }

  /// Device-local persistence (SharedPreferences JSON).
  Map<String, Object?> toLocalJson() => {
    'id': id,
    'pipe_segment_id': pipeSegmentId,
    'segment_label': segmentLabel,
    'severity': severity,
    'triggered_at': triggeredAt.millisecondsSinceEpoch,
    'status': status,
    'resolved_at': resolvedAt?.millisecondsSinceEpoch,
    'explanation': explanation,
    'suggested_action': suggestedAction,
    'readings': readings?.toMap(),
    'created_by': createdBy,
    'resolved_by': resolvedBy,
    'source': source.wireValue,
    'household_id': householdId,
    'escalated_at': escalatedAt?.millisecondsSinceEpoch,
    'last_observed_at': lastObservedAt?.millisecondsSinceEpoch,
    'recurrence_count': recurrenceCount,
    'evidence': evidence?.toJson(),
  };

  static LeakAlert? fromLocalJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final triggered = value['triggered_at'];
    if (id is! String || id.isEmpty || triggered is! int) return null;
    DateTime? time(Object? v) =>
        v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
    return LeakAlert(
      id: id,
      pipeSegmentId: _string(value['pipe_segment_id']) ?? '',
      segmentLabel: _string(value['segment_label']) ?? 'Monitored segment',
      severity: value['severity'] == SensorThresholds.statusLeakDetected
          ? SensorThresholds.statusLeakDetected
          : SensorThresholds.statusSuspect,
      triggeredAt: DateTime.fromMillisecondsSinceEpoch(triggered),
      status: value['status'] == statusResolved ? statusResolved : statusActive,
      resolvedAt: time(value['resolved_at']),
      explanation: _string(value['explanation']) ?? '',
      suggestedAction: _string(value['suggested_action']) ?? '',
      readings: AlertReadings.fromMap(value['readings']),
      createdBy: _string(value['created_by']),
      resolvedBy: _string(value['resolved_by']),
      origin: AlertOrigin.device,
      source: TelemetrySourceLabel.parse(value['source']),
      householdId: _string(value['household_id']),
      escalatedAt: time(value['escalated_at']),
      lastObservedAt: time(value['last_observed_at']),
      recurrenceCount: value['recurrence_count'] is int
          ? value['recurrence_count'] as int
          : 0,
      evidence: IncidentEvidence.fromJson(value['evidence']),
    );
  }

  static String? _string(Object? value) => value is String ? value : null;

  static double? _finiteNumber(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : null;

  /// The configured segment identity. Always available.
  String get segmentDescription =>
      'Monitored segment: $segmentLabel, between vibration Sensor A and Sensor B.';

  /// Whether a TDOA-supported location estimate exists for this record.
  bool get hasTdoaEstimate => distanceFromAMeters != null;

  /// The TDOA localization result, kept separate from the segment identity.
  String get localizationDescription {
    final distance = distanceFromAMeters;
    if (distance == null) {
      return 'TDOA localization unavailable: no compatible paired vibration '
          'recording. The alert identifies the segment only.';
    }
    final estimate =
        'TDOA estimate approximately ${distance.toStringAsFixed(2)} m from Sensor A';
    return locationHardwareValidated
        ? '$estimate (hardware-validated calibration).'
        : '$estimate. Awaiting hardware validation; not a validated location.';
  }

  /// Segment identity first, then the TDOA status.
  String get locationDescription =>
      '$segmentDescription $localizationDescription';

  String get originLabel => switch ((origin, source)) {
    (AlertOrigin.server, _) => 'Server alert record',
    (AlertOrigin.device, TelemetrySource.live) =>
      'Classified on this device (live telemetry)',
    (AlertOrigin.device, TelemetrySource.simulation) =>
      'SIMULATED — classified on this device from generated data',
  };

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
    AlertOrigin? origin,
    TelemetrySource? source,
    String? householdId,
    DateTime? escalatedAt,
    DateTime? lastObservedAt,
    int? recurrenceCount,
    IncidentEvidence? evidence,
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
      origin: origin ?? this.origin,
      source: source ?? this.source,
      householdId: householdId ?? this.householdId,
      escalatedAt: escalatedAt ?? this.escalatedAt,
      lastObservedAt: lastObservedAt ?? this.lastObservedAt,
      recurrenceCount: recurrenceCount ?? this.recurrenceCount,
      evidence: evidence ?? this.evidence,
    );
  }
}

/// The `readings` map stored on an alert: the sensor values in the frame
/// that raised or escalated it. A value the board did not report, such as
/// an unavailable pressure sensor, is null.
///
/// Server alerts store the firmware's short-window flow rates. Device
/// incidents store the interval-average flows the classifier used, with
/// [flowBasis] describing the interval.
class AlertReadings {
  final double? flowInLpm;
  final double? flowOutLpm;
  final double? pressurePsi;
  final double? vibrationARms;
  final double? vibrationBRms;
  final String? flowBasis;
  final DateTime? observedAt;

  const AlertReadings({
    this.flowInLpm,
    this.flowOutLpm,
    this.pressurePsi,
    this.vibrationARms,
    this.vibrationBRms,
    this.flowBasis,
    this.observedAt,
  });

  factory AlertReadings.fromEvaluated(EvaluatedReadings r) => AlertReadings(
    flowInLpm: r.inletLpm,
    flowOutLpm: r.outletLpm,
    pressurePsi: r.pressurePsi,
    vibrationARms: r.vibrationARmsMs2,
    vibrationBRms: r.vibrationBRmsMs2,
    flowBasis: r.flowBasis,
    observedAt: r.observedAt,
  );

  /// Signed inlet − outlet difference, when both flows are known.
  double? get flowDifferenceLpm =>
      flowInLpm == null || flowOutLpm == null ? null : flowInLpm! - flowOutLpm!;

  /// Null when [value] is not a map or holds no usable reading.
  static AlertReadings? fromMap(Object? value) {
    if (value is! Map) return null;
    final observed = value['observed_at'];
    final readings = AlertReadings(
      flowInLpm: LeakAlert._finiteNumber(value['flow_in_lpm']),
      flowOutLpm: LeakAlert._finiteNumber(value['flow_out_lpm']),
      pressurePsi: LeakAlert._finiteNumber(value['pressure_psi']),
      vibrationARms: LeakAlert._finiteNumber(value['vibration_a_rms_m_s2']),
      vibrationBRms: LeakAlert._finiteNumber(value['vibration_b_rms_m_s2']),
      flowBasis: LeakAlert._string(value['flow_basis']),
      observedAt: observed is int
          ? DateTime.fromMillisecondsSinceEpoch(observed)
          : LeakAlert._asDateTime(observed),
    );
    return readings.isEmpty ? null : readings;
  }

  Map<String, Object?> toMap() => {
    'flow_in_lpm': flowInLpm,
    'flow_out_lpm': flowOutLpm,
    'pressure_psi': pressurePsi,
    'vibration_a_rms_m_s2': vibrationARms,
    'vibration_b_rms_m_s2': vibrationBRms,
    'flow_basis': flowBasis,
    'observed_at': observedAt?.millisecondsSinceEpoch,
  };

  bool get isEmpty =>
      flowInLpm == null &&
      flowOutLpm == null &&
      pressurePsi == null &&
      vibrationARms == null &&
      vibrationBRms == null;
}
