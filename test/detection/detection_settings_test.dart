import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/constants/monitoring_defaults.dart';
import 'package:tuberya/core/detection/household_time.dart';
import 'package:tuberya/models/detection_settings.dart';
import 'package:tuberya/services/config_service.dart';
import 'package:tuberya/services/mock_data_service.dart';

void main() {
  group('compatibility with saved configurations', () {
    test('an old document without a detection map uses the defaults', () {
      final config = ConfigService.detectionConfigFrom('household-1', {
        'inactive_start': '23:00',
        'inactive_end': '05:00',
        'boost_multiplier': 3.0,
        'is_enabled': true,
        'alert_thresholds': {
          'flow_suspect_lpm': 1.0,
          'flow_leak_lpm': 9.0,
          'pressure_baseline_psi': 45.0,
          'pressure_drop_suspect_psi': 8.0,
          'pressure_drop_leak_psi': 20.0,
          'vibration_suspect_m_s2': 0.6,
          'vibration_leak_m_s2': 1.5,
        },
      });
      // Legacy absolute-flow thresholds are not reinterpreted.
      expect(config.settings.flowAbsoluteToleranceLpm, 0.5);
      expect(config.settings.flowRelativeTolerance, 0.10);
      expect(
        config
            .thresholdsAt(DateTime.utc(2026, 10, 29, 2))
            .flowAbsoluteToleranceLpm,
        0.5,
      );
      // Pressure and vibration settings still apply.
      expect(config.thresholds.pressureBaseline, 45.0);
      expect(config.thresholds.vibrationSuspect, 0.6);
      expect(config.inactiveStartMinute, 23 * 60);
      expect(config.inactiveSensitivity, 3.0);
      expect(config.warnings, isEmpty);
    });

    test('saved detection settings round-trip through the document', () {
      const settings = DetectionSettings(
        flowAbsoluteToleranceLpm: 0.3,
        flowRelativeTolerance: 0.05,
        sustainedDuration: Duration(seconds: 45),
        continuityGap: Duration(seconds: 20),
        staleAfter: Duration(seconds: 40),
        rearmAfter: Duration(seconds: 120),
        settlingWindow: Duration(seconds: 10),
      );
      final parsed = DetectionSettings.fromDocument({
        'detection': settings.toDocument(),
      });
      expect(parsed.warning, isNull);
      expect(parsed.settings.toDocument(), settings.toDocument());
    });

    test('an invalid saved map falls back to defaults with a warning', () {
      for (final bad in <Object>[
        'nonsense',
        {'schema_version': 2},
        {
          ...DetectionSettings.defaults.toDocument(),
          'flow_relative_tolerance': 3.0,
        },
        {...DetectionSettings.defaults.toDocument(), 'sustained_seconds': 30.5},
      ]) {
        final parsed = DetectionSettings.fromDocument({'detection': bad});
        expect(parsed.warning, isNotNull, reason: '$bad');
        expect(
          parsed.settings.toDocument(),
          DetectionSettings.defaults.toDocument(),
        );
      }
    });

    test('invalid saved thresholds fall back to defaults with a warning', () {
      final config = ConfigService.detectionConfigFrom('household-1', {
        'alert_thresholds': {'pressure_drop_suspect_psi': -1},
      });
      expect(config.warnings, isNotEmpty);
      expect(config.thresholds.pressureDropSuspect, 10.0);
    });

    test('a disabled or empty inactive window never boosts', () {
      final config = ConfigService.detectionConfigFrom('household-1', {
        'inactive_start': '22:00',
        'inactive_end': '22:00',
        'is_enabled': true,
      });
      expect(config.inactiveHoursEnabled, isFalse);
    });

    test('validation enforces the documented ranges', () {
      expect(DetectionSettings.defaults.validate(), isNull);
      expect(
        DetectionSettings.defaults
            .copyWith(continuityGap: const Duration(seconds: 5))
            .validate(),
        isNotNull,
      );
      expect(
        DetectionSettings.defaults
            .copyWith(flowAbsoluteToleranceLpm: 0)
            .validate(),
        isNotNull,
      );
      expect(
        DetectionSettings.defaults
            .copyWith(timeZone: const HouseholdTimeZone('', Duration.zero))
            .validate(),
        isNotNull,
      );
    });
  });

  test('segment identifiers match the backend parity file', () {
    expect(MockDataService.defaultSegmentId, MonitoringDefaults.segmentId);
    expect(
      MockDataService.defaultSegmentLabel,
      MonitoringDefaults.segmentLabel,
    );
  });
}
