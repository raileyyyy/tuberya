import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../core/config/env.dart';
import '../features/auth/auth_service.dart';
import '../models/app_user.dart';
import 'settings_service.dart';

@pragma('vm:entry-point')
Future<void> handleBackgroundPush(RemoteMessage message) async {
  // Inbox entries are created by the server, including when the app is closed.
  await Env.load();
  await Firebase.initializeApp(options: Env.firebaseOptions);
}

class PushNotificationService {
  PushNotificationService._();
  static final instance = PushNotificationService._();
  String? _token;
  String? _ownerId;
  bool _suspended = false;
  int _generation = 0;
  final Set<Future<void>> _pendingWrites = {};
  String? pendingAlertId;
  String? pendingRecipientId;
  void Function(String alertId)? onOpenAlert;
  bool get supported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;
  final _foreground = StreamController<RemoteMessage>.broadcast();
  Stream<RemoteMessage> get foregroundMessages => _foreground.stream;

  Future<void> init() async {
    if (!supported) return;
    if (!kIsWeb) FirebaseMessaging.onBackgroundMessage(handleBackgroundPush);
    FirebaseMessaging.onMessage.listen(_foreground.add);
    FirebaseMessaging.onMessageOpenedApp.listen(_opened);
    FirebaseMessaging.instance.onTokenRefresh.listen((token) async {
      try {
        await _storeToken(token);
      } catch (error) {
        debugPrint('Push token update failed: $error');
      }
    });
    AuthService.instance.beforeSignOut = () async {
      _suspended = true;
      await unregister();
    };
    AuthService.instance.authStateChanges().listen((user) {
      _suspended = false;
      _onUser(user);
    });
    SettingsService.instance.watchSettings().listen(
      (_) => _onUser(AuthService.instance.currentUser),
    );
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _opened(initial);
    } catch (error) {
      debugPrint('Initial push could not be read: $error');
    }
  }

  void _opened(RemoteMessage message) {
    final alertId = message.data['alert_id'];
    final recipientId = message.data['recipient_id'];
    final uid = AuthService.instance.currentUser?.id;
    if (alertId == null || alertId.isEmpty || alertId.contains('/')) return;
    if (uid != null && recipientId != uid) return;
    pendingAlertId = alertId;
    pendingRecipientId = recipientId;
    onOpenAlert?.call(alertId);
  }

  Future<void> _onUser(AppUser? user) async {
    if (user != null &&
        pendingRecipientId != null &&
        pendingRecipientId != user.id) {
      pendingAlertId = null;
      pendingRecipientId = null;
    }
    if (_suspended ||
        !supported ||
        user?.isApproved != true ||
        AuthService.instance.needsEmailVerification) {
      return;
    }
    if (!SettingsService.instance.settings.pushNotifications) return;
    if (_ownerId == user!.id && _token != null) return;
    final generation = _generation;
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional) {
        final token = await FirebaseMessaging.instance.getToken(
          vapidKey: kIsWeb ? Env.webPushVapidKey : null,
        );
        if (token != null) await _storeToken(token, generation: generation);
      }
    } catch (error) {
      debugPrint('Push registration unavailable: $error');
    }
  }

  Future<void> enable() async {
    _suspended = false;
    final uid = AuthService.instance.currentUser?.id;
    final generation = _generation;
    if (!supported) {
      throw StateError(
        'Push notifications are available on Android and supported web browsers.',
      );
    }
    if (kIsWeb && (Env.webPushVapidKey?.isEmpty ?? true)) {
      throw StateError(
        'Web push needs the Firebase web push key and service-worker configuration.',
      );
    }
    final permission = await FirebaseMessaging.instance.requestPermission();
    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional) {
      throw StateError(
        'Notifications are blocked. Allow them in your device or browser settings.',
      );
    }
    final token = await FirebaseMessaging.instance.getToken(
      vapidKey: kIsWeb ? Env.webPushVapidKey : null,
    );
    if (token == null) {
      throw StateError('The device could not register for push notifications.');
    }
    if (uid == null ||
        uid != AuthService.instance.currentUser?.id ||
        generation != _generation) {
      throw StateError('Your session changed. Please try again.');
    }
    await _storeToken(token, generation: generation, explicit: true);
    await SettingsService.instance.setPushNotifications(true);
  }

  Future<void> disable() async {
    await SettingsService.instance.setPushNotifications(false);
    await unregister();
  }

  Future<void> _storeToken(
    String token, {
    int? generation,
    bool explicit = false,
  }) async {
    final epoch = generation ?? _generation;
    if (_suspended ||
        epoch != _generation ||
        (!explicit && !SettingsService.instance.settings.pushNotifications)) {
      return;
    }
    final operation = _writeToken(token, epoch);
    _pendingWrites.add(operation);
    try {
      await operation;
    } finally {
      _pendingWrites.remove(operation);
    }
  }

  Future<void> _writeToken(String token, int epoch) async {
    final user = AuthService.instance.currentUser;
    if (user == null ||
        !user.isApproved ||
        AuthService.instance.needsEmailVerification) {
      return;
    }
    if (_token != null && _token != token && _ownerId != null) {
      await _devices(_ownerId!).doc(_id(_token!)).delete();
    }
    await _devices(user.id).doc(_id(token)).set({
      'token': token,
      'platform': kIsWeb ? 'web' : 'android',
      'updated_at': FieldValue.serverTimestamp(),
    });
    // A sign-out can happen while the registration write is pending.
    if (AuthService.instance.currentUser?.id != user.id ||
        epoch != _generation ||
        _suspended) {
      await _devices(user.id).doc(_id(token)).delete();
      return;
    }
    _ownerId = user.id;
    _token = token;
  }

  CollectionReference<Map<String, dynamic>> _devices(String uid) =>
      FirebaseFirestore.instance
          .collection('profiles')
          .doc(uid)
          .collection('devices');
  String _id(String token) =>
      base64Url.encode(utf8.encode(token)).replaceAll('=', '');

  Future<void> unregister() async {
    if (!supported) return;
    _generation++;
    try {
      await Future.wait(_pendingWrites.toList());
    } catch (_) {
      throw const AuthException(
        'push-disconnect-failed',
        'Could not disconnect notifications on this device. Check your connection and try again.',
      );
    }
    final token = _token;
    final uid = _ownerId;
    if (token != null && uid != null) {
      try {
        await _devices(uid).doc(_id(token)).delete();
        await FirebaseMessaging.instance.deleteToken();
      } catch (_) {
        throw const AuthException(
          'push-disconnect-failed',
          'Could not disconnect notifications on this device. Check your connection and try again.',
        );
      }
    }
    _token = null;
    _ownerId = null;
    pendingAlertId = null;
    pendingRecipientId = null;
  }
}
