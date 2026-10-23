import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../models/tdoa_live_state.dart';

/// Live TDOA from paired waveform recordings in Firebase Realtime Database.
///
/// Reads two nodes that sit beside, and never touch, the firmware's existing
/// `water_monitoring/current` and `water_monitoring/history`:
///
/// * [recordingPath]: the latest paired recording (data contract v1).
/// * [calibrationPath]: rig-measured spacing, speed and timing bias.
///
/// `tuberya_final.ino` writes neither yet, so the state stays
/// [TdoaLiveStatus.waitingForRecordings] until the firmware gains a capture
/// mode (see docs/tdoa_data_contract.md).
class TdoaService {
  TdoaService._internal();

  static final TdoaService instance = TdoaService._internal();

  static const String recordingPath = 'water_monitoring/tdoa/latest';
  static const String calibrationPath = 'water_monitoring/tdoa/calibration';

  final _controller = StreamController<TdoaLiveState>.broadcast();
  final List<StreamSubscription<DatabaseEvent>> _subscriptions = [];
  bool _started = false;

  Object? _recordingValue;
  Object? _calibrationValue;
  bool _recordingLoaded = false;
  bool _calibrationLoaded = false;

  TdoaLiveState _current = const TdoaLiveState.connecting();
  TdoaLiveState get current => _current;

  /// Emits the current state immediately, then every change.
  Stream<TdoaLiveState> watchLive() async* {
    _start();
    yield _current;
    yield* _controller.stream;
  }

  void _start() {
    if (_started) return;
    _started = true;
    try {
      final database = FirebaseDatabase.instance;
      _subscriptions
        ..add(
          database.ref(recordingPath).onValue.listen((event) {
            _recordingValue = event.snapshot.value;
            _recordingLoaded = true;
            _update();
          }, onError: (Object error) => _fail(recordingPath, error)),
        )
        ..add(
          database.ref(calibrationPath).onValue.listen((event) {
            _calibrationValue = event.snapshot.value;
            _calibrationLoaded = true;
            _update();
          }, onError: (Object error) => _fail(calibrationPath, error)),
        );
    } catch (error) {
      // No Firebase app (widget tests, misconfigured builds): live TDOA is
      // unavailable, simulation keeps working.
      debugPrint('TdoaService: unavailable — $error');
      _emit(const TdoaLiveState.unavailable());
    }
  }

  void _update() {
    if (!_recordingLoaded || !_calibrationLoaded) return;
    _emit(
      TdoaLiveState.fromSnapshots(
        recordingValue: _recordingValue,
        calibrationValue: _calibrationValue,
      ),
    );
  }

  void _fail(String path, Object error) {
    debugPrint('TdoaService: $path read failed — $error');
    _emit(
      const TdoaLiveState.unavailable('The sensor database refused the read.'),
    );
  }

  void _emit(TdoaLiveState state) {
    _current = state;
    if (!_controller.isClosed) _controller.add(state);
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    _controller.close();
  }
}
