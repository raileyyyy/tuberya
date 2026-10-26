import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/auth/auth_service.dart';
import '../models/app_user.dart';
import '../models/user_settings.dart';

class SettingsService {
  SettingsService._internal();
  static final SettingsService instance = SettingsService._internal();
  factory SettingsService() => instance;
  @visibleForTesting
  SettingsService.forTesting(SharedPreferences preferences, {String? userId}) {
    _prefs = preferences;
    _userId = userId;
    _initialized = true;
    _settings = UserSettings(
      darkMode: preferences.getBool('isDarkMode') ?? false,
    );
  }
  final _controller = StreamController<UserSettings>.broadcast();
  SharedPreferences? _prefs;
  StreamSubscription<AppUser?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _remoteSubscription;
  String? _userId;
  bool _initialized = false;
  UserSettings _settings = UserSettings.defaults;
  UserSettings get settings => _settings;

  Stream<UserSettings> watchSettings() async* {
    yield _settings;
    yield* _controller.stream;
  }

  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    _settings = UserSettings(darkMode: _prefs!.getBool('isDarkMode') ?? false);
    _authSubscription = AuthService.instance.authStateChanges().listen(
      _adoptUser,
    );
    _initialized = true;
    await _adoptUser(AuthService.instance.currentUser);
  }

  // Appearance belongs to this device and must work without Firebase access.
  Future<void> setDarkMode(bool value) async {
    _settings = _settings.copyWith(darkMode: value);
    _controller.add(_settings);
    await _prefs?.setBool('isDarkMode', value);
    final uid = _userId;
    if (uid != null) {
      await _prefs?.setString('settings:$uid', jsonEncode(_settings.toMap()));
    }
  }

  Future<void> setPushNotifications(bool value) =>
      _apply({'push_notifications': value});
  Future<void> setNotificationDetails(bool value) =>
      _apply({'notification_details': value});

  Future<void> _apply(Map<String, dynamic> patch) async {
    final uid = _userId;
    UserSettings next = UserSettings.fromMap({..._settings.toMap(), ...patch});
    // Do not display a saved privacy choice until the server accepts it.
    if (uid != null) {
      final db = FirebaseFirestore.instance;
      final ref = db.collection('user_settings').doc(uid);
      next = await db.runTransaction((tx) async {
        final snapshot = await tx.get(ref);
        final row = {
          ...UserSettings.defaults.toMap(),
          ...?snapshot.data(),
          ...patch,
        };
        tx.set(ref, row, SetOptions(merge: true));
        return UserSettings.fromMap(row);
      });
    }
    if (uid != _userId) return;
    next = next.copyWith(darkMode: _settings.darkMode);
    _settings = next;
    _controller.add(next);
    await _prefs?.setBool('isDarkMode', next.darkMode);
    if (uid != null) {
      await _prefs?.setString('settings:$uid', jsonEncode(next.toMap()));
    }
  }

  Future<void> _adoptUser(AppUser? user) async {
    final uid = user?.id;
    if (uid == _userId) return;
    _userId = uid;
    await _remoteSubscription?.cancel();
    if (uid != _userId) return;
    _settings = UserSettings(darkMode: _prefs?.getBool('isDarkMode') ?? false);
    final cached = uid == null ? null : _prefs?.getString('settings:$uid');
    if (cached != null) {
      try {
        _settings = UserSettings.fromMap(
          Map<String, dynamic>.from(jsonDecode(cached) as Map),
        ).copyWith(darkMode: _prefs?.getBool('isDarkMode') ?? false);
      } catch (_) {
        /* Ignore an invalid local cache. */
      }
    }
    _controller.add(_settings);
    if (uid == null) return;
    try {
      _remoteSubscription = FirebaseFirestore.instance
          .collection('user_settings')
          .doc(uid)
          .snapshots()
          .listen(
            (snapshot) {
              if (uid != _userId || snapshot.metadata.hasPendingWrites) return;
              final row = snapshot.data();
              if (row == null) return;
              _settings = UserSettings.fromMap(
                row,
              ).copyWith(darkMode: _settings.darkMode);
              _controller.add(_settings);
              unawaited(
                _prefs?.setString(
                  'settings:$uid',
                  jsonEncode(_settings.toMap()),
                ),
              );
            },
            onError: (Object error) =>
                debugPrint('Settings could not be loaded: $error'),
          );
    } catch (error) {
      debugPrint('Settings could not be loaded: $error');
    }
  }

  void dispose() {
    _authSubscription?.cancel();
    _remoteSubscription?.cancel();
    _controller.close();
  }
}
