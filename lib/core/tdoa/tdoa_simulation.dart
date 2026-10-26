/// Deterministic simulated recordings for exercising TDOA before hardware
/// testing.
///
/// SIMULATION ONLY. Every number here (spacing, wave speed, noise, signal
/// band, attenuation) is an illustrative value picked so the scenarios are
/// easy to reason about. None describes the TuBerya rig, none is a
/// calibration, and simulated recordings are never written to or mixed with
/// live measurements.
library;

import 'dart:math' as math;

import 'tdoa_config.dart';
import 'tdoa_recording.dart';
import 'tdoa_result.dart';

/// Illustrative parameters for the simulated pipe and sensors.
class TdoaSimulationParameters {
  const TdoaSimulationParameters({
    this.sensorSpacingMeters = 10.0,
    this.propagationSpeedMetersPerSecond = 500.0,
    this.sampleRateHz = 1000.0,
    this.sampleCount = 2048,
    this.sourceRms = 0.05,
    this.noiseRms = 0.01,
    this.channelStartOffsetMicros = 400,
  });

  /// Illustrative only: chosen so ±spacing/speed spans ±20 samples.
  final double sensorSpacingMeters;
  final double propagationSpeedMetersPerSecond;

  /// 1 kHz is the MPU6050's accelerometer output rate; 2048 samples is a
  /// ~2 s capture.
  final double sampleRateHz;
  final int sampleCount;

  /// RMS of the simulated leak vibration at the source, and of each
  /// sensor's independent noise, in m/s².
  final double sourceRms;
  final double noiseRms;

  /// Sensor B is read just after Sensor A in each sampling loop. The offset
  /// is recorded in the timestamps, as the data contract requires.
  final int channelStartOffsetMicros;

  /// One count at ±4 g, used to quantize like the real accelerometer.
  static const double lsbMetersPerSecondSquared = 9.80665 / 8192;
}

enum TdoaSimulationScenario {
  sourceNearA(
    'Source closer to A',
    'Broadband leak-like vibration 2.70 m from Sensor A.',
  ),
  sourceAtMidpoint(
    'Source at midpoint',
    'Broadband vibration exactly halfway between the sensors.',
  ),
  sourceNearB(
    'Source closer to B',
    'Broadband vibration 7.60 m from Sensor A (2.40 m from B).',
  ),
  uncorrelatedNoise(
    'Noise only',
    'Each sensor records independent noise with no common source.',
  ),
  periodicHum(
    'Periodic hum',
    'A steady 100 Hz tone (like a pump) reaches both sensors, so several '
        'delays fit equally well.',
  ),
  flatSensorB(
    'Flat Sensor B',
    'Sensor B returns a constant reading, as a stuck or detached sensor would.',
  ),
  missingSensorB(
    'Sensor B missing',
    'Sensor B was unavailable during capture.',
  ),
  corruptedSamples(
    'Corrupted samples',
    'The recording contains non-finite values.',
  ),
  misalignedTiming(
    'Misaligned timing',
    'Sensor B started recording 40 ms after Sensor A, outside one '
        'acquisition loop.',
  ),
  impossibleDelay(
    'Impossible delay',
    'The true wave speed is slower than the calibration assumes, so the '
        'delay exceeds spacing ÷ speed.',
  );

  const TdoaSimulationScenario(this.label, this.description);
  final String label;
  final String description;
}

/// A simulated recording together with what it should produce.
class TdoaSimulationCase {
  const TdoaSimulationCase({
    required this.scenario,
    required this.recording,
    required this.calibration,
    required this.parameters,
    this.trueSourceFromAMeters,
    this.expectedRejection,
  });

  final TdoaSimulationScenario scenario;
  final TdoaRecordingPair recording;

  /// The simulation's own calibration (illustrative values, never validated).
  final TdoaCalibration calibration;
  final TdoaSimulationParameters parameters;

  /// Where the simulated source really is. Known only in simulation.
  final double? trueSourceFromAMeters;

  /// The rejection this scenario is designed to trigger, or null when it
  /// should produce a valid location.
  final TdoaRejectionCode? expectedRejection;

  bool get expectsValidResult => expectedRejection == null;
}

class TdoaSimulation {
  TdoaSimulation._();

  /// Builds the recording for [scenario]. The same arguments always give
  /// the same samples.
  ///
  /// [hiddenTimingBiasSeconds] adds a systematic delay error the metadata
  /// does not reveal, for testing timing-bias correction: the measured
  /// delay becomes `true delay + hiddenTimingBiasSeconds`.
  static TdoaSimulationCase build(
    TdoaSimulationScenario scenario, {
    TdoaSimulationParameters parameters = const TdoaSimulationParameters(),
    DateTime? measuredAt,
    double hiddenTimingBiasSeconds = 0.0,
  }) {
    final p = parameters;
    final time = measuredAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final seed = 1000 + scenario.index;
    final calibration = TdoaCalibration(
      sensorSpacingMeters: p.sensorSpacingMeters,
      propagationSpeedMetersPerSecond: p.propagationSpeedMetersPerSecond,
    );

    TdoaSimulationCase located(double fromA) => TdoaSimulationCase(
      scenario: scenario,
      parameters: p,
      calibration: calibration,
      trueSourceFromAMeters: fromA,
      recording: recording(
        sourceFromAMeters: fromA,
        parameters: p,
        seed: seed,
        measuredAt: time,
        id: 'sim-${scenario.name}',
        hiddenTimingBiasSeconds: hiddenTimingBiasSeconds,
      ),
    );

    TdoaSimulationCase rejected(
      TdoaRecordingPair recording,
      TdoaRejectionCode code, {
      double? fromA,
    }) => TdoaSimulationCase(
      scenario: scenario,
      parameters: p,
      calibration: calibration,
      recording: recording,
      trueSourceFromAMeters: fromA,
      expectedRejection: code,
    );

    switch (scenario) {
      case TdoaSimulationScenario.sourceNearA:
        return located(2.7);
      case TdoaSimulationScenario.sourceAtMidpoint:
        return located(p.sensorSpacingMeters / 2);
      case TdoaSimulationScenario.sourceNearB:
        return located(7.6);
      case TdoaSimulationScenario.uncorrelatedNoise:
        return rejected(
          recording(
            sourceFromAMeters: null,
            parameters: TdoaSimulationParameters(
              sensorSpacingMeters: p.sensorSpacingMeters,
              propagationSpeedMetersPerSecond:
                  p.propagationSpeedMetersPerSecond,
              sampleRateHz: p.sampleRateHz,
              sampleCount: p.sampleCount,
              noiseRms: p.sourceRms,
              channelStartOffsetMicros: p.channelStartOffsetMicros,
            ),
            seed: seed,
            measuredAt: time,
            id: 'sim-${scenario.name}',
          ),
          TdoaRejectionCode.lowCorrelation,
        );
      case TdoaSimulationScenario.periodicHum:
        return rejected(
          _synthesize(
            sourceFromAMeters: 3.0,
            parameters: p,
            seed: seed,
            measuredAt: time,
            id: 'sim-${scenario.name}',
            source: _Tone(frequencyHz: 100, rms: p.sourceRms),
          ),
          TdoaRejectionCode.ambiguousPeak,
          fromA: 3.0,
        );
      case TdoaSimulationScenario.flatSensorB:
        final base = recording(
          sourceFromAMeters: 4.0,
          parameters: p,
          seed: seed,
          measuredAt: time,
          id: 'sim-${scenario.name}',
        );
        return rejected(
          _withB(base, samples: List.filled(p.sampleCount, _quantize(9.71))),
          TdoaRejectionCode.insufficientSignalEnergy,
          fromA: 4.0,
        );
      case TdoaSimulationScenario.missingSensorB:
        final base = recording(
          sourceFromAMeters: 4.0,
          parameters: p,
          seed: seed,
          measuredAt: time,
          id: 'sim-${scenario.name}',
        );
        return rejected(
          _withB(base, samples: const [], available: false),
          TdoaRejectionCode.missingData,
          fromA: 4.0,
        );
      case TdoaSimulationScenario.corruptedSamples:
        final base = recording(
          sourceFromAMeters: 4.0,
          parameters: p,
          seed: seed,
          measuredAt: time,
          id: 'sim-${scenario.name}',
        );
        final samples = List<double>.of(base.b.samples);
        samples[100] = double.nan;
        samples[101] = double.infinity;
        return rejected(
          _withB(base, samples: samples),
          TdoaRejectionCode.malformedData,
          fromA: 4.0,
        );
      case TdoaSimulationScenario.misalignedTiming:
        return rejected(
          recording(
            sourceFromAMeters: 4.0,
            parameters: TdoaSimulationParameters(
              sensorSpacingMeters: p.sensorSpacingMeters,
              propagationSpeedMetersPerSecond:
                  p.propagationSpeedMetersPerSecond,
              sampleRateHz: p.sampleRateHz,
              sampleCount: p.sampleCount,
              sourceRms: p.sourceRms,
              noiseRms: p.noiseRms,
              channelStartOffsetMicros: 40000,
            ),
            seed: seed,
            measuredAt: time,
            id: 'sim-${scenario.name}',
          ),
          TdoaRejectionCode.invalidTiming,
          fromA: 4.0,
        );
      case TdoaSimulationScenario.impossibleDelay:
        // Source 0.2 m from A with a true speed of 450 m/s gives a 21.3 ms
        // delay, past the 20 ms that the assumed 500 m/s allows. (A delay far
        // beyond the window just looks like low correlation, because the
        // main peak never enters the search range.)
        return rejected(
          recording(
            sourceFromAMeters: 0.2,
            parameters: p,
            seed: seed,
            measuredAt: time,
            id: 'sim-${scenario.name}',
            truePropagationSpeedMetersPerSecond: 450,
          ),
          TdoaRejectionCode.physicallyImpossible,
          fromA: 0.2,
        );
    }
  }

  /// Synthesizes one paired recording.
  ///
  /// For a source [sourceFromAMeters] from A (null for no common source),
  /// sample n of each sensor is
  ///
  /// ```text
  ///   x[n] = g · s(t[n] − travelTime) + gravity + noise[n]
  /// ```
  ///
  /// where t[n] is that channel's own sampling instant, so the recorded
  /// channel offset and any fractional delay are reproduced exactly. The
  /// result is quantized to the accelerometer's count size.
  static TdoaRecordingPair recording({
    required double? sourceFromAMeters,
    TdoaSimulationParameters parameters = const TdoaSimulationParameters(),
    int seed = 1,
    DateTime? measuredAt,
    String id = 'sim',
    double hiddenTimingBiasSeconds = 0.0,
    double? truePropagationSpeedMetersPerSecond,
  }) => _synthesize(
    sourceFromAMeters: sourceFromAMeters,
    parameters: parameters,
    seed: seed,
    measuredAt: measuredAt,
    id: id,
    hiddenTimingBiasSeconds: hiddenTimingBiasSeconds,
    truePropagationSpeedMetersPerSecond: truePropagationSpeedMetersPerSecond,
  );

  static TdoaRecordingPair _synthesize({
    required double? sourceFromAMeters,
    required TdoaSimulationParameters parameters,
    required int seed,
    required DateTime? measuredAt,
    required String id,
    double hiddenTimingBiasSeconds = 0.0,
    double? truePropagationSpeedMetersPerSecond,
    _Signal? source,
  }) {
    final p = parameters;
    final rng = _SeededRandom(seed);
    final speed =
        truePropagationSpeedMetersPerSecond ??
        p.propagationSpeedMetersPerSecond;
    final signal =
        source ??
        _BroadbandNoise(
          rng,
          components: 48,
          minHz: 30,
          maxHz: 250,
          rms: p.sourceRms,
        );

    // Device-clock stamps: A starts 5 s after boot, B just after it.
    const firstA = 5000000;
    final firstB = firstA + p.channelStartOffsetMicros;

    // Travel time from the source to each sensor, and a mild illustrative
    // attenuation with distance (it lowers SNR but cannot shift the peak).
    final x = sourceFromAMeters;
    final travelA = x == null ? 0.0 : x / speed;
    final travelB = x == null ? 0.0 : (p.sensorSpacingMeters - x) / speed;
    final gainA = x == null ? 0.0 : math.exp(-0.04 * x);
    final gainB = x == null
        ? 0.0
        : math.exp(-0.04 * (p.sensorSpacingMeters - x));

    // Gravity on the measured axis differs slightly because each sensor is
    // tilted differently; mean removal must cancel it.
    const gravityA = 9.79;
    const gravityB = 9.71;

    final a = <double>[];
    final b = <double>[];
    for (var n = 0; n < p.sampleCount; n++) {
      final tA = firstA / 1e6 + n / p.sampleRateHz;
      // B's true sampling instant is earlier than its stamp by the hidden
      // bias, which makes the measured delay longer by exactly that amount.
      final tB = firstB / 1e6 + n / p.sampleRateHz - hiddenTimingBiasSeconds;
      a.add(
        _quantize(
          gainA * signal.at(tA - travelA) +
              gravityA +
              p.noiseRms * rng.nextGaussian(),
        ),
      );
      b.add(
        _quantize(
          gainB * signal.at(tB - travelB) +
              gravityB +
              p.noiseRms * rng.nextGaussian(),
        ),
      );
    }

    return TdoaRecordingPair(
      recordingId: id,
      deviceId: 'simulator',
      measuredAt: measuredAt ?? DateTime.fromMillisecondsSinceEpoch(0),
      sampleRateHz: p.sampleRateHz,
      clock: 'simulated_us',
      isSimulated: true,
      a: TdoaChannel(
        sensorId: 'sim-mpu6050-a',
        axis: 'z',
        firstSampleMicros: firstA,
        samples: List.unmodifiable(a),
      ),
      b: TdoaChannel(
        sensorId: 'sim-mpu6050-b',
        axis: 'z',
        firstSampleMicros: firstB,
        samples: List.unmodifiable(b),
      ),
    );
  }

  static TdoaRecordingPair _withB(
    TdoaRecordingPair base, {
    required List<double> samples,
    bool available = true,
  }) => TdoaRecordingPair(
    recordingId: base.recordingId,
    deviceId: base.deviceId,
    measuredAt: base.measuredAt,
    sampleRateHz: base.sampleRateHz,
    clock: base.clock,
    isSimulated: true,
    a: base.a,
    b: TdoaChannel(
      sensorId: base.b.sensorId,
      available: available,
      axis: available ? base.b.axis : null,
      firstSampleMicros: available ? base.b.firstSampleMicros : null,
      samples: samples,
    ),
  );

  static double _quantize(double value) {
    const lsb = TdoaSimulationParameters.lsbMetersPerSecondSquared;
    return (value / lsb).round() * lsb;
  }
}

/// A continuous-time signal that can be evaluated at any instant, so
/// fractional delays are exact rather than rounded to a sample.
abstract class _Signal {
  double at(double t);
}

/// Sum of sinusoids at pseudo-random frequencies and phases across a band:
/// noise-like, with one dominant autocorrelation peak.
class _BroadbandNoise implements _Signal {
  _BroadbandNoise(
    _SeededRandom rng, {
    required int components,
    required double minHz,
    required double maxHz,
    required double rms,
  }) : _amplitude = rms * math.sqrt(2 / components),
       _frequencies = [
         for (var i = 0; i < components; i++)
           minHz + (maxHz - minHz) * rng.nextDouble(),
       ],
       _phases = [
         for (var i = 0; i < components; i++) 2 * math.pi * rng.nextDouble(),
       ];

  // Each component contributes amplitude²/2 of power, so this amplitude
  // gives the requested total RMS.
  final double _amplitude;
  final List<double> _frequencies;
  final List<double> _phases;

  @override
  double at(double t) {
    var sum = 0.0;
    for (var i = 0; i < _frequencies.length; i++) {
      sum += math.sin(2 * math.pi * _frequencies[i] * t + _phases[i]);
    }
    return _amplitude * sum;
  }
}

class _Tone implements _Signal {
  _Tone({required this.frequencyHz, required double rms})
    : _amplitude = rms * math.sqrt2;

  final double frequencyHz;
  final double _amplitude;

  @override
  double at(double t) => _amplitude * math.sin(2 * math.pi * frequencyHz * t);
}

/// Park–Miller "minimal standard" generator. Plain integer arithmetic that
/// stays below 2^53, so it yields the same sequence on the Dart VM and on
/// the web, unlike `dart:math`'s Random, whose sequence is not specified.
class _SeededRandom {
  _SeededRandom(int seed) : _state = seed % _modulus == 0 ? 1 : seed % _modulus;

  static const int _modulus = 2147483647;
  static const int _multiplier = 48271;
  int _state;

  /// Uniform in the open interval (0, 1).
  double nextDouble() {
    _state = (_state * _multiplier) % _modulus;
    return _state / _modulus;
  }

  /// Standard normal via Box–Muller.
  double nextGaussian() {
    final u1 = nextDouble();
    final u2 = nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}
