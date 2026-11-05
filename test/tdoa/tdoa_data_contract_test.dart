import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/tdoa/tdoa.dart';
import 'package:tuberya/models/tdoa_live_state.dart';

import '../support/tdoa_simulation.dart';

/// What `tuberya_final.ino`'s `buildPayload` writes to
/// `/water_monitoring/current` today: windowed RMS and peak of the unsigned
/// magnitude, one latest x/y/z sample per sensor, and a server timestamp.
Map<Object?, Object?> _currentFirmwareFrame() => <Object?, Object?>{
  'device': <Object?, Object?>{
    'online': true,
    'uptime_ms': 125000,
    'wifi_connected': true,
  },
  'flow_in': <Object?, Object?>{'flow_rate_lpm': 2.4, 'total_liters': 13.1},
  'flow_out': <Object?, Object?>{'flow_rate_lpm': 2.1, 'total_liters': 12.7},
  'pressure': <Object?, Object?>{
    'available': true,
    'pressure_kpa': 413.7,
    'pressure_bar': 4.137,
    'pressure_psi': 60.0,
  },
  'vibration_a': <Object?, Object?>{
    'available': true,
    'ax_m_s2': -3.024,
    'ay_m_s2': -0.385,
    'az_m_s2': 10.099,
    'rms_m_s2': 0.31,
    'peak_m_s2': 0.92,
    'sample_count': 250,
  },
  'vibration_b': <Object?, Object?>{
    'available': true,
    'ax_m_s2': -2.9,
    'ay_m_s2': -0.4,
    'az_m_s2': 10.0,
    'rms_m_s2': 0.28,
    'peak_m_s2': 0.81,
    'sample_count': 250,
  },
  'sensor_health': <Object?, Object?>{
    'pressure': true,
    'flow_in': true,
    'flow_out': true,
    'mpu6050_a': true,
    'mpu6050_b': true,
  },
  'timestamp': 1792700000000,
};

final _measuredAt = DateTime.fromMillisecondsSinceEpoch(1792700000000);

TdoaRecordingPair _recording() => TdoaSimulation.build(
  TdoaSimulationScenario.sourceNearA,
  measuredAt: _measuredAt,
).recording;

/// Round-trips through JSON the way Realtime Database would store it.
Map<Object?, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<Object?, Object?>;

Map<Object?, Object?> _contract({
  TdoaSampleEncoding encoding = TdoaSampleEncoding.floatArray,
}) => _wire(
  _recording().toContractJson(
    encoding: encoding,
    int16Scale: TdoaSimulationParameters.lsbMetersPerSecondSquared,
  ),
);

Map<Object?, Object?> _channel(Map<Object?, Object?> frame, String key) =>
    (frame['channels'] as Map)[key] as Map<Object?, Object?>;

const _calibration = <Object?, Object?>{
  'sensor_spacing_m': 10.0,
  'propagation_speed_m_s': 500.0,
};

void main() {
  group('current firmware data', () {
    test('a water_monitoring/current frame is not a paired recording', () {
      final parse = TdoaRecordingPair.fromSnapshotValue(
        _currentFirmwareFrame(),
      );

      expect(parse.recording, isNull);
      expect(parse.isAbsent, isFalse);
      expect(parse.problems, isNotEmpty);
    });

    test('RMS, peak and single readings never produce a location', () {
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: _currentFirmwareFrame(),
        calibrationValue: _calibration,
      );

      expect(state.status, TdoaLiveStatus.incompatibleRecording);
      expect(state.result, isNull);
      expect(state.recording, isNull);
    });

    test('no upload at the recording path means waiting', () {
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: null,
        calibrationValue: _calibration,
      );

      expect(state.status, TdoaLiveStatus.waitingForRecordings);
      expect(state.result, isNull);
    });
  });

  group('contract v1 parsing', () {
    test('float arrays round-trip exactly', () {
      final original = _recording();
      final parsed = TdoaRecordingPair.fromSnapshotValue(
        _contract(),
      ).recording!;

      expect(parsed.recordingId, original.recordingId);
      expect(parsed.measuredAt, _measuredAt);
      expect(parsed.sampleRateHz, 1000);
      expect(parsed.clock, original.clock);
      expect(parsed.a.sensorId, original.a.sensorId);
      expect(parsed.a.axis, 'z');
      expect(parsed.a.samples, original.a.samples);
      expect(parsed.b.samples, original.b.samples);
      expect(
        parsed.channelStartOffsetSeconds,
        closeTo(original.channelStartOffsetSeconds!, 1e-12),
      );
    });

    test('int16 base64 decodes to the same m/s² values', () {
      final original = _recording();
      final parsed = TdoaRecordingPair.fromSnapshotValue(
        _contract(encoding: TdoaSampleEncoding.int16Base64),
      ).recording!;

      expect(parsed.a.samples, hasLength(original.a.samples.length));
      for (var i = 0; i < original.a.samples.length; i++) {
        expect(parsed.a.samples[i], closeTo(original.a.samples[i], 1e-9));
        expect(parsed.b.samples[i], closeTo(original.b.samples[i], 1e-9));
      }
    });

    test('a parsed live recording gives the same result as the original', () {
      final simulation = TdoaSimulation.build(
        TdoaSimulationScenario.sourceNearB,
        measuredAt: _measuredAt,
      );
      final direct = const TdoaProcessor().analyzeRecording(
        simulation.recording,
        simulation.calibration,
      );
      final viaContract = const TdoaProcessor().analyzeRecording(
        TdoaRecordingPair.fromSnapshotValue(
          _wire(
            simulation.recording.toContractJson(
              encoding: TdoaSampleEncoding.int16Base64,
              int16Scale: TdoaSimulationParameters.lsbMetersPerSecondSquared,
            ),
          ),
        ).recording!,
        simulation.calibration,
      );

      expect(viaContract.isValid, isTrue);
      expect(viaContract.delaySeconds, closeTo(direct.delaySeconds!, 1e-9));
    });

    test('accepts a database array returned as an index-keyed map', () {
      final frame = _contract();
      final a = _channel(frame, 'a');
      final samples = a['samples'] as List;
      a['samples'] = {
        for (var i = 0; i < samples.length; i++) '$i': samples[i],
      };

      expect(TdoaRecordingPair.fromSnapshotValue(frame).recording, isNotNull);
    });

    test('accepts integers where the database stored whole numbers', () {
      final frame = _contract();
      final timing = frame['timing'] as Map;
      timing['sample_rate_hz'] = 1000;
      final a = _channel(frame, 'a');
      a['samples'] = [for (final v in a['samples'] as List) (v as num).round()];

      final parsed = TdoaRecordingPair.fromSnapshotValue(frame).recording!;
      expect(parsed.sampleRateHz, 1000.0);
    });

    void expectMalformed(
      Map<Object?, Object?> frame,
      String fragment, {
      TdoaRejectionCode code = TdoaRejectionCode.malformedData,
    }) {
      final parse = TdoaRecordingPair.fromSnapshotValue(frame);
      expect(parse.recording, isNull);
      expect(parse.problems.map((p) => p.code), contains(code));
      expect(
        parse.problems.map((p) => p.message).join(' '),
        contains(fragment),
      );
    }

    test('rejects the wrong schema version', () {
      expectMalformed(_contract()..['schema_version'] = 2, 'schema_version');
      expectMalformed(_contract()..remove('schema_version'), 'schema_version');
    });

    test('requires the device measurement time', () {
      expectMalformed(_contract()..remove('captured_at_ms'), 'captured_at_ms');
    });

    test('requires sampling rate, clock and dropped-sample count', () {
      final noRate = _contract();
      (noRate['timing'] as Map).remove('sample_rate_hz');
      expectMalformed(noRate, 'sample_rate_hz');

      final noClock = _contract();
      (noClock['timing'] as Map).remove('clock');
      expectMalformed(noClock, 'clock');

      final noDropped = _contract();
      (noDropped['timing'] as Map).remove('dropped_samples');
      expectMalformed(noDropped, 'dropped_samples');
    });

    test('requires both channels', () {
      final frame = _contract();
      (frame['channels'] as Map).remove('b');
      expectMalformed(
        frame,
        'Sensor B channel is missing',
        code: TdoaRejectionCode.missingData,
      );
    });

    test('requires per-channel identifiers, axis, units and timestamps', () {
      for (final (field, fragment) in [
        ('sensor_id', 'sensor_id'),
        ('axis', 'axis'),
        ('units', 'units'),
        ('first_sample_us', 'first_sample_us'),
        ('sample_count', 'sample_count'),
        ('encoding', 'encoding'),
      ]) {
        final frame = _contract();
        _channel(frame, 'a').remove(field);
        expectMalformed(frame, fragment);
      }
    });

    test('rejects other units', () {
      final frame = _contract();
      _channel(frame, 'b')['units'] = 'g';
      expectMalformed(frame, 'units');
    });

    test('catches truncated uploads with sample_count', () {
      final frame = _contract();
      final b = _channel(frame, 'b');
      b['samples'] = (b['samples'] as List).sublist(0, 2000);
      expectMalformed(frame, 'declares 2048 samples but contains 2000');
    });

    test('rejects holes and non-numbers in sample arrays', () {
      final hole = _contract();
      (_channel(hole, 'a')['samples'] as List)[5] = null;
      expectMalformed(hole, 'sample 5 is missing');

      final text = _contract();
      (_channel(text, 'a')['samples'] as List)[7] = 'NaN';
      expectMalformed(text, 'sample 7 is not a number');
    });

    test('rejects broken int16 payloads', () {
      final badBase64 = _contract(encoding: TdoaSampleEncoding.int16Base64);
      _channel(badBase64, 'a')['samples'] = 'not base64!';
      expectMalformed(badBase64, 'base64');

      final noScale = _contract(encoding: TdoaSampleEncoding.int16Base64);
      _channel(noScale, 'a').remove('scale_m_s2_per_lsb');
      expectMalformed(noScale, 'scale_m_s2_per_lsb');
    });

    test('an unavailable channel parses and is rejected downstream', () {
      final frame = _contract();
      (frame['channels'] as Map)['b'] = <Object?, Object?>{
        'sensor_id': 'mpu6050_b',
        'available': false,
      };

      final recording = TdoaRecordingPair.fromSnapshotValue(frame).recording!;
      expect(recording.b.available, isFalse);

      final state = TdoaLiveState.fromSnapshots(
        recordingValue: frame,
        calibrationValue: _calibration,
      );
      expect(state.status, TdoaLiveStatus.processed);
      expect(state.result!.isValid, isFalse);
      expect(state.result!.hasRejection(TdoaRejectionCode.missingData), isTrue);
    });
  });

  group('calibration', () {
    test('no calibration means calibration required, never a default', () {
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: _contract(),
        calibrationValue: null,
      );

      expect(state.status, TdoaLiveStatus.calibrationRequired);
      expect(state.recording, isNotNull);
      expect(state.result, isNull);
      expect(state.calibrationProblems, isNotEmpty);
    });

    test('incomplete calibration is reported', () {
      final parse = TdoaCalibration.fromSnapshotValue(<Object?, Object?>{
        'sensor_spacing_m': 10.0,
      });
      expect(parse.isValid, isFalse);
      expect(parse.problems.join(' '), contains('propagation_speed_m_s'));

      expect(
        TdoaCalibration.fromSnapshotValue(<Object?, Object?>{
          'sensor_spacing_m': -2,
          'propagation_speed_m_s': 500,
        }).isValid,
        isFalse,
      );
    });

    test('reads bias, validation flag and threshold overrides', () {
      final parse = TdoaCalibration.fromSnapshotValue(<Object?, Object?>{
        'sensor_spacing_m': 12.5,
        'propagation_speed_m_s': 640,
        'timing_bias_s': 0.0004,
        'hardware_validated': true,
        'thresholds': <Object?, Object?>{
          'min_correlation_score': 0.6,
          'validated': true,
        },
      });

      expect(parse.isValid, isTrue);
      expect(parse.calibration!.sensorSpacingMeters, 12.5);
      expect(parse.calibration!.propagationSpeedMetersPerSecond, 640);
      expect(parse.calibration!.timingBiasSeconds, 0.0004);
      expect(parse.calibration!.hardwareValidated, isTrue);
      expect(parse.thresholds.minCorrelationScore, 0.6);
      expect(parse.thresholds.isProvisional, isFalse);
    });

    test('invalid threshold overrides block processing', () {
      final parse = TdoaCalibration.fromSnapshotValue(<Object?, Object?>{
        ..._calibration,
        'thresholds': <Object?, Object?>{'max_secondary_peak_ratio': 0},
      });
      expect(parse.isValid, isFalse);
    });
  });

  group('live state', () {
    test('a calibrated recording is processed and awaits validation', () {
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: _contract(),
        calibrationValue: _calibration,
      );

      expect(state.status, TdoaLiveStatus.processed);
      expect(state.result!.isValid, isTrue);
      expect(state.result!.distanceFromAMeters, closeTo(2.7, 0.25));
      expect(state.recording!.measuredAt, _measuredAt);
      expect(state.awaitingHardwareValidation, isTrue);
    });

    test('stays awaiting validation until calibration and thresholds are '
        'both validated', () {
      TdoaLiveState with_(Map<Object?, Object?> extra) =>
          TdoaLiveState.fromSnapshots(
            recordingValue: _contract(),
            calibrationValue: <Object?, Object?>{..._calibration, ...extra},
          );

      expect(
        with_({'hardware_validated': true}).awaitingHardwareValidation,
        isTrue,
      );
      expect(
        with_({
          'thresholds': <Object?, Object?>{'validated': true},
        }).awaitingHardwareValidation,
        isTrue,
      );
      expect(
        with_({
          'hardware_validated': true,
          'thresholds': <Object?, Object?>{'validated': true},
        }).awaitingHardwareValidation,
        isFalse,
      );
    });

    test('uses calibrated threshold overrides', () {
      final state = TdoaLiveState.fromSnapshots(
        recordingValue: _contract(),
        calibrationValue: <Object?, Object?>{
          ..._calibration,
          'thresholds': <Object?, Object?>{'min_correlation_score': 0.999},
        },
      );

      expect(
        state.result!.hasRejection(TdoaRejectionCode.lowCorrelation),
        isTrue,
      );
    });
  });

  group('detection fields (optional, schema 1)', () {
    TdoaRecordingPair base() => TdoaSimulation.recording(
      sourceFromAMeters: 2.7,
      id: 'cond-1',
      measuredAt: DateTime.utc(2026, 11, 1, 2),
    );

    test('operating condition and filter round-trip', () {
      final r = base();
      final json = TdoaRecordingPair(
        recordingId: r.recordingId,
        deviceId: r.deviceId,
        measuredAt: r.measuredAt,
        sampleRateHz: r.sampleRateHz,
        clock: r.clock,
        a: r.a,
        b: r.b,
        operatingCondition: 'V2',
        accelFilter: 'mpu6050_dlpf_260hz',
      ).toContractJson();
      expect(json['operating_condition'], 'V2');
      final parsed = TdoaRecordingPair.fromSnapshotValue(json).recording!;
      expect(parsed.operatingCondition, 'V2');
      expect(parsed.accelFilter, 'mpu6050_dlpf_260hz');
    });

    test('older recordings without them still parse', () {
      final json = base().toContractJson();
      expect(json.containsKey('operating_condition'), isFalse);
      final parsed = TdoaRecordingPair.fromSnapshotValue(json).recording!;
      expect(parsed.operatingCondition, isNull);
      expect(parsed.accelFilter, isNull);
    });

    test('a non-string condition makes the recording incompatible', () {
      final json = base().toContractJson()..['operating_condition'] = 2;
      final parse = TdoaRecordingPair.fromSnapshotValue(json);
      expect(parse.recording, isNull);
      expect(parse.problems.single.code, TdoaRejectionCode.malformedData);
    });
  });
}
