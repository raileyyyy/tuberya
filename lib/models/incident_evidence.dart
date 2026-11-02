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
    this.rule = 'unknown',
    this.triggeredRule,
    this.policyVersion = 'unknown',
    this.factors = const {},
  });

  /// [triggeredRule] is the leak rule that established the sustained
  /// condition, when one did (`V+T+F` or `V+T+F+P`).
  factory IncidentEvidence.fromClassification(
    Classification c, {
    LeakRule triggeredRule = LeakRule.none,
  }) {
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
        ...c.factorThresholds,
        'flow_consistency_absolute_lpm': t.flowAbsoluteToleranceLpm,
        'flow_consistency_relative': t.flowRelativeTolerance,
      }),
      inactiveHours: c.inactiveHours,
      algorithmVersion: c.algorithmVersion,
      configVersion: c.configVersion,
      rule: c.outcome.rule,
      triggeredRule: switch (triggeredRule) {
        LeakRule.hydraulicCorroborated =>
          DetectionOutcome.leakCorroborated.rule,
        LeakRule.flowSupported => DetectionOutcome.leakFlowSupported.rule,
        LeakRule.none => null,
      },
      policyVersion: c.policyVersion,
      factors: Map.unmodifiable({
        for (final f in c.evidence)
          f.modality.name: {
            'status': f.status.name,
            'value': f.value,
            'threshold': f.threshold,
            'unit': f.unit,
            'summary': f.summary,
          },
        'waveforms': c.vibration.toJson(),
      }),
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

  /// The factor combination of the classified reading, for example `V+T`.
  final String rule;

  /// The leak rule whose confirmation time was met, when one was.
  final String? triggeredRule;

  /// The vibration policy, baselines and calibration in force.
  final String policyVersion;

  /// Per-factor status, value and threshold, and the waveform evidence:
  /// baseline identity, recording identities and times, TDOA location and
  /// validation status.
  final Map<String, Object?> factors;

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
    'rule': rule,
    'triggered_rule': triggeredRule,
    'policy_version': policyVersion,
    'factors': factors,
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
    String text(String key, String fallback) =>
        value[key] is String ? value[key] as String : fallback;
    final thresholds = value['thresholds'];
    final factors = value['factors'];
    return IncidentEvidence(
      level: text('level', 'suspect'),
      availability: text('availability', 'partial'),
      headline: text('headline', ''),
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
      algorithmVersion: text('algorithm_version', 'unknown'),
      configVersion: text('config_version', 'unknown'),
      rule: text('rule', 'unknown'),
      triggeredRule: value['triggered_rule'] is String
          ? value['triggered_rule'] as String
          : null,
      policyVersion: text('policy_version', 'unknown'),
      factors: factors is Map
          ? {
              for (final entry in factors.entries)
                if (entry.key is String) entry.key as String: entry.value,
            }
          : const {},
    );
  }
}
