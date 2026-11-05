/// Time Difference of Arrival (TDOA) leak localization between two
/// vibration sensors on one pipe segment.
///
/// ## Model
///
/// A leak radiates vibration that travels along the pipe in both directions
/// at a propagation speed `v`. Sensor A sits at position 0 and Sensor B at
/// position `L` (the sensor spacing). For a source `x` metres from A:
///
/// ```text
///   A ●───────────── x ─────────────◆──────── L − x ────────● B
///   arrival at A = x / v            arrival at B = (L − x) / v
/// ```
///
/// ## Sign convention
///
/// `delay = arrival time at B − arrival time at A`
///
/// * delay > 0 → the wave reached A first → source closer to A
/// * delay = 0 → source at the midpoint
/// * delay < 0 → the wave reached B first → source closer to B
///
/// ## Position
///
/// `delay = (L − x)/v − x/v = (L − 2x)/v`, so
///
/// ```text
///   distanceFromA = (L − v · correctedDelay) / 2
///   distanceFromB = L − distanceFromA = (L + v · correctedDelay) / 2
/// ```
///
/// Because `0 ≤ x ≤ L`, every physically possible delay satisfies
/// `|delay| ≤ L / v`. The processor only searches that range.
///
/// ## Limitations (inherent to two-sensor TDOA)
///
/// * A source beyond either sensor produces exactly `±L / v` and is
///   indistinguishable from a source at that sensor.
/// * Accuracy scales with `v / (2 · fs)` per sample of delay error, and with
///   how well `v`, `L` and the timing bias are calibrated.
library;

import 'dart:math' as math;

import 'tdoa_config.dart';
import 'tdoa_recording.dart';
import 'tdoa_result.dart';

class TdoaProcessor {
  const TdoaProcessor({this.thresholds = TdoaThresholds.provisional});

  final TdoaThresholds thresholds;

  /// Per-sample energy treated as numerically zero: an RMS below 1 nm/s².
  ///
  /// This guard is independent of the configurable energy threshold so that
  /// a threshold of 0 still cannot let floating-point residue (for example
  /// a constant signal minus its computed mean) reach a division.
  static const double _zeroEnergyPerSample = 1e-18;

  /// Analyzes a parsed recording with installation calibration.
  ///
  /// Adds the checks that need recording metadata (channel availability,
  /// axis agreement, dropped samples, timestamps), then runs [analyze].
  TdoaResult analyzeRecording(
    TdoaRecordingPair recording,
    TdoaCalibration calibration,
  ) {
    final reasons = <TdoaRejection>[];
    final unavailable = <TdoaSensor>{};

    for (final (sensor, channel) in [
      (TdoaSensor.a, recording.a),
      (TdoaSensor.b, recording.b),
    ]) {
      if (!channel.available) {
        unavailable.add(sensor);
        reasons.add(
          TdoaRejection(
            TdoaRejectionCode.missingData,
            '${sensor.label} (${channel.sensorId}) was reported unavailable '
            'during capture.',
            sensor: sensor,
          ),
        );
      } else if (channel.firstSampleMicros == null) {
        reasons.add(
          TdoaRejection(
            TdoaRejectionCode.invalidTiming,
            '${sensor.label} has no first-sample timestamp, so the two '
            'recordings cannot be aligned.',
            sensor: sensor,
          ),
        );
      }
    }

    // Opposite or different axes would correlate a wave against a rotated
    // copy of itself; the peak would be meaningless.
    if (recording.a.available &&
        recording.b.available &&
        recording.a.axis != recording.b.axis) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.malformedData,
          'Sensor A records the ${recording.a.axis} axis but Sensor B records '
          'the ${recording.b.axis} axis; both must record the same axis.',
        ),
      );
    }

    // A recording uploaded with capture_flags failed the capture checks
    // (laptop tool or wavecap-2 firmware) and never gives a location.
    for (final flag in recording.captureFlags) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.invalidTiming,
          'Flagged at capture: $flag.',
        ),
      );
    }

    if (recording.droppedSamples > thresholds.maxDroppedSamples) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.invalidTiming,
          '${recording.droppedSamples} samples were dropped during capture '
          '(at most ${thresholds.maxDroppedSamples} allowed), so sampling '
          'was not uniform.',
        ),
      );
    }

    final core = analyze(
      samplesA: recording.a.available ? recording.a.samples : null,
      samplesB: recording.b.available ? recording.b.samples : null,
      sampleRateHz: recording.sampleRateHz,
      sensorSpacingMeters: calibration.sensorSpacingMeters,
      propagationSpeedMetersPerSecond:
          calibration.propagationSpeedMetersPerSecond,
      timingBiasSeconds: calibration.timingBiasSeconds,
      channelStartOffsetSeconds: recording.channelStartOffsetSeconds ?? 0.0,
    );

    if (reasons.isEmpty) return core;

    // Merge, dropping the generic "missing" message for a channel that was
    // already reported unavailable with a more specific one.
    final merged = [
      ...reasons,
      ...core.rejections.where(
        (r) =>
            !(r.code == TdoaRejectionCode.missingData &&
                unavailable.contains(r.sensor)),
      ),
    ];
    return TdoaResult.rejected(
      merged,
      correlationScore: core.correlationScore,
      sensorSpacingMeters: calibration.sensorSpacingMeters,
      diagnostics: core.diagnostics,
    );
  }

  /// Estimates where a source sits between Sensor A and Sensor B.
  ///
  /// * [samplesA], [samplesB]: signed acceleration in m/s², same length,
  ///   sampled together at [sampleRateHz].
  /// * [sensorSpacingMeters]: pipe length from A to B.
  /// * [propagationSpeedMetersPerSecond]: calibrated wave speed in the pipe.
  /// * [timingBiasSeconds]: optional systematic delay error
  ///   (`measured − true`), subtracted from the raw delay.
  /// * [channelStartOffsetSeconds]: time of B's first sample minus A's, on
  ///   the shared device clock (`tB0 − tA0`).
  TdoaResult analyze({
    required List<double>? samplesA,
    required List<double>? samplesB,
    required double sampleRateHz,
    required double sensorSpacingMeters,
    required double propagationSpeedMetersPerSecond,
    double timingBiasSeconds = 0.0,
    double channelStartOffsetSeconds = 0.0,
  }) {
    final reasons = <TdoaRejection>[];
    final spacing = sensorSpacingMeters;
    final speed = propagationSpeedMetersPerSecond;
    final fs = sampleRateHz;
    final bias = timingBiasSeconds;
    final offset = channelStartOffsetSeconds;

    // ── Step 1: configuration ────────────────────────────────────────────
    // Spacing and speed define the physical search range and the position
    // formula. Both must be real, positive, calibrated numbers.
    final thresholdProblem = thresholds.validate();
    if (thresholdProblem != null) {
      reasons.add(
        TdoaRejection(TdoaRejectionCode.invalidConfiguration, thresholdProblem),
      );
    }
    if (!spacing.isFinite || spacing <= 0) {
      reasons.add(
        const TdoaRejection(
          TdoaRejectionCode.invalidConfiguration,
          'Sensor spacing must be a positive distance in metres.',
        ),
      );
    }
    if (!speed.isFinite || speed <= 0) {
      reasons.add(
        const TdoaRejection(
          TdoaRejectionCode.invalidConfiguration,
          'Propagation speed must be a positive speed in m/s.',
        ),
      );
    }
    if (!bias.isFinite) {
      reasons.add(
        const TdoaRejection(
          TdoaRejectionCode.invalidConfiguration,
          'Timing bias must be a finite number of seconds.',
        ),
      );
    }

    // ── Step 2: timing ───────────────────────────────────────────────────
    // Converting a lag in samples to seconds needs a real sampling rate.
    // The channel start offset is corrected for exactly, but a large one
    // means A and B were not captured in the same acquisition loop.
    if (!fs.isFinite || fs <= 0) {
      reasons.add(
        const TdoaRejection(
          TdoaRejectionCode.invalidTiming,
          'Sampling rate must be a positive frequency in Hz.',
        ),
      );
    }
    if (!offset.isFinite) {
      reasons.add(
        const TdoaRejection(
          TdoaRejectionCode.invalidTiming,
          'Channel start offset must be a finite number of seconds.',
        ),
      );
    } else if (offset.abs() > thresholds.maxChannelStartOffsetSeconds) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.invalidTiming,
          'Sensor B started ${_ms(offset)} after Sensor A; at most '
          '±${_ms(thresholds.maxChannelStartOffsetSeconds)} is accepted.',
        ),
      );
    }

    // ── Step 3: sample data ──────────────────────────────────────────────
    // Paired recordings must both exist, have equal length, and contain
    // only finite numbers. NaN or infinity would poison every correlation.
    for (final (sensor, samples) in [
      (TdoaSensor.a, samplesA),
      (TdoaSensor.b, samplesB),
    ]) {
      if (samples == null || samples.isEmpty) {
        reasons.add(
          TdoaRejection(
            TdoaRejectionCode.missingData,
            'No ${sensor.label} waveform was provided.',
            sensor: sensor,
          ),
        );
        continue;
      }
      final bad = samples.where((v) => !v.isFinite).length;
      if (bad > 0) {
        reasons.add(
          TdoaRejection(
            TdoaRejectionCode.malformedData,
            '${sensor.label} contains $bad non-finite sample(s).',
            sensor: sensor,
          ),
        );
      }
    }
    if (samplesA != null &&
        samplesB != null &&
        samplesA.isNotEmpty &&
        samplesB.isNotEmpty &&
        samplesA.length != samplesB.length) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.malformedData,
          'Sensor A has ${samplesA.length} samples but Sensor B has '
          '${samplesB.length}; paired recordings must be the same length.',
        ),
      );
    }

    if (reasons.isNotEmpty) {
      return TdoaResult.rejected(
        reasons,
        sensorSpacingMeters: spacing.isFinite && spacing > 0 ? spacing : null,
      );
    }

    final n = samplesA!.length;
    final maxDelay = spacing / speed;

    // The delay range ±L/v must span several samples, or every estimate
    // collapses onto "at A", "middle" or "at B".
    final samplesAcrossMaxDelay = maxDelay * fs;
    if (samplesAcrossMaxDelay < thresholds.minSamplesAcrossMaxDelay) {
      return TdoaResult.rejected([
        TdoaRejection(
          TdoaRejectionCode.invalidTiming,
          'At ${fs.toStringAsFixed(0)} Hz the physically possible delay '
          '(±${_ms(maxDelay)}) spans only '
          '${samplesAcrossMaxDelay.toStringAsFixed(1)} samples; at least '
          '${thresholds.minSamplesAcrossMaxDelay.toStringAsFixed(1)} are '
          'needed. Sample faster.',
        ),
      ], sensorSpacingMeters: spacing);
    }

    // ── Step 4: preprocessing ────────────────────────────────────────────
    // Remove each recording's mean, the same way for both. This strips
    // gravity and any static offset so the correlation responds to
    // vibration, not to the constant tilt of each sensor.
    final a = _removeMean(samplesA);
    final b = _removeMean(samplesB!);
    final rmsA = _rms(a);
    final rmsB = _rms(b);

    // Insufficient energy: a flat or silent channel has nothing to align.
    final energyFloor = math.max(
      thresholds.minSignalRmsMetersPerSecondSquared,
      math.sqrt(_zeroEnergyPerSample),
    );
    for (final (sensor, rms) in [(TdoaSensor.a, rmsA), (TdoaSensor.b, rmsB)]) {
      if (rms < energyFloor) {
        reasons.add(
          TdoaRejection(
            TdoaRejectionCode.insufficientSignalEnergy,
            '${sensor.label} vibration RMS is ${_accel(rms)}, below the '
            '${_accel(energyFloor)} minimum.',
            sensor: sensor,
          ),
        );
      }
    }
    TdoaDiagnostics diagnostics({
      int? lagMin,
      int? lagMax,
      int? minOverlap,
      List<double?> correlation = const [],
      int? peakLag,
      double? subSample,
      double? secondaryRatio,
      double? candidateDelay,
      double? candidateDistance,
      bool clamped = false,
    }) => TdoaDiagnostics(
      sampleCount: n,
      sampleRateHz: fs,
      rmsA: rmsA,
      rmsB: rmsB,
      maxPhysicalDelaySeconds: maxDelay,
      searchLagMin: lagMin,
      searchLagMax: lagMax,
      minOverlapInWindow: minOverlap,
      correlationByLag: correlation,
      peakLagSamples: peakLag,
      subSampleOffset: subSample,
      secondaryPeakRatio: secondaryRatio,
      candidateDelaySeconds: candidateDelay,
      candidateDistanceFromAMeters: candidateDistance,
      positionClamped: clamped,
    );
    if (reasons.isNotEmpty) {
      return TdoaResult.rejected(
        reasons,
        sensorSpacingMeters: spacing,
        diagnostics: diagnostics(),
      );
    }

    // ── Step 5: physically possible search window ────────────────────────
    // Pair sample i of A (taken at tA0 + i/fs) with sample i + k of B
    // (taken at tB0 + (i + k)/fs). If the same wavefront sits at both:
    //
    //   rawDelay       = k / fs + (tB0 − tA0)          = k / fs + offset
    //   correctedDelay = rawDelay − bias
    //
    // A source between the sensors needs |correctedDelay| ≤ L / v, so
    //
    //   k ∈ [(−L/v − offset + bias) · fs,  (L/v − offset + bias) · fs]
    //
    // The window is widened by a small guard so that a peak just past the
    // limit is seen as "past the limit" instead of being silently clipped.
    final tolerance = thresholds.physicalLimitToleranceSamples;
    final guard = tolerance.ceil() + 1;
    final lagAtZeroDelay = (bias - offset) * fs;
    final lagMin = (lagAtZeroDelay - samplesAcrossMaxDelay).floor() - guard;
    final lagMax = (lagAtZeroDelay + samplesAcrossMaxDelay).ceil() + guard;

    // Adequate overlap: at lag k only n − |k| samples line up. Every
    // searched lag must keep enough of them for the correlation to mean
    // anything; otherwise the recording is too short for this geometry.
    final worstOverlap = n - math.max<int>(lagMin.abs(), lagMax.abs());
    final requiredOverlap = math.max(
      thresholds.minOverlapSamples,
      (thresholds.minOverlapFraction * n).ceil(),
    );
    if (worstOverlap < requiredOverlap) {
      return TdoaResult.rejected(
        [
          TdoaRejection(
            TdoaRejectionCode.insufficientOverlap,
            'The $n-sample recording leaves only '
            '${math.max(worstOverlap, 0)} overlapping samples at the edge of '
            'the ±${_ms(maxDelay)} delay window; $requiredOverlap are '
            'required. Record a longer window.',
          ),
        ],
        sensorSpacingMeters: spacing,
        diagnostics: diagnostics(lagMin: lagMin, lagMax: lagMax),
      );
    }

    // ── Step 6: normalized cross-correlation ─────────────────────────────
    // For each lag k, over the samples where both recordings overlap:
    //
    //                 Σ a[i] · b[i + k]
    //   r(k) = ─────────────────────────────────
    //           √( Σ a[i]²  ·  Σ b[i + k]² )
    //
    // Normalizing by the energy of the overlapping part keeps r(k) in
    // [−1, 1] regardless of amplitude or attenuation, so a weak but
    // well-matched signal still scores high. A lag whose overlap carries
    // no energy in either channel is skipped (left null) instead of
    // dividing by zero.
    final count = lagMax - lagMin + 1;
    final correlation = List<double?>.filled(count, null);
    for (var index = 0; index < count; index++) {
      final k = lagMin + index;
      final start = math.max(0, -k);
      final end = math.min(n, n - k);
      final overlap = end - start;
      var ab = 0.0, aa = 0.0, bb = 0.0;
      for (var i = start; i < end; i++) {
        final x = a[i];
        final y = b[i + k];
        ab += x * y;
        aa += x * x;
        bb += y * y;
      }
      final zero = overlap * _zeroEnergyPerSample;
      if (aa <= zero || bb <= zero) continue;
      correlation[index] = (ab / math.sqrt(aa * bb)).clamp(-1.0, 1.0);
    }

    // ── Step 7: correlation peak ─────────────────────────────────────────
    // The lag where the waveforms match best. Only positive correlation
    // counts as a match: both sensors must be mounted with the same axis
    // orientation, so the same wave moves them in the same direction.
    var peakIndex = -1;
    for (var index = 0; index < count; index++) {
      final value = correlation[index];
      if (value == null) continue;
      if (peakIndex < 0 || value > correlation[peakIndex]!) peakIndex = index;
    }
    if (peakIndex < 0) {
      return TdoaResult.rejected(
        const [
          TdoaRejection(
            TdoaRejectionCode.insufficientSignalEnergy,
            'No delay had vibration energy in both recordings.',
          ),
        ],
        sensorSpacingMeters: spacing,
        diagnostics: diagnostics(
          lagMin: lagMin,
          lagMax: lagMax,
          minOverlap: worstOverlap,
          correlation: correlation,
        ),
      );
    }
    final score = correlation[peakIndex]!;

    // Sub-sample refinement: fit a parabola through the peak and its two
    // neighbours and take its vertex,
    //
    //   δ = ½ · (r[k−1] − r[k+1]) / (r[k−1] − 2·r[k] + r[k+1]),  |δ| ≤ ½
    //
    // so the delay is not limited to whole sample periods.
    var subSample = 0.0;
    if (peakIndex > 0 && peakIndex < count - 1) {
      final left = correlation[peakIndex - 1];
      final right = correlation[peakIndex + 1];
      if (left != null && right != null) {
        final curvature = left - 2 * score + right;
        if (curvature < 0) {
          subSample = (0.5 * (left - right) / curvature).clamp(-0.5, 0.5);
        }
      }
    }

    // ── Step 8: ambiguity ────────────────────────────────────────────────
    // Walk down both sides of the chosen peak to the first local minimum;
    // that is its main lobe. The highest local maximum outside the lobe is
    // the strongest competing delay. A window edge counts as a local
    // maximum when the curve is still rising into it, because a taller
    // peak may lie just outside. Periodic signals (pump hum, mains) give
    // several near-equal peaks one period apart, which this catches.
    var lobeStart = peakIndex;
    while (lobeStart > 0 &&
        correlation[lobeStart - 1] != null &&
        correlation[lobeStart - 1]! <= correlation[lobeStart]!) {
      lobeStart--;
    }
    var lobeEnd = peakIndex;
    while (lobeEnd < count - 1 &&
        correlation[lobeEnd + 1] != null &&
        correlation[lobeEnd + 1]! <= correlation[lobeEnd]!) {
      lobeEnd++;
    }
    double? competitor;
    for (var index = 0; index < count; index++) {
      if (index >= lobeStart && index <= lobeEnd) continue;
      final value = correlation[index];
      if (value == null) continue;
      final before = index > 0 ? correlation[index - 1] : null;
      final after = index < count - 1 ? correlation[index + 1] : null;
      final isLocalMax =
          (before == null || before <= value) &&
          (after == null || after <= value);
      if (isLocalMax && (competitor == null || value > competitor)) {
        competitor = value;
      }
    }
    final secondaryRatio = score <= 0
        ? null
        : (competitor == null || competitor <= 0 ? 0.0 : competitor / score);

    // ── Step 9: delay and position ───────────────────────────────────────
    // Convert the refined lag to seconds, add the known start offset, and
    // subtract the calibrated timing bias. Then apply
    //
    //   distanceFromA = (L − v · correctedDelay) / 2
    final peakLag = lagMin + peakIndex;
    final rawDelay = (peakLag + subSample) / fs + offset;
    final correctedDelay = rawDelay - bias;
    final candidateDistanceA = (spacing - speed * correctedDelay) / 2;

    // ── Step 10: acceptance ──────────────────────────────────────────────
    // Thresholds are provisional; see TdoaThresholds.
    if (score < thresholds.minCorrelationScore) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.lowCorrelation,
          'Best correlation score is ${score.toStringAsFixed(2)}, below the '
          '${thresholds.minCorrelationScore.toStringAsFixed(2)} minimum: '
          'the two recordings do not share a clear common signal.',
        ),
      );
    }
    if (secondaryRatio != null &&
        secondaryRatio > thresholds.maxSecondaryPeakRatio) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.ambiguousPeak,
          'A competing delay reaches ${secondaryRatio.toStringAsFixed(2)} of '
          'the best peak (limit '
          '${thresholds.maxSecondaryPeakRatio.toStringAsFixed(2)}), so the '
          'delay is ambiguous.',
        ),
      );
    }
    final atWindowEdge = peakIndex == 0 || peakIndex == count - 1;
    final excess = correctedDelay.abs() - maxDelay;
    if (atWindowEdge) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.peakAtSearchBoundary,
          'The best match is at the edge of the ±${_ms(maxDelay)} physical '
          'delay window, so the true delay is likely outside it. Check '
          'spacing, propagation speed and timing.',
        ),
      );
    } else if (excess > tolerance / fs) {
      reasons.add(
        TdoaRejection(
          TdoaRejectionCode.physicallyImpossible,
          'Corrected delay ${_ms(correctedDelay)} exceeds the ±'
          '${_ms(maxDelay)} a source between the sensors can produce.',
        ),
      );
    }

    if (reasons.isNotEmpty) {
      return TdoaResult.rejected(
        reasons,
        correlationScore: score,
        sensorSpacingMeters: spacing,
        diagnostics: diagnostics(
          lagMin: lagMin,
          lagMax: lagMax,
          minOverlap: worstOverlap,
          correlation: correlation,
          peakLag: peakLag,
          subSample: subSample,
          secondaryRatio: secondaryRatio,
          candidateDelay: correctedDelay,
          candidateDistance: candidateDistanceA,
        ),
      );
    }

    // Within tolerance of a sensor, interpolation can land a hair outside
    // [0, L]; place it on the sensor rather than off the pipe.
    final distanceA = candidateDistanceA.clamp(0.0, spacing);
    return TdoaResult.accepted(
      delaySeconds: correctedDelay,
      rawDelaySeconds: rawDelay,
      distanceFromAMeters: distanceA,
      distanceFromBMeters: spacing - distanceA,
      correlationScore: score,
      sensorSpacingMeters: spacing,
      diagnostics: diagnostics(
        lagMin: lagMin,
        lagMax: lagMax,
        minOverlap: worstOverlap,
        correlation: correlation,
        peakLag: peakLag,
        subSample: subSample,
        secondaryRatio: secondaryRatio,
        candidateDelay: correctedDelay,
        candidateDistance: candidateDistanceA,
        clamped: distanceA != candidateDistanceA,
      ),
    );
  }

  static List<double> _removeMean(List<double> samples) {
    var sum = 0.0;
    for (final v in samples) {
      sum += v;
    }
    final mean = sum / samples.length;
    return [for (final v in samples) v - mean];
  }

  static double _rms(List<double> samples) {
    var sum = 0.0;
    for (final v in samples) {
      sum += v * v;
    }
    return math.sqrt(sum / samples.length);
  }

  static String _ms(double seconds) =>
      '${(seconds * 1000).toStringAsFixed(2)} ms';

  static String _accel(double value) => value < 0.01
      ? '${value.toStringAsExponential(1)} m/s²'
      : '${value.toStringAsFixed(3)} m/s²';
}
