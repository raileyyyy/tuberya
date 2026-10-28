import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/detection/measurement.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

/// A frame in the shape `tuberya_final.ino`'s `buildPayload` writes to
/// `/water_monitoring/current`, so these tests fail if the firmware's JSON
/// shape ever drifts from the parser.
Map<Object?, Object?> _liveFrame() => <Object?, Object?>{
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
      'vibration_b': <Object?, Object?>{'available': false},
      'sensor_health': <Object?, Object?>{
        'pressure': true,
        'flow_in': true,
        'flow_out': true,
        'mpu6050_a': true,
        'mpu6050_b': false,
      },
    };

void main() {
  group('PipeTelemetry.fromSnapshotValue', () {
    test('reads a tuberya_final.ino frame', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(_liveFrame())!;

      expect(telemetry.flowInLpm, 2.4);
      expect(telemetry.flowOutLpm, 2.1);
      expect(telemetry.pressurePsi, 60.0);
      expect(telemetry.uptimeMs, 125000);
      expect(telemetry.vibrationA.connected, isTrue);
      expect(telemetry.vibrationA.accelZ, 10.099);
      expect(telemetry.vibrationA.peak, 0.92);
      expect(telemetry.vibrationB.connected, isFalse);
    });

    test('has no recorded time unless the caller dates it', () {
      final receivedAt = DateTime(2026, 10, 22, 9, 30);

      expect(PipeTelemetry.fromSnapshotValue(_liveFrame())!.recordedAt, isNull);
      expect(
        PipeTelemetry.fromSnapshotValue(_liveFrame(), receivedAt: receivedAt)!
            .recordedAt,
        receivedAt,
      );
    });

    test('prefers a timestamp in the frame over the received time', () {
      final frame = _liveFrame()..['timestamp'] = 1789121808244;

      final telemetry = PipeTelemetry.fromSnapshotValue(
        frame,
        receivedAt: DateTime(2026, 10, 22),
      )!;

      expect(
        telemetry.recordedAt,
        DateTime.fromMillisecondsSinceEpoch(1789121808244),
      );
    });

    test("uses the board's windowed RMS as the vibration magnitude", () {
      final telemetry = PipeTelemetry.fromSnapshotValue(_liveFrame())!;

      expect(telemetry.vibrationA.vibrationMagnitude, 0.31);
    });

    test('falls back to net acceleration above gravity without an RMS', () {
      final reading = MpuReading.fromMap(<Object?, Object?>{
        'available': true,
        'ax_m_s2': -1.178,
        'ay_m_s2': -2.861,
        'az_m_s2': -9.316,
      });

      expect(reading.vibrationMagnitude, closeTo(0.010, 0.001));
    });

    test('is orientation-independent at rest', () {
      for (final axes in [
        <Object?, Object?>{'ax_m_s2': 9.80665, 'ay_m_s2': 0.0, 'az_m_s2': 0.0},
        <Object?, Object?>{'ax_m_s2': 0.0, 'ay_m_s2': -9.80665, 'az_m_s2': 0.0},
        <Object?, Object?>{'ax_m_s2': 0.0, 'ay_m_s2': 0.0, 'az_m_s2': 9.80665},
      ]) {
        final reading = MpuReading.fromMap(<Object?, Object?>{
          'available': true,
          ...axes,
        });
        expect(reading.vibrationMagnitude, closeTo(0.0, 1e-9));
      }
    });

    test('handles integers, which the database returns for whole numbers', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'flow_in': <Object?, Object?>{'flow_rate_lpm': 3},
        'pressure': <Object?, Object?>{'available': true, 'pressure_psi': 70},
        'vibration_a': <Object?, Object?>{
          'available': true,
          'ax_m_s2': 0,
          'ay_m_s2': 0,
          'az_m_s2': 10,
        },
      })!;

      expect(telemetry.flowInLpm, 3.0);
      expect(telemetry.pressurePsi, 70.0);
      expect(telemetry.vibrationA.accelZ, 10.0);
    });

    test('reports no pressure when the sensor is unavailable', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'pressure': <Object?, Object?>{'available': false, 'pressure_psi': 0},
      })!;

      expect(telemetry.pressurePsi, isNull);
    });

    test('treats a missing or malformed payload as no data', () {
      expect(PipeTelemetry.fromSnapshotValue(null), isNull);
      expect(PipeTelemetry.fromSnapshotValue('unexpected'), isNull);
    });

    test('reports disconnected MPUs when the node omits them', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'flow_in': <Object?, Object?>{'flow_rate_lpm': 1.5},
      })!;

      expect(telemetry.vibrationA.connected, isFalse);
      expect(telemetry.vibrationB.connected, isFalse);
      expect(telemetry.pressurePsi, isNull);
      expect(telemetry.uptimeMs, isNull);
    });
  });

  group('staleness', () {
    PipeTelemetry frameAgedBy(Duration age) => PipeTelemetry(
          vibrationA: MpuReading.disconnected,
          vibrationB: MpuReading.disconnected,
          receivedAt: DateTime.now().subtract(age),
        );

    test('a just-published frame is fresh', () {
      expect(frameAgedBy(const Duration(seconds: 2)).isStale, isFalse);
    });

    test('a frame past the window is stale', () {
      expect(frameAgedBy(PipeTelemetry.staleAfter * 2).isStale, isTrue);
    });

    test('an undated frame counts as stale', () {
      const telemetry = PipeTelemetry(
        vibrationA: MpuReading.disconnected,
        vibrationB: MpuReading.disconnected,
      );
      expect(telemetry.isStale, isTrue);
    });

    test('staleness can be checked against an injected clock', () {
      final at = DateTime(2026, 10, 29, 10);
      final frame = PipeTelemetry(serverTimestamp: at);
      expect(frame.isStaleAt(at.add(const Duration(seconds: 30))), isFalse);
      expect(frame.isStaleAt(at.add(const Duration(seconds: 31))), isTrue);
    });
  });

  group('data quality', () {
    test('missing flow is unavailable, never a valid zero', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'flow_in': <Object?, Object?>{'flow_rate_lpm': 0, 'total_liters': 0},
      })!;
      expect(telemetry.flowInLpm, 0.0, reason: 'a measured zero stays valid');
      expect(telemetry.inlet.totalLiters.isValid, isTrue);
      expect(telemetry.flowOutLpm, isNull);
      expect(telemetry.outlet.rateLpm.quality, ReadingQuality.missing);
      expect(telemetry.outlet.totalLiters.quality, ReadingQuality.missing);
    });

    test('malformed, negative and non-finite readings are invalid', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'flow_in': <Object?, Object?>{
          'flow_rate_lpm': 'fast',
          'total_liters': -1.0,
        },
        'flow_out': <Object?, Object?>{
          'flow_rate_lpm': 'NaN',
          'total_liters': 'Infinity',
        },
        'pressure': <Object?, Object?>{
          'available': true,
          'pressure_psi': true,
        },
        'vibration_a': <Object?, Object?>{'available': true, 'rms_m_s2': -0.2},
        'vibration_b': 'broken',
      })!;
      expect(telemetry.inlet.rateLpm.quality, ReadingQuality.malformed);
      expect(telemetry.inlet.totalLiters.quality, ReadingQuality.negative);
      expect(telemetry.outlet.rateLpm.quality, ReadingQuality.nonFinite);
      expect(telemetry.outlet.totalLiters.quality, ReadingQuality.nonFinite);
      expect(telemetry.pressure.psi.quality, ReadingQuality.malformed);
      expect(telemetry.pressurePsi, isNull);
      expect(telemetry.vibrationA.rmsMeasurement.quality, ReadingQuality.negative);
      expect(telemetry.vibrationB.connected, isFalse);
      expect(telemetry.flowInLpm, isNull);
    });

    test('parses cumulative totals, health flags and device metadata', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(
        _liveFrame()..['timestamp'] = 1789121808244,
      )!;
      expect(telemetry.inlet.totalLiters.value, 13.1);
      expect(telemetry.outlet.totalLiters.value, 12.7);
      expect(telemetry.inlet.reportedHealthy, isTrue);
      expect(telemetry.sensorHealth['mpu6050_b'], isFalse);
      expect(telemetry.deviceOnline, isTrue);
      expect(telemetry.wifiConnected, isTrue);
      expect(telemetry.vibrationA.sampleCount, 250);
      expect(telemetry.timestampSource, TimestampSource.server);
      expect(
        (telemetry.raw['flow_in'] as Map)['total_liters'],
        13.1,
        reason: 'the raw payload is kept for traceability',
      );
    });

    test('an unavailable vibration sensor has no RMS to evaluate', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(_liveFrame())!;
      expect(telemetry.vibrationB.rmsMeasurement.isValid, isFalse);
      expect(telemetry.vibrationA.rmsMeasurement.value, 0.31);
    });

    test('a pressure reading at the clamp floor is flagged', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'pressure': <Object?, Object?>{'available': true, 'pressure_psi': 0},
      })!;
      expect(telemetry.pressure.atTransmitterFloor, isTrue);
    });

    test('an empty object carries no usable reading', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{})!;
      expect(telemetry.isEmpty, isTrue);
      expect(telemetry.recordedAt, isNull);
    });
  });
}
