import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../models/pipe_telemetry.dart';

/// Live ESP32 telemetry from Firebase Realtime Database.
///
/// Only `MonitoringService` subscribes. Each [watchFrames] subscription owns
/// its database listener and removes it when cancelled, so signing out or
/// pausing does not leave a listener behind.
class TelemetryService {
  TelemetryService._internal();

  static final TelemetryService instance = TelemetryService._internal();

  static const String latestPath = 'water_monitoring/current';
  static const String serverOffsetPath = '.info/serverTimeOffset';

  Duration _serverOffset = Duration.zero;

  /// This device's estimate of Firebase server time. Frame timestamps are
  /// server time, so staleness is measured on the same clock even when the
  /// phone's clock is wrong.
  DateTime serverNow() => DateTime.now().add(_serverOffset);

  /// Parsed frames from [latestPath]. A value that is not a frame arrives as
  /// null. Database errors arrive as stream errors.
  ///
  /// The first snapshot may be hours old. Frames carry Firebase server time;
  /// for a frame without one, the receipt time is attached only once the
  /// board's uptime changes, i.e. for a write known to be new.
  Stream<PipeTelemetry?> watchFrames() {
    StreamSubscription<DatabaseEvent>? frames;
    StreamSubscription<DatabaseEvent>? offset;
    int? lastUptimeMs;
    late final StreamController<PipeTelemetry?> controller;
    controller = StreamController<PipeTelemetry?>(
      onListen: () {
        try {
          final database = FirebaseDatabase.instance;
          offset = database.ref(serverOffsetPath).onValue.listen(
            (event) {
              final value = event.snapshot.value;
              if (value is num && value.isFinite) {
                _serverOffset = Duration(milliseconds: value.round());
              }
            },
            onError: (Object error) =>
                debugPrint('TelemetryService: server offset — $error'),
          );
          frames = database
              .ref(latestPath)
              .onValue
              .listen(
                (event) {
                  final value = event.snapshot.value;
                  final uptime = PipeTelemetry.uptimeOf(value);
                  final fresh =
                      lastUptimeMs != null &&
                      uptime != null &&
                      uptime != lastUptimeMs;
                  lastUptimeMs = uptime;
                  controller.add(
                    PipeTelemetry.fromSnapshotValue(
                      value,
                      receivedAt: fresh ? serverNow() : null,
                    ),
                  );
                },
                onError: (Object error, StackTrace stack) {
                  debugPrint(
                    'TelemetryService: $latestPath read failed — $error',
                  );
                  controller.addError(error, stack);
                },
              );
        } catch (error, stack) {
          debugPrint('TelemetryService: unavailable — $error');
          controller.addError(error, stack);
        }
      },
      onCancel: () async {
        await frames?.cancel();
        await offset?.cancel();
      },
    );
    return controller.stream;
  }
}
