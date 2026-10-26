class UserSettings {
  static const UserSettings defaults = UserSettings();

  final bool darkMode;
  final bool pushNotifications;
  final bool notificationDetails;

  const UserSettings({
    this.darkMode = false,
    this.pushNotifications = true,
    this.notificationDetails = false,
  });

  factory UserSettings.fromMap(Map<String, dynamic> row) {
    return UserSettings(
      darkMode: row['dark_mode'] as bool? ?? defaults.darkMode,
      pushNotifications:
          row['push_notifications'] as bool? ?? defaults.pushNotifications,
      notificationDetails: row['notification_details'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'dark_mode': darkMode,
      'push_notifications': pushNotifications,
      'notification_details': notificationDetails,
    };
  }

  UserSettings copyWith({
    bool? darkMode,
    bool? pushNotifications,
    bool? notificationDetails,
  }) {
    return UserSettings(
      darkMode: darkMode ?? this.darkMode,
      pushNotifications: pushNotifications ?? this.pushNotifications,
      notificationDetails: notificationDetails ?? this.notificationDetails,
    );
  }
}
