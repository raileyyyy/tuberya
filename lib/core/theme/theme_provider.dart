import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/user_settings.dart';
import '../../services/settings_service.dart';

class ThemeProvider extends ChangeNotifier {
  static final ThemeProvider _instance = ThemeProvider._internal();

  bool _isDarkMode = false;
  bool _isInitialized = false;
  StreamSubscription<UserSettings>? _settingsSubscription;
  final SettingsService _settingsService;

  ThemeProvider._internal() : _settingsService = SettingsService.instance;

  @visibleForTesting
  ThemeProvider.forTesting(SettingsService settings)
    : _settingsService = settings;

  factory ThemeProvider() => _instance;

  bool get isDarkMode => _isDarkMode;
  bool get isInitialized => _isInitialized;

  Future<void> init() async {
    if (_isInitialized) return;

    await _settingsService.init();
    _isDarkMode = _settingsService.settings.darkMode;
    _settingsSubscription = _settingsService.watchSettings().listen(
      _applySettings,
    );
    _isInitialized = true;
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    await setDarkMode(!_isDarkMode);
  }

  Future<void> setDarkMode(bool isDark) async {
    if (_isDarkMode == isDark) return;
    _isDarkMode = isDark;
    notifyListeners();
    await _settingsService.setDarkMode(isDark);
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
