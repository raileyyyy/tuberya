class AppRoutes {
  AppRoutes._();

  // Startup
  static const String startup = '/startup';
  static const String onboarding = '/onboarding';

  // Auth
  static const String login = '/login';
  static const String register = '/register';

  // Resident routes
  static const String residentHome = '/resident/home';
  static const String alerts = '/resident/alerts';
  static const String alertHistory = '/resident/alert-history';
  static const String alertDetail = '/resident/alert-detail';
  static const String segmentDetail = '/resident/segment-detail';
  static const String sensorConnections = '/resident/sensor-connections';
  static const String reports = '/resident/reports';
  static const String settings = '/resident/settings';

  // Admin routes
  static const String adminDashboard = '/admin/dashboard';
  static const String nodeManagement = '/admin/node-management';
  static const String systemConfig = '/admin/system-config';
  static const String systemDiagnostics = '/admin/system-diagnostics';
  static const String adminSettings = '/admin/settings';
}
