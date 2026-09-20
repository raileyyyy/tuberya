import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/user_settings.dart';
import '../../services/settings_service.dart';

class ThemeProvider extends ChangeNotifier {
  static final ThemeProvider _instance = ThemeProvider._internal();

  bool _isDarkMode = false;
  bool _isInitialized = false;
  StreamSubscription<UserSettings>? _settingsSubscription;

  ThemeProvider._internal();

  factory ThemeProvider() => _instance;

  bool get isDarkMode => _isDarkMode;
  bool get isInitialized => _isInitialized;

  Future<void> init() async {
    if (_isInitialized) return;

    await SettingsService.instance.init();
    _isDarkMode = SettingsService.instance.settings.darkMode;
    _settingsSubscription =
        SettingsService.instance.watchSettings().listen(_applySettings);
    _isInitialized = true;
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    await setDarkMode(!_isDarkMode);
  }

  Future<void> setDarkMode(bool isDark) async {
    if (_isDarkMode == isDark) return;
    await SettingsService.instance.setDarkMode(isDark);
  }

  void _applySettings(UserSettings settings) {
    if (_isDarkMode == settings.darkMode) return;
    _isDarkMode = settings.darkMode;
    notifyListeners();
  }

  @override
  void dispose() {
    _settingsSubscription?.cancel();
    super.dispose();
  }
}
