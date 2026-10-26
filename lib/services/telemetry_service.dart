import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../models/pipe_telemetry.dart';

/// Live ESP32 sensor telemetry, over Firebase Realtime Database.
class TelemetryService {
  TelemetryService._internal();

  static final TelemetryService instance = TelemetryService._internal();

  static const String latestPath = 'water_monitoring/current';

  Stream<PipeTelemetry?>? _stream;

  PipeTelemetry? get latest => _latest;
  PipeTelemetry? _latest;

  int? _lastUptimeMs;

  Stream<PipeTelemetry?> watchLatest() {
    return _stream ??= _build();
  }

  Stream<PipeTelemetry?> _build() {
    try {
      return FirebaseDatabase.instance
          .ref(latestPath)
          .onValue
          .map<PipeTelemetry?>((event) {
            final value = event.snapshot.value;
            final telemetry = PipeTelemetry.fromSnapshotValue(
              value,
              receivedAt: _isFreshWrite(value) ? DateTime.now() : null,
            );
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

  /// Whether [value] is a write the board made just now.
  ///
  /// The frame has no wall-clock time. The first snapshot may be hours old,
  /// so it stays undated (and therefore stale) until the board's uptime moves,
  /// which only happens when it writes again.
  bool _isFreshWrite(Object? value) {
    final uptimeMs = PipeTelemetry.uptimeOf(value);
    final isFresh = _lastUptimeMs != null &&
        uptimeMs != null &&
        uptimeMs != _lastUptimeMs;
    _lastUptimeMs = uptimeMs;
    return isFresh;
  }
}
