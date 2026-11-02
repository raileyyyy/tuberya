import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/leak_classifier.dart';
import 'package:tuberya/models/incident_evidence.dart';
import 'package:tuberya/models/leak_alert.dart';

import 'support/rig.dart';
import 'support/waveforms.dart';

void main() {
  Classification leakClassification() =>
      (Rig()..corroborated(4)).engine.snapshot.classification!;

  test('evidence keeps the rule, thresholds, baseline and recordings', () {
    final c = leakClassification();
    final evidence = IncidentEvidence.fromClassification(
      c,
      triggeredRule: LeakRule.hydraulicCorroborated,
    );
    final restored = IncidentEvidence.fromJson(evidence.toJson())!;
    expect(restored.rule, 'V+T+F+P');
    expect(restored.triggeredRule, 'V+T+F+P');
    expect(restored.policyVersion, c.policyVersion);
    expect(restored.thresholds['flow_min_imbalance_fraction'], 0.1);
    expect(restored.thresholds['max_secondary_peak_ratio'], 0.8);
    expect(restored.thresholds['location_tolerance_m'], 0.5);
    final waves = restored.factors['waveforms'] as Map;
    expect((waves['baseline'] as Map)['baseline_id'], 'bl-v2-test');
    expect((waves['baseline'] as Map)['accel_filter'], rigFilter);
    expect(waves['operating_condition'], rigCondition);
    expect(waves['tdoa_recordings'], hasLength(3));
    expect(waves['location_from_a_m'], closeTo(leakFromA, 0.1));
    expect(waves['tdoa_validation'], 'awaitingHardwareValidation');
    for (final factor in ['vibration', 'tdoa', 'flowBalance', 'pressureDrop']) {
      expect((restored.factors[factor] as Map)['status'], 'present');
    }
    expect((restored.factors['flowBalance'] as Map)['value'], closeTo(2, 1e-6));
  });

  test('evidence saved before the vibration-led policy still loads', () {
    final legacy = {
      'level': 'leakDetected',
      'availability': 'complete',
      'headline': 'old',
      'reasons': ['a'],
      'readings': {'observed_at': 1, 'timestamp_source': 'server'},
      'thresholds': {'pressure_baseline_psi': 70},
      'algorithm_version': 'differential-flow-v1',
      'config_version': 'cfg-00000000',
    };
    final restored = IncidentEvidence.fromJson(legacy)!;
    expect(restored.algorithmVersion, 'differential-flow-v1');
    expect(restored.rule, 'unknown');
    expect(restored.triggeredRule, isNull);
    expect(restored.factors, isEmpty);
  });

  test('a confirmed TDOA location persists with a local incident', () {
    final incident = LeakAlert(
      id: 'dev-1',
      pipeSegmentId: 'segment-1',
      segmentLabel: 'Main line',
      severity: 'leak_detected',
      triggeredAt: DateTime(2026, 11, 1, 2),
      status: LeakAlert.statusActive,
      explanation: '',
      suggestedAction: '',
      origin: AlertOrigin.device,
      distanceFromAMeters: 2.7,
    );
    final restored = LeakAlert.fromLocalJson(incident.toLocalJson())!;
    expect(restored.distanceFromAMeters, 2.7);
    expect(restored.locationHardwareValidated, isFalse);
    expect(restored.localizationDescription, contains('Awaiting hardware'));
    final none = LeakAlert.fromLocalJson(
      incident.copyWith().toLocalJson()..remove('distance_from_a_m'),
    )!;
    expect(none.hasTdoaEstimate, isFalse);
  });
}
