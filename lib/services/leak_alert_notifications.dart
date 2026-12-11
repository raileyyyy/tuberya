import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'monitoring_service.dart';

/// What a leak alert notification says. With [details] off it follows the
/// "show details" privacy setting and names no condition or reading.
class LeakAlertContent {
  const LeakAlertContent({
    required this.id,
    required this.title,
    required this.body,
    required this.payload,
  });

  factory LeakAlertContent.from(LocalNotice notice, {required bool details}) =>
      LeakAlertContent(
        // One notification per incident: an escalation or recurrence
        // replaces the earlier one instead of stacking.
        id: stableId(notice.incidentId),
        title: details ? notice.title : 'TuBerya',
        body: details ? notice.detailBody : notice.genericBody,
        payload: '$payloadPrefix${notice.incidentId}',
      );

  static const String payloadPrefix = 'incident:';

  final int id;
  final String title;
  final String body;
  final String payload;

  /// A positive 31-bit id that is the same in every isolate and run
  /// (FNV-1a), unlike [String.hashCode].
  static int stableId(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash & 0x7fffffff;
  }
}

/// Phone notifications for leak incidents detected on this device. Shown by
/// the background monitor while the app is hidden or closed; inside the app
/// the same events appear as snack bars.
class LeakAlertNotifications {
  LeakAlertNotifications._();
  static final instance = LeakAlertNotifications._();

  static const String channelId = 'leak_alerts';
  static const String channelName = 'Leak alerts';
  static const String channelDescription =
      'Suspected leaks and confirmed leaks detected on this phone.';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// The app was opened by tapping a leak alert.
  bool launchedFromAlert = false;

  /// Called when a leak alert is tapped while the app is running.
  VoidCallback? onOpen;

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// [handleTaps] only in the app's isolate, which owns navigation.
  Future<void> init({bool handleTaps = false}) async {
    if (!supported || _ready) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: handleTaps
            ? (response) {
                if (_isLeakAlert(response.payload)) onOpen?.call();
              }
            : null,
      );
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              channelId,
              channelName,
              description: channelDescription,
              importance: Importance.high,
            ),
          );
      if (handleTaps) {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        launchedFromAlert =
            launch?.didNotificationLaunchApp == true &&
            _isLeakAlert(launch?.notificationResponse?.payload);
      }
      _ready = true;
    } catch (error) {
      debugPrint('Leak alert notifications unavailable: $error');
    }
  }

  Future<void> show(LocalNotice notice, {required bool details}) async {
    if (!_ready) return;
    final content = LeakAlertContent.from(notice, details: details);
    try {
      await _plugin.show(
        id: content.id,
        title: content.title,
        body: content.body,
        payload: content.payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.alarm,
            styleInformation: BigTextStyleInformation(content.body),
            visibility: details
                ? NotificationVisibility.private
                : NotificationVisibility.public,
          ),
        ),
      );
    } catch (error) {
      debugPrint('Leak alert notification failed: $error');
    }
  }

  static bool _isLeakAlert(String? payload) =>
      payload?.startsWith(LeakAlertContent.payloadPrefix) == true;
}
