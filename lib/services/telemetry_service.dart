import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../models/pipe_telemetry.dart';

/// Live ESP32 sensor telemetry, over Firebase Realtime Database.
class TelemetryService {
  TelemetryService._internal();

  static final TelemetryService instance = TelemetryService._internal();

  static const String latestPath = 'pipe_monitor/latest';

  Stream<PipeTelemetry?>? _stream;

  PipeTelemetry? get latest => _latest;
  PipeTelemetry? _latest;

  Stream<PipeTelemetry?> watchLatest() {
    return _stream ??= _build();
  }

  Stream<PipeTelemetry?> _build() {
    try {
      return FirebaseDatabase.instance
          .ref(latestPath)
          .onValue
          .map<PipeTelemetry?>((event) {
            final telemetry =
                PipeTelemetry.fromSnapshotValue(event.snapshot.value);
            _latest = telemetry;
            return telemetry;
          })
          .handleError((Object error, StackTrace stackTrace) {
            debugPrint('TelemetryService: $latestPath read failed — $error');
          })
          .asBroadcastStream();
    } catch (error) {
      debugPrint('TelemetryService: unavailable — $error');
      return const Stream<PipeTelemetry?>.empty();
    }
  }
}
