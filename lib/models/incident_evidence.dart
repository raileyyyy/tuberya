import '../core/detection/leak_classifier.dart';

/// The classification evidence stored with a device-generated incident, so
/// its detail view, history and PDF report show why it was raised.
class IncidentEvidence {
  const IncidentEvidence({
    required this.level,
    required this.availability,
    required this.headline,
    required this.reasons,
    required this.missingEvidence,
    required this.diagnostics,
    required this.readings,
    required this.thresholds,
    required this.inactiveHours,
    required this.algorithmVersion,
    required this.configVersion,
  });

  factory IncidentEvidence.fromClassification(Classification c) {
    final t = c.thresholds;
    return IncidentEvidence(
      level: c.level.name,
      availability: c.availability.name,
      headline: c.headline,
      reasons: List.unmodifiable(c.reasons),
      missingEvidence: List.unmodifiable(c.missingEvidence),
      diagnostics: List.unmodifiable(c.diagnostics),
      readings: c.readings,
      thresholds: Map.unmodifiable({
        'flow_absolute_tolerance_lpm': t.flowAbsoluteToleranceLpm,
        'flow_relative_tolerance': t.flowRelativeTolerance,
        'pressure_baseline_psi': t.pressureBaselinePsi,
        'pressure_drop_evidence_psi': t.pressureDropEvidencePsi,
        'vibration_evidence_m_s2': t.vibrationEvidenceMs2,
        'sensitivity': t.sensitivity,
      }),
      inactiveHours: c.inactiveHours,
      algorithmVersion: c.algorithmVersion,
      configVersion: c.configVersion,
    );
  }

  final String level;
  final String availability;
  final String headline;
  final List<String> reasons;
  final List<String> missingEvidence;
  final List<String> diagnostics;
  final EvaluatedReadings readings;
  final Map<String, double> thresholds;
  final bool inactiveHours;
  final String algorithmVersion;
  final String configVersion;

  Map<String, Object?> toJson() => {
    'level': level,
    'availability': availability,
    'headline': headline,
    'reasons': reasons,
    'missing_evidence': missingEvidence,
    'diagnostics': diagnostics,
    'readings': readings.toJson(),
    'thresholds': thresholds,
    'inactive_hours': inactiveHours,
    'algorithm_version': algorithmVersion,
    'config_version': configVersion,
  };

  static IncidentEvidence? fromJson(Object? value) {
    if (value is! Map) return null;
    final readings = EvaluatedReadings.fromJson(value['readings']);
    if (readings == null) return null;
    List<String> strings(Object? list) => [
      if (list is List)
        for (final item in list)
          if (item is String) item,
    ];
    final thresholds = value['thresholds'];
    return IncidentEvidence(
      level: value['level'] is String ? value['level'] as String : 'suspect',
      availability: value['availability'] is String
          ? value['availability'] as String
          : 'partial',
      headline: value['headline'] is String ? value['headline'] as String : '',
      reasons: strings(value['reasons']),
      missingEvidence: strings(value['missing_evidence']),
      diagnostics: strings(value['diagnostics']),
      readings: readings,
      thresholds: {
        if (thresholds is Map)
          for (final entry in thresholds.entries)
            if (entry.key is String && entry.value is num)
              entry.key as String: (entry.value as num).toDouble(),
      },
      inactiveHours: value['inactive_hours'] == true,
      algorithmVersion: value['algorithm_version'] is String
          ? value['algorithm_version'] as String
          : 'unknown',
      configVersion: value['config_version'] is String
          ? value['config_version'] as String
          : 'unknown',
    );
  }
}
