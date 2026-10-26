import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/tdoa/tdoa.dart';

/// NaN never equals itself, and the corrupted scenario contains NaN on
/// purpose, so compare it as a marker.
List<Object> _comparable(List<double> samples) => [
  for (final v in samples) v.isNaN ? 'NaN' : v,
];

void main() {
  test('recordings are deterministic', () {
    for (final scenario in TdoaSimulationScenario.values) {
      final first = TdoaSimulation.build(scenario).recording;
      final second = TdoaSimulation.build(scenario).recording;

      expect(_comparable(first.a.samples), _comparable(second.a.samples));
      expect(
        _comparable(first.b.samples),
        _comparable(second.b.samples),
        reason: scenario.name,
      );
    }
  });

  test('recordings are explicitly marked as simulated', () {
    for (final scenario in TdoaSimulationScenario.values) {
      final simulation = TdoaSimulation.build(scenario);

      expect(simulation.recording.isSimulated, isTrue);
      expect(simulation.recording.deviceId, 'simulator');
      expect(simulation.calibration.hardwareValidated, isFalse);
    }
  });

  test('the measurement time does not change the samples', () {
    final early = TdoaSimulation.build(
      TdoaSimulationScenario.sourceNearA,
      measuredAt: DateTime(2026, 1, 1),
    );
    final late = TdoaSimulation.build(
      TdoaSimulationScenario.sourceNearA,
      measuredAt: DateTime(2026, 10, 23, 9, 30),
    );

    expect(late.recording.measuredAt, DateTime(2026, 10, 23, 9, 30));
    expect(late.recording.a.samples, early.recording.a.samples);
  });

  test('samples are signed accelerations quantized like the MPU6050', () {
    final recording = TdoaSimulation.build(
      TdoaSimulationScenario.sourceAtMidpoint,
    ).recording;
    const lsb = TdoaSimulationParameters.lsbMetersPerSecondSquared;
    final mean =
        recording.a.samples.reduce((x, y) => x + y) / recording.sampleCount;

    expect(recording.a.samples.any((v) => v < mean), isTrue);
    expect(recording.a.samples.any((v) => v > mean), isTrue);
    for (final v in recording.a.samples.take(50)) {
      expect((v / lsb - (v / lsb).round()).abs(), lessThan(1e-6));
    }
  });

  group('every scenario behaves as designed', () {
    for (final scenario in TdoaSimulationScenario.values) {
      test(scenario.label, () {
        final simulation = TdoaSimulation.build(scenario);
        final result = const TdoaProcessor().analyzeRecording(
          simulation.recording,
          simulation.calibration,
        );

        if (simulation.expectsValidResult) {
          expect(result.isValid, isTrue, reason: '${result.rejections}');
          expect(
            result.distanceFromAMeters,
            closeTo(simulation.trueSourceFromAMeters!, 0.25),
          );
        } else {
          expect(result.isValid, isFalse);
          expect(
            result.rejections.map((r) => r.code),
            contains(simulation.expectedRejection),
            reason: '${result.rejections}',
          );
        }
      });
    }
  });
}
