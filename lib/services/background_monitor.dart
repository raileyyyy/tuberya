import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../core/config/env.dart';
import '../core/config/firebase_emulators.dart';
import '../features/auth/auth_service.dart';
import 'leak_alert_notifications.dart';
import 'monitoring_service.dart';
import 'settings_service.dart';

/// Messages between the app and the background monitor.
abstract final class MonitorMessage {
  /// App → monitor: the app is on screen and monitors itself. The monitor
  /// pauses and answers [standby].
  static const foreground = 'foreground';

  /// App → monitor: the app is hidden; the monitor takes over.
  static const background = 'background';

  /// App → monitor, every [BackgroundMonitor.heartbeatInterval] while the
  /// app is on screen.
  static const heartbeat = 'heartbeat';

  /// Monitor → app: paused, with everything it detected saved.
  static const standby = 'standby';
}

/// Which of the two monitors should be watching the sensors. The app
/// monitors while it is on screen and sends heartbeats. If the heartbeats
/// stop without a goodbye (the app was killed while on screen), the
/// background monitor takes over after [heartbeatTimeout].
class MonitorRole {
  MonitorRole({
    required bool appVisible,
    required DateTime now,
    this.heartbeatTimeout = const Duration(seconds: 60),
  }) : _appVisible = appVisible,
       _lastHeartbeat = now;

  final Duration heartbeatTimeout;
  bool _appVisible;
  DateTime _lastHeartbeat;

  bool get appVisible => _appVisible;

  void appShown(DateTime now) {
    _appVisible = true;
    _lastHeartbeat = now;
  }

  void appHidden() => _appVisible = false;

  void heartbeat(DateTime now) => appShown(now);

  /// Whether the background monitor should be watching at [now].
  bool backgroundShouldMonitor(DateTime now) =>
      !_appVisible || now.difference(_lastHeartbeat) > heartbeatTimeout;
}

/// Keeps leak monitoring running when TuBerya is not on screen.
///
/// An Android foreground service (with its ongoing "TuBerya is monitoring"
/// notification) runs [BackgroundMonitorHandler] in its own isolate. That
/// handler runs a second [MonitoringService] and posts a phone notification
/// for each new incident event. It keeps running when the app is swiped
/// away and restarts after a reboot. It stops when the user turns leak
/// alerts off, signs out, or force-stops the app.
///
/// Only one monitor is active at a time, so an incident is recorded and
/// announced once: this app's while it is on screen, the service's while it
/// is hidden. Both keep incidents in the same local store.
class BackgroundMonitor {
  BackgroundMonitor._();
  static final instance = BackgroundMonitor._();

  static const int serviceId = 4201;
  static const Duration heartbeatInterval = Duration(seconds: 20);
  static const String notificationTitle = 'TuBerya is monitoring';
  static const String notificationText = 'Watching your pipe for leaks';

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool _initialized = false;
  bool _visible = true;
  bool _running = false;
  Timer? _heartbeat;
  Completer<void>? _standby;
  Future<void> _sync = Future.value();

  /// Call before [MonitoringService.start]: if the service is already
  /// running (the app was reopened after being swiped away), monitoring is
  /// taken back from it first.
  Future<void> init() async {
    if (!supported || _initialized) return;
    _initialized = true;
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'background_monitoring',
        channelName: 'Background monitoring',
        channelDescription:
            'Shown while TuBerya watches the sensors in the background.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // Checks the app's heartbeat; monitoring itself is event-driven.
        eventAction: ForegroundTaskEventAction.repeat(15000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
    try {
      _running = await FlutterForegroundTask.isRunningService;
    } catch (error) {
      debugPrint('Background monitoring unavailable: $error');
      return;
    }
    if (_running) await _takeBack();
    _startHeartbeat();
    AuthService.instance.authStateChanges().listen((_) => sync());
    SettingsService.instance.watchSettings().listen((_) => sync());
  }

  /// Runs the service when an approved, signed-in user has leak alerts on
  /// and notifications allowed; stops it otherwise.
  Future<void> sync() =>
      _sync = _sync.then((_) => _syncNow()).catchError((Object error) {
        debugPrint('Background monitoring: $error');
      });

  Future<void> _syncNow() async {
    if (!supported || !_initialized) return;
    final user = AuthService.instance.currentUser;
    // A saved session not restored yet (app starting): leave the service as
    // it is until it is.
    if (user == null && _hasSavedSession()) return;
    final wanted =
        user != null &&
        user.isApproved &&
        !AuthService.instance.needsEmailVerification &&
        SettingsService.instance.settings.pushNotifications &&
        await FlutterForegroundTask.checkNotificationPermission() ==
            NotificationPermission.granted;
    _running = await FlutterForegroundTask.isRunningService;
    if (!wanted) {
      if (_running) await FlutterForegroundTask.stopService();
      _running = false;
      return;
    }
    if (_running) return;
    final result = await FlutterForegroundTask.startService(
      serviceId: serviceId,
      serviceTypes: [ForegroundServiceTypes.specialUse],
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      callback: startBackgroundMonitor,
    );
    _running = result is ServiceRequestSuccess;
    if (!_running) {
      debugPrint('Background monitoring did not start: $result');
    } else if (!_visible) {
      FlutterForegroundTask.sendDataToTask(MonitorMessage.background);
    }
  }

  /// Turns leak alerts on for this phone. Asks for notification permission
  /// and, if needed, to be exempt from battery optimisation so Android does
  /// not stop the monitor.
  Future<void> enable() async {
    if (!supported) {
      throw StateError('Leak alerts on the phone are available on Android.');
    }
    var permission = await FlutterForegroundTask.checkNotificationPermission();
    if (permission != NotificationPermission.granted) {
      permission = await FlutterForegroundTask.requestNotificationPermission();
    }
    if (permission != NotificationPermission.granted) {
      throw StateError(
        'Notifications are blocked. Allow them for TuBerya in your phone '
        'settings.',
      );
    }
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
    await SettingsService.instance.setPushNotifications(true);
    await sync();
  }

  Future<void> disable() async {
    await SettingsService.instance.setPushNotifications(false);
    await sync();
  }

  /// The app left the screen. Call after the app's own monitoring paused
  /// and saved its records.
  Future<void> appHidden() async {
    _visible = false;
    _heartbeat?.cancel();
    if (await _isRunning()) {
      FlutterForegroundTask.sendDataToTask(MonitorMessage.background);
    }
  }

  /// The app is back on screen. Returns once the service has paused, so the
  /// app can reload the records it saved and resume monitoring.
  Future<void> appShown() async {
    _visible = true;
    _startHeartbeat();
    await _takeBack();
  }

  Future<void> _takeBack() async {
    if (!await _isRunning()) return;
    final standby = _standby = Completer<void>();
    FlutterForegroundTask.sendDataToTask(MonitorMessage.foreground);
    // A service that is still starting answers once it is ready; it starts
    // paused in that case anyway.
    await standby.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    if (identical(_standby, standby)) _standby = null;
  }

  void _startHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(heartbeatInterval, (_) {
      if (_running && _visible) {
        FlutterForegroundTask.sendDataToTask(MonitorMessage.heartbeat);
      }
    });
  }

  static bool _hasSavedSession() {
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _isRunning() async {
    if (!supported || !_initialized) return false;
    try {
      return _running = await FlutterForegroundTask.isRunningService;
    } catch (_) {
      return false;
    }
  }

  void _onTaskData(Object data) {
    if (data == MonitorMessage.standby) {
      final standby = _standby;
      if (standby != null && !standby.isCompleted) standby.complete();
    }
  }
}

/// Entry point of the foreground service's isolate.
@pragma('vm:entry-point')
void startBackgroundMonitor() {
  FlutterForegroundTask.setTaskHandler(BackgroundMonitorHandler());
}

/// Runs in the foreground service's isolate: its own Firebase connection,
/// signed-in session, settings and [MonitoringService].
class BackgroundMonitorHandler extends TaskHandler {
  MonitorRole? _role;
  bool _active = false;
  StreamSubscription<LocalNotice>? _notices;
  Future<void> _queue = Future.value();

  void _enqueue(Future<void> Function() task) {
    _queue = _queue.then((_) => task()).catchError((Object error) {
      debugPrint('Background monitor: $error');
    });
  }

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Started from the app, the app is on screen and monitoring itself.
    // Started by the system (after a reboot or an app update), nobody is.
    _role = MonitorRole(
      appVisible: starter == TaskStarter.developer,
      now: DateTime.now(),
    );
    _enqueue(() async {
      WidgetsFlutterBinding.ensureInitialized();
      await Env.load();
      await Firebase.initializeApp(options: Env.firebaseOptions);
      await FirebaseEmulators.connect();
      await SettingsService.instance.init();
      await AuthService.instance.restoreSession();
      await LeakAlertNotifications.instance.init();
      final monitoring = MonitoringService.instance;
      await monitoring.start(paused: true);
      _notices = monitoring.notices.listen(_notify);
    });
    _reconcile();
  }

  @override
  void onReceiveData(Object data) {
    final role = _role;
    if (role == null) return;
    final now = DateTime.now();
    switch (data) {
      case MonitorMessage.foreground:
        role.appShown(now);
        _reconcile();
        _enqueue(() async {
          FlutterForegroundTask.sendDataToMain(MonitorMessage.standby);
        });
      case MonitorMessage.background:
        role.appHidden();
        _reconcile();
      case MonitorMessage.heartbeat:
        role.heartbeat(now);
        _reconcile();
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) => _reconcile();

  void _reconcile() {
    final role = _role;
    if (role == null) return;
    final monitor = role.backgroundShouldMonitor(DateTime.now());
    _enqueue(() async {
      final monitoring = MonitoringService.instance;
      if (monitor && !_active) {
        _active = true;
        await monitoring.reloadFromStore();
        monitoring.resume();
      } else if (!monitor && _active) {
        _active = false;
        monitoring.pause();
        await monitoring.idle;
      }
    });
  }

  void _notify(LocalNotice notice) {
    if (!_active) return;
    final settings = SettingsService.instance.settings;
    if (!settings.pushNotifications) return;
    LeakAlertNotifications.instance.show(
      notice,
      details: settings.notificationDetails,
    );
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _enqueue(() async {
      await _notices?.cancel();
      if (_active) {
        _active = false;
        MonitoringService.instance.pause();
        await MonitoringService.instance.idle;
      }
    });
    await _queue;
  }
}
