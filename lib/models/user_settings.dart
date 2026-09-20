class UserSettings {
  static const UserSettings defaults = UserSettings();

  final bool darkMode;
  final bool pushNotifications;

  const UserSettings({
    this.darkMode = false,
    this.pushNotifications = true,
  });

  factory UserSettings.fromMap(Map<String, dynamic> row) {
    return UserSettings(
      darkMode: row['dark_mode'] as bool? ?? defaults.darkMode,
      pushNotifications:
          row['push_notifications'] as bool? ?? defaults.pushNotifications,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dark_mode': darkMode,
      'push_notifications': pushNotifications,
    };
  }

  UserSettings copyWith({bool? darkMode, bool? pushNotifications}) {
    return UserSettings(
      darkMode: darkMode ?? this.darkMode,
      pushNotifications: pushNotifications ?? this.pushNotifications,
    );
  }
}
