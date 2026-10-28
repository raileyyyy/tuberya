/// Whether one numeric field from a telemetry frame can be used as a
/// measurement, and if not, why.
///
/// A reading that is missing, malformed, non-finite, negative or reported as
/// unavailable stays invalid. It is never turned into a valid zero, because
/// a zero flow or pressure is itself a meaningful measurement.
enum ReadingQuality {
  valid,

  /// The field is absent. The firmware writes JSON `null` for NaN/Infinity
  /// and Realtime Database drops null keys, so a non-finite reading on the
  /// board also arrives as missing.
  missing,

  /// The field has the wrong type or does not parse as a number.
  malformed,

  /// The field parsed to NaN or Infinity.
  nonFinite,

  /// A negative value where the quantity cannot be negative.
  negative,

  /// The firmware reported the sensor as unavailable.
  unavailable,
}

extension ReadingQualityLabel on ReadingQuality {
  String get label => switch (this) {
    ReadingQuality.valid => 'valid',
    ReadingQuality.missing => 'missing',
    ReadingQuality.malformed => 'malformed',
    ReadingQuality.nonFinite => 'not a finite number',
    ReadingQuality.negative => 'negative',
    ReadingQuality.unavailable => 'reported unavailable',
  };
}

/// One numeric reading plus its quality. [value] is non-null only when the
/// reading is valid. [raw] keeps what the frame actually contained.
class Measurement {
  const Measurement._(this.value, this.quality, this.raw);

  const Measurement.valid(double value, {Object? raw})
    : this._(value, ReadingQuality.valid, raw);

  const Measurement.invalid(ReadingQuality quality, {Object? raw})
    : this._(null, quality, raw);

  static const Measurement missing = Measurement._(
    null,
    ReadingQuality.missing,
    null,
  );

  static const Measurement unavailable = Measurement._(
    null,
    ReadingQuality.unavailable,
    null,
  );

  final double? value;
  final ReadingQuality quality;
  final Object? raw;

  bool get isValid => quality == ReadingQuality.valid;

  /// Parses [raw]. Numbers and numeric strings are accepted. Negative values
  /// are rejected unless [allowNegative].
  static Measurement parse(Object? raw, {bool allowNegative = false}) {
    if (raw == null) return Measurement.missing;
    double? parsed;
    if (raw is num) {
      parsed = raw.toDouble();
    } else if (raw is String) {
      parsed = double.tryParse(raw.trim());
      if (parsed == null) {
        return Measurement.invalid(ReadingQuality.malformed, raw: raw);
      }
    } else {
      return Measurement.invalid(ReadingQuality.malformed, raw: raw);
    }
    if (!parsed.isFinite) {
      return Measurement.invalid(ReadingQuality.nonFinite, raw: raw);
    }
    if (!allowNegative && parsed < 0) {
      return Measurement.invalid(ReadingQuality.negative, raw: raw);
    }
    return Measurement.valid(parsed, raw: raw);
  }

  /// Parses `map[key]`, distinguishing an absent key from a null value only
  /// for traceability; both are [ReadingQuality.missing].
  static Measurement field(
    Object? map,
    String key, {
    bool allowNegative = false,
  }) {
    if (map is! Map) return Measurement.missing;
    return parse(map[key], allowNegative: allowNegative);
  }

  @override
  String toString() =>
      isValid ? 'Measurement($value)' : 'Measurement(${quality.label})';
}

/// Parses an integer field such as `uptime_ms`. Fractional, negative,
/// non-finite and non-numeric values are rejected.
int? parseNonNegativeInt(Object? raw) {
  if (raw is int) return raw >= 0 ? raw : null;
  if (raw is double) {
    if (!raw.isFinite || raw < 0 || raw != raw.roundToDouble()) return null;
    return raw.toInt();
  }
  if (raw is String) return parseNonNegativeInt(num.tryParse(raw.trim()));
  return null;
}
