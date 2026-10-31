import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/tdoa/tdoa.dart';

import '../support/tdoa_simulation.dart';

// Illustrative geometry shared with the simulator: ±L/v = ±20 ms = ±20 samples.
const _spacing = 10.0;
const _speed = 500.0;
const _fs = 1000.0;

/// One sample of delay error moves the estimate by v / (2·fs) = 0.25 m.
const _oneSamplePosition = _speed / (2 * _fs);

const _processor = TdoaProcessor();

/// Deterministic white noise in [−0.5, 0.5).
List<double> _noise(int count, int seed) {
  var state = seed;
  return List.generate(count, (_) {
    state = (state * 48271) % 2147483647;
    return state / 2147483647 - 0.5;
  });
}

/// A and B carry the same noise, with B lagging A by exactly [lagSamples]:
/// `b[i + lag] == a[i]`.
({List<double> a, List<double> b}) _shifted(int lagSamples, {int n = 2048}) {
  final source = _noise(n + 200, 7);
  return (
    a: [for (var i = 0; i < n; i++) source[i + 100]],
    b: [for (var i = 0; i < n; i++) source[i + 100 - lagSamples]],
  );
}

TdoaResult _analyze(
  List<double>? a,
  List<double>? b, {
  double fs = _fs,
  double spacing = _spacing,
  double speed = _speed,
  double bias = 0,
  double offset = 0,
  TdoaProcessor processor = _processor,
}) => processor.analyze(
  samplesA: a,
  samplesB: b,
  sampleRateHz: fs,
  sensorSpacingMeters: spacing,
  propagationSpeedMetersPerSecond: speed,
  timingBiasSeconds: bias,
  channelStartOffsetSeconds: offset,
);

TdoaResult _simulate(
  TdoaSimulationScenario scenario, {
  double hiddenBias = 0,
  double calibratedBias = 0,
}) {
  final simulation = TdoaSimulation.build(
    scenario,
    hiddenTimingBiasSeconds: hiddenBias,
  );
  return _processor.analyzeRecording(
    simulation.recording,
    TdoaCalibration(
      sensorSpacingMeters: simulation.calibration.sensorSpacingMeters,
      propagationSpeedMetersPerSecond:
          simulation.calibration.propagationSpeedMetersPerSecond,
      timingBiasSeconds: calibratedBias,
    ),
  );
}

void main() {
  group('delay sign (delay = arrival at B − arrival at A)', () {
    test('B lagging A gives a positive delay and a source closer to A', () {
      final s = _shifted(6);
      final result = _analyze(s.a, s.b);

      expect(result.isValid, isTrue, reason: '${result.rejections}');
      expect(result.delaySeconds, closeTo(0.006, 0.05 / _fs));
      expect(result.distanceFromAMeters, lessThan(_spacing / 2));
    });

    test('A lagging B gives a negative delay and a source closer to B', () {
      final s = _shifted(-6);
      final result = _analyze(s.a, s.b);

      expect(result.isValid, isTrue, reason: '${result.rejections}');
      expect(result.delaySeconds, closeTo(-0.006, 0.05 / _fs));
      expect(result.distanceFromAMeters, greaterThan(_spacing / 2));
    });

    test('simulated sources follow the convention', () {
      final nearA = _simulate(TdoaSimulationScenario.sourceNearA);
      final middle = _simulate(TdoaSimulationScenario.sourceAtMidpoint);
      final nearB = _simulate(TdoaSimulationScenario.sourceNearB);

      expect(nearA.delaySeconds, isPositive);
      expect(middle.delaySeconds!.abs(), lessThan(1 / _fs));
      expect(nearB.delaySeconds, isNegative);
    });
  });

  group('position', () {
    test('applies distanceFromA = (L − v·delay) / 2', () {
      final s = _shifted(6);
      final result = _analyze(s.a, s.b);

      // 6 ms → (10 − 500 × 0.006) / 2 = 3.5 m from A, 6.5 m from B.
      expect(
        result.distanceFromAMeters,
        closeTo(3.5, 0.05 * _oneSamplePosition),
      );
      expect(
        result.distanceFromBMeters,
        closeTo(6.5, 0.05 * _oneSamplePosition),
      );
      expect(
        result.distanceFromAMeters,
        closeTo((_spacing - _speed * result.delaySeconds!) / 2, 1e-12),
      );
      expect(
        result.distanceFromAMeters! + result.distanceFromBMeters!,
        closeTo(_spacing, 1e-12),
      );
    });

    test('a zero delay places the source at the midpoint', () {
      final s = _shifted(0);
      final result = _analyze(s.a, s.b);

      expect(result.delaySeconds, closeTo(0, 0.05 / _fs));
      expect(result.distanceFromAMeters, closeTo(5, 0.05 * _oneSamplePosition));
    });

    test('recovers simulated sources along the segment within one sample', () {
      for (var x = 0.5; x < _spacing; x += 1.0) {
        final recording = TdoaSimulation.recording(
          sourceFromAMeters: x,
          seed: 40 + (x * 10).round(),
        );
        final result = _processor.analyzeRecording(
          recording,
          const TdoaCalibration(
            sensorSpacingMeters: _spacing,
            propagationSpeedMetersPerSecond: _speed,
          ),
        );

        expect(result.isValid, isTrue, reason: 'x=$x ${result.rejections}');
        expect(
          result.distanceFromAMeters,
          closeTo(x, _oneSamplePosition),
          reason: 'source at $x m',
        );
        final trueDelay = (_spacing - 2 * x) / _speed;
        expect(result.delaySeconds, closeTo(trueDelay, 1 / _fs));
      }
    });

    test('a source at a sensor is clamped onto it, not off the pipe', () {
      // Delay of exactly +L/v: the source is at (or beyond) Sensor A.
      final s = _shifted(20);
      final result = _analyze(s.a, s.b);

      expect(result.isValid, isTrue, reason: '${result.rejections}');
      expect(
        result.distanceFromAMeters,
        inInclusiveRange(0, _oneSamplePosition),
      );
      expect(result.distanceFromAMeters, greaterThanOrEqualTo(0));
    });
  });

  group('timing alignment', () {
    test('timing-bias correction removes a known systematic delay', () {
      // Hidden bias makes every measured delay 2 ms too long, shifting the
      // estimate v·2 ms / 2 = 0.5 m toward A.
      const bias = 0.002;
      const truth = 2.7;
      final uncorrected = _simulate(
        TdoaSimulationScenario.sourceNearA,
        hiddenBias: bias,
      );
      final corrected = _simulate(
        TdoaSimulationScenario.sourceNearA,
        hiddenBias: bias,
        calibratedBias: bias,
      );

      expect(uncorrected.distanceFromAMeters, closeTo(truth - 0.5, 0.1));
      expect(corrected.distanceFromAMeters, closeTo(truth, 0.1));
      expect(
        corrected.rawDelaySeconds! - corrected.delaySeconds!,
        closeTo(bias, 1e-12),
      );
      expect(
        corrected.rawDelaySeconds,
        closeTo(uncorrected.delaySeconds!, 1e-12),
      );
    });

    test('the bias shifts the physical search window with it', () {
      // A raw lag of +24 samples is outside ±20 without correction, but
      // with a 6 ms bias it is a corrected +18 ms, which is possible.
      final s = _shifted(24);
      expect(_analyze(s.a, s.b).isValid, isFalse);

      final corrected = _analyze(s.a, s.b, bias: 0.006);
      expect(corrected.isValid, isTrue, reason: '${corrected.rejections}');
      expect(corrected.delaySeconds, closeTo(0.018, 0.05 / _fs));
    });

    test('first-sample timestamps align the channels', () {
      // Same physical source, Sensor B read 3 ms after Sensor A. Ignoring
      // that offset would move the estimate by 0.75 m.
      Map<String, double> run(int offsetMicros) {
        final recording = TdoaSimulation.recording(
          sourceFromAMeters: 2.7,
          parameters: TdoaSimulationParameters(
            channelStartOffsetMicros: offsetMicros,
          ),
        );
        final result = _processor.analyzeRecording(
          recording,
          const TdoaCalibration(
            sensorSpacingMeters: _spacing,
            propagationSpeedMetersPerSecond: _speed,
          ),
        );
        expect(result.isValid, isTrue, reason: '${result.rejections}');
        return {
          'delay': result.delaySeconds!,
          'distance': result.distanceFromAMeters!,
        };
      }

      final aligned = run(0);
      final offset = run(3000);
      expect(offset['distance'], closeTo(aligned['distance']!, 0.05));
      expect(aligned['distance'], closeTo(2.7, 0.1));
    });
  });

  group('preprocessing and correlation', () {
    test('removes each channel mean, so static offsets do not matter', () {
      final s = _shifted(6);
      final base = _analyze(s.a, s.b);
      final offsetB = _analyze(s.a, [for (final v in s.b) v + 100]);

      expect(offsetB.delaySeconds, closeTo(base.delaySeconds!, 1e-12));
      expect(offsetB.correlationScore, closeTo(base.correlationScore!, 1e-9));
    });

    test('is insensitive to amplitude differences between sensors', () {
      final s = _shifted(-4);
      final base = _analyze(s.a, s.b);
      final quieterB = _analyze(s.a, [for (final v in s.b) v * 0.01]);

      expect(quieterB.delaySeconds, closeTo(base.delaySeconds!, 1e-12));
      expect(quieterB.correlationScore, closeTo(base.correlationScore!, 1e-9));
    });

    test('searches only physically possible delays', () {
      final s = _shifted(3);
      final d = _analyze(s.a, s.b).diagnostics!;

      expect(d.maxPhysicalDelaySeconds, closeTo(_spacing / _speed, 1e-12));
      expect(d.searchLagMin! / _fs, lessThanOrEqualTo(-_spacing / _speed));
      expect(d.searchLagMax! / _fs, greaterThanOrEqualTo(_spacing / _speed));
      // Guard of a few samples only; never the whole recording.
      expect(d.searchLagMax! - d.searchLagMin!, lessThan(50));
      expect(
        d.correlationByLag,
        hasLength(d.searchLagMax! - d.searchLagMin! + 1),
      );
    });

    test('correlation scores stay within −1 and 1', () {
      final s = _shifted(5);
      final d = _analyze(s.a, s.b).diagnostics!;
      for (final r in d.correlationByLag.whereType<double>()) {
        expect(r, inInclusiveRange(-1, 1));
      }
    });
  });

  group('rejections', () {
    final valid = _shifted(6);

    void expectRejected(TdoaResult result, TdoaRejectionCode code) {
      expect(result.isValid, isFalse);
      expect(
        result.rejections.map((r) => r.code),
        contains(code),
        reason: '${result.rejections}',
      );
      // A rejected result never exposes a position.
      expect(result.delaySeconds, isNull);
      expect(result.distanceFromAMeters, isNull);
      expect(result.distanceFromBMeters, isNull);
      for (final r in result.rejections) {
        expect(r.message, isNotEmpty);
      }
    }

    test('missing recordings', () {
      expectRejected(_analyze(null, valid.b), TdoaRejectionCode.missingData);
      expectRejected(
        _analyze(valid.a, const []),
        TdoaRejectionCode.missingData,
      );
      expect(
        _analyze(null, null).rejections.map((r) => r.sensor),
        containsAll([TdoaSensor.a, TdoaSensor.b]),
      );
    });

    test('malformed recordings', () {
      final withNan = List<double>.of(valid.a)..[10] = double.nan;
      expectRejected(
        _analyze(withNan, valid.b),
        TdoaRejectionCode.malformedData,
      );

      final withInfinity = List<double>.of(valid.b)..[3] = double.infinity;
      expectRejected(
        _analyze(valid.a, withInfinity),
        TdoaRejectionCode.malformedData,
      );

      expectRejected(
        _analyze(valid.a, valid.b.sublist(0, 2000)),
        TdoaRejectionCode.malformedData,
      );
    });

    test('flat recordings have no energy and never divide by zero', () {
      final flat = List<double>.filled(2048, 9.80665);
      final result = _analyze(flat, flat);

      expectRejected(result, TdoaRejectionCode.insufficientSignalEnergy);
      expect(result.rejections, hasLength(2));
      expect(result.correlationScore, isNull);
    });

    test('zero-energy protection holds even with a zero threshold', () {
      final flat = List<double>.filled(2048, 9.80665);
      final result = _analyze(
        valid.a,
        flat,
        processor: const TdoaProcessor(
          thresholds: TdoaThresholds(minSignalRmsMetersPerSecondSquared: 0),
        ),
      );

      expectRejected(result, TdoaRejectionCode.insufficientSignalEnergy);
    });

    test('signal below the configured energy floor', () {
      final quiet = [for (final v in valid.b) v * 1e-4];
      final result = _analyze(valid.a, quiet);

      expectRejected(result, TdoaRejectionCode.insufficientSignalEnergy);
      expect(result.rejections.single.sensor, TdoaSensor.b);
    });

    test('invalid timing', () {
      expectRejected(
        _analyze(valid.a, valid.b, fs: 0),
        TdoaRejectionCode.invalidTiming,
      );
      expectRejected(
        _analyze(valid.a, valid.b, fs: double.nan),
        TdoaRejectionCode.invalidTiming,
      );
      expectRejected(
        _analyze(valid.a, valid.b, offset: 0.04),
        TdoaRejectionCode.invalidTiming,
      );
      expectRejected(
        _analyze(valid.a, valid.b, offset: double.infinity),
        TdoaRejectionCode.invalidTiming,
      );
    });

    test(
      'the firmware\'s current 50 Hz rate is too slow for this geometry',
      () {
        // tuberya_final.ino samples every 20 ms; ±20 ms spans one sample.
        final result = _analyze(valid.a, valid.b, fs: 50);

        expectRejected(result, TdoaRejectionCode.invalidTiming);
        expect(result.rejections.single.message, contains('Sample faster'));
      },
    );

    test('invalid configuration', () {
      for (final spacing in [0.0, -1.0, double.nan]) {
        expectRejected(
          _analyze(valid.a, valid.b, spacing: spacing),
          TdoaRejectionCode.invalidConfiguration,
        );
      }
      for (final speed in [0.0, -300.0, double.infinity]) {
        expectRejected(
          _analyze(valid.a, valid.b, speed: speed),
          TdoaRejectionCode.invalidConfiguration,
        );
      }
      expectRejected(
        _analyze(valid.a, valid.b, bias: double.nan),
        TdoaRejectionCode.invalidConfiguration,
      );
      expectRejected(
        _analyze(
          valid.a,
          valid.b,
          processor: const TdoaProcessor(
            thresholds: TdoaThresholds(maxSecondaryPeakRatio: 1.5),
          ),
        ),
        TdoaRejectionCode.invalidConfiguration,
      );
    });

    test('recording too short for the physical delay window', () {
      final s = _shifted(2, n: 64);
      expectRejected(_analyze(s.a, s.b), TdoaRejectionCode.insufficientOverlap);
    });

    test('uncorrelated noise', () {
      expectRejected(
        _analyze(_noise(2048, 11), _noise(2048, 12345)),
        TdoaRejectionCode.lowCorrelation,
      );
    });

    test('periodic signals give ambiguous peaks', () {
      expectRejected(
        _simulate(TdoaSimulationScenario.periodicHum),
        TdoaRejectionCode.ambiguousPeak,
      );
    });

    test('a delay past the window edge is outside the physical range', () {
      // True speed 420 m/s instead of the assumed 500: a source 0.2 m from A
      // produces 22.9 ms, beyond the 20 ms limit and the 2-sample guard.
      final recording = TdoaSimulation.recording(
        sourceFromAMeters: 0.2,
        truePropagationSpeedMetersPerSecond: 420,
      );
      expectRejected(
        _processor.analyzeRecording(
          recording,
          const TdoaCalibration(
            sensorSpacingMeters: _spacing,
            propagationSpeedMetersPerSecond: _speed,
          ),
        ),
        TdoaRejectionCode.peakAtSearchBoundary,
      );
    });

    test('a delay just beyond spacing ÷ speed is physically impossible', () {
      final result = _simulate(TdoaSimulationScenario.impossibleDelay);

      expectRejected(result, TdoaRejectionCode.physicallyImpossible);
      // The correlation itself was strong: the problem is the geometry.
      expect(result.correlationScore, greaterThan(0.8));
      expect(
        result.diagnostics!.candidateDelaySeconds!.abs(),
        greaterThan(_spacing / _speed),
      );
    });

    test('rejected results still report the correlation score', () {
      final result = _simulate(TdoaSimulationScenario.uncorrelatedNoise);

      expect(result.isValid, isFalse);
      expect(result.correlationScore, isNotNull);
      expect(result.correlationScore, lessThan(0.5));
    });
  });

  group('thresholds', () {
    test('defaults are flagged provisional', () {
      expect(TdoaThresholds.provisional.isProvisional, isTrue);
      expect(const TdoaThresholds().isProvisional, isTrue);
      expect(TdoaThresholds.provisional.validate(), isNull);
    });

    test('are configurable', () {
      final s = _shifted(6);
      expect(_analyze(s.a, s.b).isValid, isTrue);

      final strict = _analyze(
        s.a,
        s.b,
        processor: const TdoaProcessor(
          thresholds: TdoaThresholds(minCorrelationScore: 1.0),
        ),
      );
      expect(strict.hasRejection(TdoaRejectionCode.lowCorrelation), isTrue);
    });

    test('overrides stay provisional unless marked validated', () {
      final override = TdoaThresholds.fromMap({'min_correlation_score': 0.7});
      expect(override.minCorrelationScore, 0.7);
      expect(override.maxSecondaryPeakRatio, 0.8);
      expect(override.isProvisional, isTrue);

      expect(
        TdoaThresholds.fromMap({'validated': true}).isProvisional,
        isFalse,
      );
    });
  });

  group('recording metadata', () {
    final simulation = TdoaSimulation.build(TdoaSimulationScenario.sourceNearA);
    final calibration = simulation.calibration;
    final recording = simulation.recording;

    TdoaRecordingPair copy({TdoaChannel? b, int dropped = 0}) =>
        TdoaRecordingPair(
          recordingId: recording.recordingId,
          measuredAt: recording.measuredAt,
          sampleRateHz: recording.sampleRateHz,
          clock: recording.clock,
          droppedSamples: dropped,
          a: recording.a,
          b: b ?? recording.b,
        );

    test('dropped samples invalidate the timing', () {
      final result = _processor.analyzeRecording(copy(dropped: 3), calibration);
      expect(result.hasRejection(TdoaRejectionCode.invalidTiming), isTrue);
    });

    test('channels must record the same axis', () {
      final result = _processor.analyzeRecording(
        copy(
          b: TdoaChannel(
            sensorId: recording.b.sensorId,
            axis: 'x',
            firstSampleMicros: recording.b.firstSampleMicros,
            samples: recording.b.samples,
          ),
        ),
        calibration,
      );
      expect(result.hasRejection(TdoaRejectionCode.malformedData), isTrue);
    });

    test('a channel without a timestamp cannot be aligned', () {
      final result = _processor.analyzeRecording(
        copy(
          b: TdoaChannel(
            sensorId: recording.b.sensorId,
            axis: recording.b.axis,
            samples: recording.b.samples,
          ),
        ),
        calibration,
      );
      expect(result.hasRejection(TdoaRejectionCode.invalidTiming), isTrue);
    });

    test('an unavailable sensor is reported once, specifically', () {
      final result = _processor.analyzeRecording(
        copy(
          b: const TdoaChannel(
            sensorId: 'mpu6050_b',
            available: false,
            samples: [],
          ),
        ),
        calibration,
      );
      final missing = result.rejections
          .where((r) => r.code == TdoaRejectionCode.missingData)
          .toList();
      expect(missing, hasLength(1));
      expect(missing.single.sensor, TdoaSensor.b);
      expect(missing.single.message, contains('unavailable'));
    });
  });
}
