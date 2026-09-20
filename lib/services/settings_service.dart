import 'dart:async';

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

  static const String _darkModeKey = 'isDarkMode';
  static const String _pushNotificationsKey = 'pushNotifications';

  CollectionReference<Map<String, dynamic>> get _userSettings =>
      FirebaseFirestore.instance.collection('user_settings');

  final StreamController<UserSettings> _settingsController =
      StreamController<UserSettings>.broadcast();

  SharedPreferences? _prefs;
  StreamSubscription<AppUser?>? _authSubscription;
  bool _isInitialized = false;

  UserSettings _settings = UserSettings.defaults;
  UserSettings get settings => _settings;

  Stream<UserSettings> watchSettings() async* {
    yield _settings;
    yield* _settingsController.stream;
  }

  Future<void> init() async {
    if (_isInitialized) return;

    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    _settings = UserSettings(
      darkMode: prefs.getBool(_darkModeKey) ?? UserSettings.defaults.darkMode,
      pushNotifications: prefs.getBool(_pushNotificationsKey) ??
          UserSettings.defaults.pushNotifications,
    );

    _authSubscription =
        AuthService.instance.authStateChanges().listen(_onAuthStateChanged);
    _isInitialized = true;
    _settingsController.add(_settings);
  }

  Future<void> setDarkMode(bool value) {
    return _apply(_settings.copyWith(darkMode: value));
  }

  Future<void> setPushNotifications(bool value) {
    return _apply(_settings.copyWith(pushNotifications: value));
  }

  Future<void> _apply(UserSettings next) async {
    _settings = next;
    _settingsController.add(next);

    await _saveLocally(next);

    unawaited(_saveRemotely(next));
  }

  Future<void> _saveLocally(UserSettings settings) async {
    final prefs = _prefs;
    if (prefs == null) return;

    await prefs.setBool(_darkModeKey, settings.darkMode);
    await prefs.setBool(_pushNotificationsKey, settings.pushNotifications);
  }

  Future<void> _saveRemotely(UserSettings settings) async {
    final userId = AuthService.instance.currentUser?.id;
    if (userId == null) return;

    try {
      await _userSettings.doc(userId).set(settings.toMap());
    } on FirebaseException catch (error) {
      debugPrint('SettingsService: could not save settings — $error');
    }
  }

  Future<void> _onAuthStateChanged(AppUser? user) async {
    if (user == null) return;
    await _adoptRemoteSettings(user.id);
  }

  Future<void> _adoptRemoteSettings(String userId) async {
    try {
      final snapshot = await _userSettings.doc(userId).get();
      final row = snapshot.data();

      if (row == null) {
        unawaited(_saveRemotely(_settings));
        return;
      }

      _settings = UserSettings.fromMap(row);
      _settingsController.add(_settings);
      await _saveLocally(_settings);
    } on FirebaseException catch (error) {
      debugPrint('SettingsService: could not load settings — $error');
    }
  }

  void dispose() {
    _authSubscription?.cancel();
    _settingsController.close();
  }
}
