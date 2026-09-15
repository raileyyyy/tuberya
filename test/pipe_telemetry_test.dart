import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/models/pipe_telemetry.dart';

/// A real frame read back from `/pipe_monitor/latest`, kept verbatim so these
/// tests fail if the firmware's JSON shape ever drifts from the parser.
Map<Object?, Object?> _liveFrame() => <Object?, Object?>{
      'flow_lpm': 0.0,
      'mpu1': <Object?, Object?>{
        'connected': true,
        'acceleration': <Object?, Object?>{'x': -3.024, 'y': -0.385, 'z': 10.099},
        'gyroscope': <Object?, Object?>{'x': -0.018, 'y': 0.004, 'z': -0.002},
      },
      'mpu2': <Object?, Object?>{
        'connected': true,
        'acceleration': <Object?, Object?>{'x': -1.178, 'y': -2.861, 'z': -9.316},
        'gyroscope': <Object?, Object?>{'x': -0.047, 'y': -0.009, 'z': -0.005},
      },
      'timestamp': 1789121808244,
    };

void main() {
  group('PipeTelemetry.fromSnapshotValue', () {
    test('reads a real ESP32 frame', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(_liveFrame())!;

      expect(telemetry.flowLpm, 0.0);
      expect(telemetry.mpu1.connected, isTrue);
      expect(telemetry.mpu1.accelZ, 10.099);
      expect(telemetry.mpu2.gyroX, -0.047);
      expect(telemetry.recordedAt, DateTime.fromMillisecondsSinceEpoch(1789121808244));
    });

    test('derives vibration as net acceleration above gravity', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(_liveFrame())!;

      expect(telemetry.mpu2.vibrationMagnitude, closeTo(0.010, 0.001));
      expect(telemetry.mpu1.vibrationMagnitude, closeTo(0.742, 0.001));
    });

    test('is orientation-independent at rest', () {
      for (final axes in [
        <Object?, Object?>{'x': 9.80665, 'y': 0.0, 'z': 0.0},
        <Object?, Object?>{'x': 0.0, 'y': -9.80665, 'z': 0.0},
        <Object?, Object?>{'x': 0.0, 'y': 0.0, 'z': 9.80665},
      ]) {
        final reading = MpuReading.fromMap(<Object?, Object?>{
          'connected': true,
          'acceleration': axes,
        });
        expect(reading.vibrationMagnitude, closeTo(0.0, 1e-9));
      }
    });

    test('handles integers, which the database returns for whole numbers', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'flow_lpm': 3,
        'mpu1': <Object?, Object?>{
          'connected': true,
          'acceleration': <Object?, Object?>{'x': 0, 'y': 0, 'z': 10},
        },
        'timestamp': 1789121808244,
      })!;

      expect(telemetry.flowLpm, 3.0);
      expect(telemetry.mpu1.accelZ, 10.0);
    });

    test('treats a missing or malformed payload as no data', () {
      expect(PipeTelemetry.fromSnapshotValue(null), isNull);
      expect(PipeTelemetry.fromSnapshotValue('unexpected'), isNull);
    });

    test('reports a disconnected MPU when the node omits it', () {
      final telemetry = PipeTelemetry.fromSnapshotValue(<Object?, Object?>{
        'flow_lpm': 1.5,
        'timestamp': 1789121808244,
      })!;

      expect(telemetry.mpu1.connected, isFalse);
      expect(telemetry.mpu2.connected, isFalse);
      expect(telemetry.mpu1.vibrationMagnitude, closeTo(9.80665, 1e-9));
    });
  });

  group('staleness', () {
    PipeTelemetry frameAgedBy(Duration age) => PipeTelemetry(
          flowLpm: 1.0,
          mpu1: MpuReading.disconnected,
          mpu2: MpuReading.disconnected,
          recordedAt: DateTime.now().subtract(age),
        );

    test('a just-published frame is fresh', () {
      expect(frameAgedBy(const Duration(seconds: 2)).isStale, isFalse);
    });

    test('a frame past the window is stale', () {
      expect(frameAgedBy(PipeTelemetry.staleAfter * 2).isStale, isTrue);
    });

    test('an unresolved timestamp counts as stale', () {
      const telemetry = PipeTelemetry(
        flowLpm: 1.0,
        mpu1: MpuReading.disconnected,
        mpu2: MpuReading.disconnected,
      );
      expect(telemetry.isStale, isTrue);
    });
  });
}
