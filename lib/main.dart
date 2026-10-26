import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/config/env.dart';
import 'core/constants/app_constants.dart';
import 'core/screens/splash_screen.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/admin/screens/node_management_screen.dart';
import 'features/admin/screens/registration_approvals_screen.dart';
import 'features/admin/screens/user_management_screen.dart';
import 'features/auth/auth_service.dart';
import 'features/auth/screens/link_phone_screen.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/pending_approval_screen.dart';
import 'features/auth/screens/phone_login_screen.dart';
import 'features/auth/screens/register_screen.dart';
import 'features/auth/screens/reset_screen.dart';
import 'features/auth/screens/verify_email_screen.dart';
import 'features/onboarding/screens/onboarding_screen.dart';
import 'features/resident/screens/alert_detail_screen.dart';
import 'features/resident/screens/sensor_connections_screen.dart';
import 'features/resident/screens/settings_screen.dart';
import 'models/leak_alert.dart';
import 'routes/app_routes.dart';
import 'services/onboarding_service.dart';
import 'services/settings_service.dart';
import 'shared/layouts/admin_shell.dart';
import 'shared/layouts/resident_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Env.load();

  await Firebase.initializeApp(options: Env.firebaseOptions);
  await SettingsService.instance.init();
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
      case AppRoutes.phoneLogin:
        return CupertinoPageRoute(builder: (_) => const PhoneLoginScreen());
      case AppRoutes.verifyEmail:
        return MaterialPageRoute(builder: (_) => const VerifyEmailScreen());
      case AppRoutes.pendingApproval:
        return MaterialPageRoute(builder: (_) => const PendingApprovalScreen());
      case AppRoutes.forgotPassword:
        return MaterialPageRoute(builder: (_) => const ResetScreen());
      case AppRoutes.linkPhone:
        return CupertinoPageRoute(builder: (_) => const LinkPhoneScreen());

      case AppRoutes.residentHome:
        return MaterialPageRoute(builder: (_) => const ResidentShell());
      case AppRoutes.alerts:
        return MaterialPageRoute(
          builder: (_) => const ResidentShell(initialIndex: 1),
        );
      case AppRoutes.alertHistory:
        return MaterialPageRoute(
          builder: (_) => const ResidentShell(initialIndex: 2),
        );
      case AppRoutes.reports:
        return MaterialPageRoute(
          builder: (_) => const ResidentShell(initialIndex: 3),
        );
      case AppRoutes.settings:
        return CupertinoPageRoute(builder: (_) => const SettingsScreen());
      case AppRoutes.sensorConnections:
        return CupertinoPageRoute(
          builder: (_) => const SensorConnectionsScreen(),
        );
      case AppRoutes.alertDetail:
        final alert = settings.arguments as LeakAlert?;
        if (alert != null) {
          return CupertinoPageRoute(
            builder: (_) => AlertDetailScreen(alert: alert),
          );
        }
        return _errorRoute('Alert not found');

      case AppRoutes.adminDashboard:
        return MaterialPageRoute(builder: (_) => const AdminShell());
      case AppRoutes.adminAnalysis:
        return MaterialPageRoute(
          builder: (_) => const AdminShell(initialIndex: 1),
        );
      case AppRoutes.adminConfig:
        return MaterialPageRoute(
          builder: (_) => const AdminShell(initialIndex: 2),
        );
      case AppRoutes.adminSettings:
        return MaterialPageRoute(
          builder: (_) => const AdminShell(initialIndex: 3),
        );
      case AppRoutes.adminNodeManagement:
        return CupertinoPageRoute(builder: (_) => const NodeManagementScreen());
      case AppRoutes.adminApprovals:
        return CupertinoPageRoute(
          builder: (_) => const RegistrationApprovalsScreen(),
        );
      case AppRoutes.adminUserManagement:
        return CupertinoPageRoute(
          builder: (_) => const UserManagementScreen(),
        );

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

    final user = AuthService.instance.currentUser;
    if (user == null) return AppRoutes.login;
    return AuthService.instance.landingRouteFor(user);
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
