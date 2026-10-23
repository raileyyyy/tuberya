/// Output of the TDOA processor: an estimate, or the reasons there is none.
library;

/// Which sensor a rejection refers to, when it refers to one.
enum TdoaSensor {
  a('Sensor A'),
  b('Sensor B');

  const TdoaSensor(this.label);
  final String label;
}

/// Why a recording did not produce a usable location.
enum TdoaRejectionCode {
  /// A channel is absent, empty, or was reported unavailable.
  missingData('Missing data'),

  /// Values are non-finite, lengths disagree, or fields have the wrong type.
  malformedData('Malformed data'),

  /// Spacing, speed, bias or thresholds are unusable.
  invalidConfiguration('Invalid configuration'),

  /// Sampling rate, timestamps or dropped samples break the timing model.
  invalidTiming('Invalid timing'),

  /// The recording is too short for the physically possible delay range.
  insufficientOverlap('Recording too short'),

  /// A channel carries no meaningful vibration after mean removal.
  insufficientSignalEnergy('Insufficient signal energy'),

  /// The two waveforms do not match well at any physical delay.
  lowCorrelation('Low correlation'),

  /// Another delay matches almost as well as the chosen one.
  ambiguousPeak('Ambiguous peak'),

  /// The best match sits at the edge of the search window, so the true
  /// maximum probably lies outside the physically possible range.
  peakAtSearchBoundary('Peak outside physical range'),

  /// The corrected delay implies a source outside the A–B segment.
  physicallyImpossible('Physically impossible result');

  const TdoaRejectionCode(this.label);
  final String label;
}

class TdoaRejection {
  const TdoaRejection(this.code, this.message, {this.sensor});

  final TdoaRejectionCode code;

  /// Human-readable detail, with units.
  final String message;

  final TdoaSensor? sensor;

  @override
  String toString() => '${code.name}: $message';
}

/// Intermediate values, kept for diagnostics and tests. Fields are null when
/// processing stopped before the stage that computes them.
class TdoaDiagnostics {
  const TdoaDiagnostics({
    required this.sampleCount,
    required this.sampleRateHz,
    required this.rmsA,
    required this.rmsB,
    required this.maxPhysicalDelaySeconds,
    this.searchLagMin,
    this.searchLagMax,
    this.minOverlapInWindow,
    this.correlationByLag = const [],
    this.peakLagSamples,
    this.subSampleOffset,
    this.secondaryPeakRatio,
    this.candidateDelaySeconds,
    this.candidateDistanceFromAMeters,
    this.positionClamped = false,
  });

  final int sampleCount;
  final double sampleRateHz;

  /// RMS after mean removal, in m/s².
  final double rmsA, rmsB;

  /// spacing ÷ speed: the largest delay a source between A and B can cause.
  final double maxPhysicalDelaySeconds;

  /// Integer lag range searched (B index − A index).
  final int? searchLagMin, searchLagMax;

  /// Fewest overlapping samples at any searched lag.
  final int? minOverlapInWindow;

  /// Normalized correlation at each lag from [searchLagMin] upward; null
  /// where an overlap had no energy.
  final List<double?> correlationByLag;

  /// Integer lag of the chosen peak, plus its parabolic refinement.
  final int? peakLagSamples;
  final double? subSampleOffset;

  /// Strongest competing peak ÷ chosen peak (0 when there is none).
  final double? secondaryPeakRatio;

  /// The corrected delay and position the peak implies, even when rejected.
  /// Never shown as a result; for debugging only.
  final double? candidateDelaySeconds;
  final double? candidateDistanceFromAMeters;

  /// True when an estimate within tolerance of a sensor was clamped onto it.
  final bool positionClamped;
}

class TdoaResult {
  const TdoaResult._({
    required this.rejections,
    this.delaySeconds,
    this.rawDelaySeconds,
    this.distanceFromAMeters,
    this.distanceFromBMeters,
    this.correlationScore,
    this.sensorSpacingMeters,
    this.diagnostics,
  });

  factory TdoaResult.accepted({
    required double delaySeconds,
    required double rawDelaySeconds,
    required double distanceFromAMeters,
    required double distanceFromBMeters,
    required double correlationScore,
    required double sensorSpacingMeters,
    required TdoaDiagnostics diagnostics,
  }) => TdoaResult._(
    rejections: const [],
    delaySeconds: delaySeconds,
    rawDelaySeconds: rawDelaySeconds,
    distanceFromAMeters: distanceFromAMeters,
    distanceFromBMeters: distanceFromBMeters,
    correlationScore: correlationScore,
    sensorSpacingMeters: sensorSpacingMeters,
    diagnostics: diagnostics,
  );

  factory TdoaResult.rejected(
    List<TdoaRejection> rejections, {
    double? correlationScore,
    double? sensorSpacingMeters,
    TdoaDiagnostics? diagnostics,
  }) {
    assert(rejections.isNotEmpty, 'A rejected result needs a reason.');
    return TdoaResult._(
      rejections: List.unmodifiable(rejections),
      correlationScore: correlationScore,
      sensorSpacingMeters: sensorSpacingMeters,
      diagnostics: diagnostics,
    );
  }

  /// Empty when the estimate passed every check.
  final List<TdoaRejection> rejections;

  bool get isValid => rejections.isEmpty;

  /// Corrected delay, `arrival at B − arrival at A`, in seconds. Positive
  /// means the wave reached A first (source closer to A). Valid results only.
  final double? delaySeconds;

  /// Delay before timing-bias correction, in seconds. Valid results only.
  final double? rawDelaySeconds;

  /// Distance from each sensor along the pipe, in metres. Valid results only.
  final double? distanceFromAMeters;
  final double? distanceFromBMeters;

  /// Normalized cross-correlation at the chosen peak, from −1 to 1.
  ///
  /// It measures how similar the two waveforms are at the best alignment.
  /// It is NOT the probability that a leak exists. Present whenever the
  /// correlation was computed, including for rejected results.
  final double? correlationScore;

  final double? sensorSpacingMeters;

  final TdoaDiagnostics? diagnostics;

  bool hasRejection(TdoaRejectionCode code) =>
      rejections.any((r) => r.code == code);
}
