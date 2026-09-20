/// General app constants.
class AppConstants {
  AppConstants._();

  static const String appName = 'TuBerya';
  static const String appVersion = '0.1.0';
  static const String appDescription =
      'A multi-sensor IoT device for water pipe leak detection and TDOA-based localization';

  static const String roleResident = 'user';
  static const String roleAdmin = 'admin';

  static const String statusPending = 'pending';
  static const String statusApproved = 'approved';
  static const String statusRejected = 'rejected';
  static const String statusDisabled = 'disabled';

  static const String defaultHouseholdId = 'household-1';

  static const String timeFormat = 'hh:mm a';
  static const String dateFormat = 'MMM d';
  static const String fullDateFormat = 'MMM d, yyyy';
  static const String dateTimeFormat = 'MMM d, yyyy • hh:mm a';

  static const double defaultPadding = 16.0;
  static const double cardBorderRadius = 16.0;
  static const double buttonBorderRadius = 12.0;
  static const double iconSize = 24.0;
}
