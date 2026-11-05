/// Paired waveform recordings: the input to TDOA, and the firmware-to-app
/// data contract that carries them (schema version 1).
///
/// The full contract, with field tables and the firmware changes it needs,
/// is in docs/tdoa_data_contract.md. Keep the two in step.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'tdoa_result.dart';

/// How a channel's samples are encoded in the uploaded JSON.
enum TdoaSampleEncoding {
  /// `samples` is a JSON array of numbers already in m/s². Easy to inspect;
  /// best for bring-up.
  floatArray('float_array'),

  /// `samples` is base64 of little-endian signed 16-bit raw counts, and
  /// `scale_m_s2_per_lsb` converts counts to m/s². About a third the size
  /// and stored as one database value instead of one node per sample.
  int16Base64('int16_base64');

  const TdoaSampleEncoding(this.wireName);
  final String wireName;

  static TdoaSampleEncoding? fromWire(Object? value) {
    for (final e in values) {
      if (e.wireName == value) return e;
    }
    return null;
  }
}

/// One sensor's waveform inside a paired recording.
class TdoaChannel {
  const TdoaChannel({
    required this.sensorId,
    required this.samples,
    this.available = true,
    this.axis,
    this.firstSampleMicros,
  });

  /// Stable identifier of the physical sensor, for example `mpu6050_a`.
  final String sensorId;

  /// False when the firmware could not read this sensor during capture.
  final bool available;

  /// Accelerometer axis recorded: `x`, `y` or `z`. Both channels must
  /// record the same physical axis with the same mounting orientation.
  final String? axis;

  /// Device-clock time of the first sample, in microseconds. Both channels
  /// must be stamped by the same clock.
  final int? firstSampleMicros;

  /// Signed acceleration along [axis], in m/s², one per sample period.
  /// Gravity may be included; the processor removes each channel's mean.
  final List<double> samples;
}

/// Two time-aligned waveforms from Sensor A and Sensor B.
class TdoaRecordingPair {
  const TdoaRecordingPair({
    required this.recordingId,
    required this.measuredAt,
    required this.sampleRateHz,
    required this.clock,
    required this.a,
    required this.b,
    this.deviceId,
    this.uploadedAt,
    this.droppedSamples = 0,
    this.operatingCondition,
    this.accelFilter,
    this.captureFlags = const [],
  });

  static const int schemaVersion = 1;

  /// Units every decoded sample is expressed in.
  static const String sampleUnits = 'm/s^2';

  final String recordingId;
  final String? deviceId;

  /// The rig's declared operating condition during capture (for example a
  /// valve setting such as `V2`), set by the capture tool or firmware. The
  /// device cannot observe valve positions, so this is a declaration, not a
  /// measurement. Detection baselines are matched on it.
  final String? operatingCondition;

  /// The accelerometer filter configured on both sensors during capture
  /// (for example `mpu6050_dlpf0_260hz`). Baselines are matched on it.
  final String? accelFilter;

  /// Checks this recording failed at capture (for example clock drift
  /// between the two sensors), attached by the capture tool or firmware.
  /// A flagged recording never gives a location.
  final List<String> captureFlags;

  /// Wall-clock time capture started, from the device (`captured_at_ms`).
  /// Shown to the user as the measurement time. Never used in the delay
  /// calculation.
  final DateTime measuredAt;

  /// Server time the upload landed, for display only. Upload time says
  /// nothing about when either wave arrived, so TDOA never uses it.
  final DateTime? uploadedAt;

  /// Actual sampling rate shared by both channels, in Hz.
  final double sampleRateHz;

  /// Name of the clock that stamped [TdoaChannel.firstSampleMicros], for
  /// example `esp_timer_us`. Both channels share it by construction.
  final String clock;

  /// Samples the firmware failed to take on schedule during capture.
  final int droppedSamples;

  final TdoaChannel a;
  final TdoaChannel b;

  /// Start time of B's first sample minus A's, in seconds (`tB0 − tA0`).
  /// Null when either timestamp is missing.
  double? get channelStartOffsetSeconds {
    final a0 = a.firstSampleMicros;
    final b0 = b.firstSampleMicros;
    if (a0 == null || b0 == null) return null;
    return (b0 - a0) / 1e6;
  }

  int get sampleCount => a.samples.length;

  /// Serializes this recording in the schema-1 wire format.
  ///
  /// [int16Scale] is required for [TdoaSampleEncoding.int16Base64]: it is
  /// the m/s² represented by one count.
  Map<String, Object?> toContractJson({
    TdoaSampleEncoding encoding = TdoaSampleEncoding.floatArray,
    double? int16Scale,
  }) {
    Map<String, Object?> channel(TdoaChannel c) {
      final json = <String, Object?>{
        'sensor_id': c.sensorId,
        'available': c.available,
      };
      if (!c.available) return json;
      json.addAll({
        'axis': c.axis,
        'units': sampleUnits,
        'first_sample_us': c.firstSampleMicros,
        'encoding': encoding.wireName,
        'sample_count': c.samples.length,
      });
      switch (encoding) {
        case TdoaSampleEncoding.floatArray:
          json['samples'] = c.samples;
        case TdoaSampleEncoding.int16Base64:
          final scale = int16Scale;
          if (scale == null || scale <= 0) {
            throw ArgumentError('int16Base64 encoding needs a positive scale');
          }
          final bytes = ByteData(c.samples.length * 2);
          for (var i = 0; i < c.samples.length; i++) {
            final counts = (c.samples[i] / scale).round().clamp(-32768, 32767);
            bytes.setInt16(i * 2, counts, Endian.little);
          }
          json['scale_m_s2_per_lsb'] = scale;
          json['samples'] = base64Encode(bytes.buffer.asUint8List());
      }
      return json;
    }

    return {
      'schema_version': schemaVersion,
      'recording_id': recordingId,
      'device_id': ?deviceId,
      'operating_condition': ?operatingCondition,
      'accel_filter': ?accelFilter,
      if (captureFlags.isNotEmpty) 'capture_flags': captureFlags,
      'captured_at_ms': measuredAt.millisecondsSinceEpoch,
      'timing': {
        'clock': clock,
        'sample_rate_hz': sampleRateHz,
        'dropped_samples': droppedSamples,
      },
      'channels': {'a': channel(a), 'b': channel(b)},
    };
  }

  /// Parses a `water_monitoring/tdoa/latest` snapshot.
  ///
  /// Checks structure and types only. Whether the values make physical
  /// sense (sampling rate, offsets, energy) is the processor's job, so a
  /// well-formed but unusable recording still parses and is rejected later
  /// with a specific reason.
  static TdoaRecordingParse fromSnapshotValue(Object? value) {
    if (value == null) return const TdoaRecordingParse.absent();
    if (value is! Map) {
      return TdoaRecordingParse.failed([
        _malformed('The recording is not a JSON object.'),
      ]);
    }

    final problems = <TdoaRejection>[];

    final version = _asInt(value['schema_version']);
    if (version != schemaVersion) {
      return TdoaRecordingParse.failed([
        _malformed(
          version == null
              ? 'schema_version is missing; expected $schemaVersion.'
              : 'schema_version $version is not supported; expected '
                    '$schemaVersion.',
        ),
      ]);
    }

    final recordingId = value['recording_id'];
    if (recordingId is! String || recordingId.isEmpty) {
      problems.add(_malformed('recording_id must be a non-empty string.'));
    }
    final deviceId = value['device_id'];
    String? optionalText(String key) {
      final text = value[key];
      if (text == null) return null;
      if (text is String && text.isNotEmpty) return text;
      problems.add(_malformed('$key must be a non-empty string when present.'));
      return null;
    }

    final operatingCondition = optionalText('operating_condition');
    final accelFilter = optionalText('accel_filter');
    final rawFlags = value['capture_flags'];
    final captureFlags = <String>[];
    if (rawFlags is List && rawFlags.every((f) => f is String)) {
      captureFlags.addAll(rawFlags.cast<String>());
    } else if (rawFlags != null) {
      problems.add(_malformed('capture_flags must be a list of strings.'));
    }

    final capturedAtMs = _asInt(value['captured_at_ms']);
    if (capturedAtMs == null || capturedAtMs <= 0) {
      problems.add(
        _malformed(
          'captured_at_ms (device wall-clock time of capture) is missing.',
        ),
      );
    }
    final uploadedAtMs = _asInt(value['uploaded_at']);

    final timing = value['timing'];
    double? sampleRate;
    String? clock;
    var dropped = 0;
    if (timing is! Map) {
      problems.add(_malformed('timing block is missing.'));
    } else {
      sampleRate = _asDouble(timing['sample_rate_hz']);
      if (sampleRate == null) {
        problems.add(_malformed('timing.sample_rate_hz must be a number.'));
      }
      final rawClock = timing['clock'];
      if (rawClock is String && rawClock.isNotEmpty) {
        clock = rawClock;
      } else {
        problems.add(_malformed('timing.clock must name the device clock.'));
      }
      final rawDropped = timing['dropped_samples'];
      if (rawDropped == null) {
        problems.add(_malformed('timing.dropped_samples is missing.'));
      } else {
        final parsed = _asInt(rawDropped);
        if (parsed == null || parsed < 0) {
          problems.add(
            _malformed('timing.dropped_samples must be a whole number ≥ 0.'),
          );
        } else {
          dropped = parsed;
        }
      }
    }

    final channels = value['channels'];
    TdoaChannel? a;
    TdoaChannel? b;
    if (channels is! Map) {
      problems.add(
        const TdoaRejection(
          TdoaRejectionCode.missingData,
          'channels block with paired waveforms "a" and "b" is missing.',
        ),
      );
    } else {
      a = _parseChannel(channels['a'], TdoaSensor.a, problems);
      b = _parseChannel(channels['b'], TdoaSensor.b, problems);
    }

    if (problems.isNotEmpty) return TdoaRecordingParse.failed(problems);

    return TdoaRecordingParse.parsed(
      TdoaRecordingPair(
        recordingId: recordingId as String,
        deviceId: deviceId is String ? deviceId : null,
        operatingCondition: operatingCondition,
        accelFilter: accelFilter,
        captureFlags: List.unmodifiable(captureFlags),
        measuredAt: DateTime.fromMillisecondsSinceEpoch(capturedAtMs!),
        uploadedAt: uploadedAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(uploadedAtMs),
        sampleRateHz: sampleRate!,
        clock: clock!,
        droppedSamples: dropped,
        a: a!,
        b: b!,
      ),
    );
  }

  static TdoaChannel? _parseChannel(
    Object? value,
    TdoaSensor sensor,
    List<TdoaRejection> problems,
  ) {
    final name = sensor.label;
    if (value == null) {
      problems.add(
        TdoaRejection(
          TdoaRejectionCode.missingData,
          '$name channel is missing from the recording.',
          sensor: sensor,
        ),
      );
      return null;
    }
    if (value is! Map) {
      problems.add(_malformed('$name channel is not an object.', sensor));
      return null;
    }

    final sensorId = value['sensor_id'];
    if (sensorId is! String || sensorId.isEmpty) {
      problems.add(_malformed('$name sensor_id is missing.', sensor));
      return null;
    }

    final available = value['available'];
    if (available is! bool) {
      problems.add(
        _malformed('$name available must be true or false.', sensor),
      );
      return null;
    }
    // An unavailable channel carries no samples; the processor reports it.
    if (!available) {
      return TdoaChannel(sensorId: sensorId, available: false, samples: []);
    }

    final before = problems.length;
    final axis = value['axis'];
    if (axis != 'x' && axis != 'y' && axis != 'z') {
      problems.add(_malformed('$name axis must be "x", "y" or "z".', sensor));
    }
    if (value['units'] != sampleUnits) {
      problems.add(
        _malformed(
          '$name units must be "$sampleUnits" (got ${value['units']}).',
          sensor,
        ),
      );
    }
    final firstSample = _asInt(value['first_sample_us']);
    if (firstSample == null) {
      problems.add(
        _malformed(
          '$name first_sample_us (device-clock timestamp) is missing.',
          sensor,
        ),
      );
    }
    final declaredCount = _asInt(value['sample_count']);
    if (declaredCount == null || declaredCount < 0) {
      problems.add(_malformed('$name sample_count is missing.', sensor));
    }
    final encoding = TdoaSampleEncoding.fromWire(value['encoding']);
    if (encoding == null) {
      problems.add(
        _malformed(
          '$name encoding must be "float_array" or "int16_base64".',
          sensor,
        ),
      );
    }
    if (problems.length > before) return null;

    final samples = switch (encoding!) {
      TdoaSampleEncoding.floatArray => _decodeFloatArray(
        value['samples'],
        sensor,
        problems,
      ),
      TdoaSampleEncoding.int16Base64 => _decodeInt16(
        value['samples'],
        value['scale_m_s2_per_lsb'],
        sensor,
        problems,
      ),
    };
    if (samples == null) return null;

    // Catches truncated uploads: the firmware states how many it sent.
    if (samples.length != declaredCount) {
      problems.add(
        _malformed(
          '$name declares $declaredCount samples but contains '
          '${samples.length}.',
          sensor,
        ),
      );
      return null;
    }

    return TdoaChannel(
      sensorId: sensorId,
      axis: axis as String,
      firstSampleMicros: firstSample,
      samples: samples,
    );
  }

  /// Realtime Database returns JSON arrays as a List, but turns sparse ones
  /// (for example after a null was written) into a Map keyed by index. Both
  /// forms are accepted; holes and non-numbers are malformed.
  static List<double>? _decodeFloatArray(
    Object? raw,
    TdoaSensor sensor,
    List<TdoaRejection> problems,
  ) {
    final List<Object?> entries;
    if (raw is List) {
      entries = raw;
    } else if (raw is Map) {
      final indexed = <int, Object?>{};
      for (final entry in raw.entries) {
        final index = int.tryParse('${entry.key}');
        if (index == null || index < 0) {
          problems.add(
            _malformed('${sensor.label} samples has a non-index key.', sensor),
          );
          return null;
        }
        indexed[index] = entry.value;
      }
      final length = indexed.isEmpty
          ? 0
          : indexed.keys.reduce((x, y) => x > y ? x : y) + 1;
      entries = [for (var i = 0; i < length; i++) indexed[i]];
    } else {
      problems.add(
        _malformed('${sensor.label} samples must be an array.', sensor),
      );
      return null;
    }

    final samples = <double>[];
    for (var i = 0; i < entries.length; i++) {
      final v = entries[i];
      if (v is! num) {
        problems.add(
          _malformed(
            '${sensor.label} sample $i is ${v == null ? 'missing' : 'not a number'}.',
            sensor,
          ),
        );
        return null;
      }
      samples.add(v.toDouble());
    }
    return samples;
  }

  static List<double>? _decodeInt16(
    Object? raw,
    Object? rawScale,
    TdoaSensor sensor,
    List<TdoaRejection> problems,
  ) {
    final scale = _asDouble(rawScale);
    if (scale == null || !scale.isFinite || scale <= 0) {
      problems.add(
        _malformed(
          '${sensor.label} scale_m_s2_per_lsb must be a positive number.',
          sensor,
        ),
      );
      return null;
    }
    if (raw is! String) {
      problems.add(
        _malformed('${sensor.label} samples must be a base64 string.', sensor),
      );
      return null;
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(raw);
    } on FormatException {
      problems.add(
        _malformed('${sensor.label} samples is not valid base64.', sensor),
      );
      return null;
    }
    if (bytes.length.isOdd) {
      problems.add(
        _malformed(
          '${sensor.label} samples has an odd byte count; expected 16-bit values.',
          sensor,
        ),
      );
      return null;
    }
    final data = ByteData.sublistView(bytes);
    return [
      for (var i = 0; i < bytes.length ~/ 2; i++)
        data.getInt16(i * 2, Endian.little) * scale,
    ];
  }
}

/// Outcome of parsing the recording node.
class TdoaRecordingParse {
  const TdoaRecordingParse.absent() : recording = null, problems = const [];

  const TdoaRecordingParse.parsed(TdoaRecordingPair this.recording)
    : problems = const [];

  TdoaRecordingParse.failed(List<TdoaRejection> problems)
    : recording = null,
      problems = List.unmodifiable(problems);

  final TdoaRecordingPair? recording;
  final List<TdoaRejection> problems;

  /// Nothing has been uploaded to the recording path.
  bool get isAbsent => recording == null && problems.isEmpty;
}

TdoaRejection _malformed(String message, [TdoaSensor? sensor]) =>
    TdoaRejection(TdoaRejectionCode.malformedData, message, sensor: sensor);

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  return null;
}
