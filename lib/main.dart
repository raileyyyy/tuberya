import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/constants/app_constants.dart';
import 'core/screens/splash_screen.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/admin/screens/dashboard_screen.dart' as admin;
import 'features/admin/screens/admin_settings_screen.dart';
import 'features/admin/screens/node_management_screen.dart';
import 'features/admin/screens/system_config_screen.dart';
import 'features/admin/screens/system_diagnostics_screen.dart';
import 'features/auth/auth_service.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/register_screen.dart';
import 'features/onboarding/screens/onboarding_screen.dart';
import 'features/resident/screens/alert_detail_screen.dart';
import 'features/resident/screens/alert_history_screen.dart';
import 'features/resident/screens/alerts_screen.dart';
import 'features/resident/screens/home_screen.dart';
import 'features/resident/screens/reports_screen.dart';
import 'features/resident/screens/sensor_connections_screen.dart';
import 'features/resident/screens/settings_screen.dart';
import 'models/leak_alert.dart';
import 'routes/app_routes.dart';
import 'services/onboarding_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeProvider().init();
  runApp(const TuBeryaApp());
}

class TuBeryaApp extends StatelessWidget {
  const TuBeryaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: themeProvider.isDarkMode
                ? AppTheme.darkTheme
                : AppTheme.lightTheme,
            initialRoute: AppRoutes.startup,
            onGenerateRoute: _onGenerateRoute,
          );
        },
      ),
    );
  }

  Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.startup:
        return MaterialPageRoute(builder: (_) => const StartupScreen());

      case AppRoutes.onboarding:
        return MaterialPageRoute(builder: (_) => const OnboardingScreen());

      case AppRoutes.login:
        return MaterialPageRoute(builder: (_) => const LoginScreen());
      case AppRoutes.register:
        return MaterialPageRoute(builder: (_) => const RegisterScreen());

      case AppRoutes.residentHome:
        return MaterialPageRoute(builder: (_) => const HomeScreen());
      case AppRoutes.alerts:
        return MaterialPageRoute(builder: (_) => const AlertsScreen());
      case AppRoutes.alertHistory:
        return MaterialPageRoute(builder: (_) => const AlertHistoryScreen());
      case AppRoutes.reports:
        return MaterialPageRoute(builder: (_) => const ReportsScreen());
      case AppRoutes.settings:
        return MaterialPageRoute(builder: (_) => const SettingsScreen());
      case AppRoutes.sensorConnections:
        return MaterialPageRoute(builder: (_) => const SensorConnectionsScreen());
      case AppRoutes.alertDetail:
        final alert = settings.arguments as LeakAlert?;
        if (alert != null) {
          return MaterialPageRoute(
            builder: (_) => AlertDetailScreen(alert: alert),
          );
        }
        return _errorRoute('Alert not found');

      case AppRoutes.adminDashboard:
        return MaterialPageRoute(builder: (_) => const admin.DashboardScreen());
      case AppRoutes.nodeManagement:
        return MaterialPageRoute(builder: (_) => const NodeManagementScreen());
      case AppRoutes.systemConfig:
        return MaterialPageRoute(builder: (_) => const SystemConfigScreen());
      case AppRoutes.systemDiagnostics:
        return MaterialPageRoute(
          builder: (_) => const SystemDiagnosticsScreen(),
        );
      case AppRoutes.adminSettings:
        return MaterialPageRoute(builder: (_) => const AdminSettingsScreen());

      default:
        return _errorRoute('Page not found');
    }
  }

  Route<dynamic> _errorRoute(String message) {
    return MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Error')),
        body: Center(child: Text(message)),
      ),
    );
  }
}

/// Resolves, in order: a minimum splash duration (so the logo doesn't just
/// flash), onboarding completion, and the current session's role — then
/// routes to the right screen.
class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  static const _minimumSplashDuration = Duration(milliseconds: 1400);

  late final Future<String> _resolvedRoute = _resolveStartupRoute();

  Future<String> _resolveStartupRoute() async {
    final results = await Future.wait([
      Future<void>.delayed(_minimumSplashDuration),
      OnboardingService.isOnboardingComplete(),
      AuthService.instance.restoreSession(),
    ]);

    final onboardingComplete = results[1] as bool;
    if (!onboardingComplete) {
      return AppRoutes.onboarding;
    }

    final hasSession = results[2] as bool;
    if (!hasSession) {
      return AppRoutes.login;
    }

    final role =
        AuthService.instance.currentUser?.role ?? AppConstants.roleResident;
    return AuthService.instance.routeForRole(role);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _resolvedRoute,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SplashScreen();
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.pushReplacementNamed(context, snapshot.data!);
        });

        return const SplashScreen();
      },
    );
  }
}
