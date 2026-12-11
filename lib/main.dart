import 'dart:async';
import 'features/account/screens/privacy_screen.dart';
import 'features/notifications/screens/notifications_screen.dart';
import 'services/push_notification_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/config/env.dart';
import 'core/config/firebase_emulators.dart';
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
import 'services/background_monitor.dart';
import 'services/leak_alert_notifications.dart';
import 'services/monitoring_service.dart';
import 'services/onboarding_service.dart';
import 'services/settings_service.dart';
import 'shared/layouts/admin_shell.dart';
import 'shared/layouts/resident_shell.dart';

final appNavigatorKey = GlobalKey<NavigatorState>();
final appMessengerKey = GlobalKey<ScaffoldMessengerState>();
// Kept for the app's lifetime so pause/resume keep reaching monitoring.
// ignore: unused_element
AppLifecycleListener? _lifecycle;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Env.load();

  await Firebase.initializeApp(options: Env.firebaseOptions);
  await FirebaseEmulators.connect();
  await SettingsService.instance.init();
  await ThemeProvider().init();
  final linkedAlert = Uri.base.queryParameters['alert'];
  if (linkedAlert != null &&
      linkedAlert.isNotEmpty &&
      !linkedAlert.contains('/')) {
    PushNotificationService.instance.pendingAlertId = linkedAlert;
    PushNotificationService.instance.pendingRecipientId =
        Uri.base.queryParameters['recipient'];
  }
  await PushNotificationService.instance.init();
  PushNotificationService.instance.onOpenAlert = (_) {
    final user = AuthService.instance.currentUser;
    final navigator = appNavigatorKey.currentState;
    if (user?.isApproved == true &&
        !AuthService.instance.needsEmailVerification &&
        navigator != null) {
      navigator.pushNamed(AppRoutes.notifications);
    }
  };
  await LeakAlertNotifications.instance.init(handleTaps: true);
  LeakAlertNotifications.instance.onOpen = () {
    final user = AuthService.instance.currentUser;
    final navigator = appNavigatorKey.currentState;
    if (user?.isApproved == true &&
        !AuthService.instance.needsEmailVerification &&
        navigator != null) {
      navigator.pushNamed(AppRoutes.notifications);
    }
  };
  // Takes monitoring back from the background monitor if it is running,
  // before this isolate starts its own.
  await BackgroundMonitor.instance.init();
  await MonitoringService.instance.start();
  // The app monitors while it is on screen. While it is hidden or closed,
  // the background monitor does (when leak alerts are on), so the two hand
  // over on each change.
  _lifecycle = AppLifecycleListener(
    onHide: () async {
      MonitoringService.instance.pause();
      await MonitoringService.instance.idle;
      await BackgroundMonitor.instance.appHidden();
    },
    onShow: () async {
      await BackgroundMonitor.instance.appShown();
      await MonitoringService.instance.reloadFromStore();
      MonitoringService.instance.resume();
    },
  );
  // Incidents classified on this device while the app is on screen. While
  // it is hidden, the background monitor shows them as phone notifications.
  // Previews follow the notification-details privacy setting.
  MonitoringService.instance.notices.listen((notice) {
    if (AuthService.instance.currentUser?.isApproved != true) return;
    final details = SettingsService.instance.settings.notificationDetails;
    appMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          details
              ? '${notice.title}: ${notice.detailBody}'
              : notice.genericBody,
        ),
        action: SnackBarAction(
          label: 'View',
          onPressed: () =>
              appNavigatorKey.currentState?.pushNamed(AppRoutes.notifications),
        ),
      ),
    );
  });
  PushNotificationService.instance.foregroundMessages.listen((message) {
    if (AuthService.instance.currentUser?.isApproved != true ||
        message.data['recipient_id'] != AuthService.instance.currentUser?.id) {
      return;
    }
    appMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          message.notification?.body ??
              'A monitoring notification is available.',
        ),
        action: SnackBarAction(
          label: 'View',
          onPressed: () =>
              appNavigatorKey.currentState?.pushNamed(AppRoutes.notifications),
        ),
      ),
    );
  });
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
            navigatorKey: appNavigatorKey,
            scaffoldMessengerKey: appMessengerKey,
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: themeProvider.isDarkMode
                ? AppTheme.darkTheme
                : AppTheme.lightTheme,
            initialRoute: AppRoutes.startup,
            onGenerateRoute: onGenerateRoute,
          );
        },
      ),
    );
  }

  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    final name = settings.name ?? '';
    final protected =
        name.startsWith('/admin/') ||
        name.startsWith('/resident/') ||
        name.startsWith('/account/');
    if (protected) {
      final auth = AuthService.instance;
      final user = auth.currentUser;
      if (user == null) {
        return MaterialPageRoute(builder: (_) => const LoginScreen());
      }
      if (auth.needsEmailVerification) {
        return MaterialPageRoute(builder: (_) => const VerifyEmailScreen());
      }
      if (!user.isApproved) {
        return MaterialPageRoute(builder: (_) => const PendingApprovalScreen());
      }
      if (name.startsWith('/admin/') && !user.isAdmin) {
        return _errorRoute('Administrator access required');
      }
    }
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
      case AppRoutes.privacy:
        return CupertinoPageRoute(builder: (_) => const PrivacyScreen());
      case AppRoutes.notifications:
        return CupertinoPageRoute(builder: (_) => const NotificationsScreen());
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
          builder: (_) => const AdminShell(initialIndex: 3),
        );
      case AppRoutes.adminSettings:
        return MaterialPageRoute(
          builder: (_) => const AdminShell(initialIndex: 4),
        );
      case AppRoutes.adminNodeManagement:
        return CupertinoPageRoute(builder: (_) => const NodeManagementScreen());
      case AppRoutes.adminApprovals:
        return CupertinoPageRoute(
          builder: (_) => const RegistrationApprovalsScreen(),
        );
      case AppRoutes.adminUserManagement:
        return CupertinoPageRoute(builder: (_) => const UserManagementScreen());

      default:
        return _errorRoute('Page not found');
    }
  }

  static Route<dynamic> _errorRoute(String message) {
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
    final landing = AuthService.instance.landingRouteFor(user);
    if (user.isApproved &&
        !AuthService.instance.needsEmailVerification &&
        (PushNotificationService.instance.pendingAlertId != null ||
            LeakAlertNotifications.instance.launchedFromAlert)) {
      LeakAlertNotifications.instance.launchedFromAlert = false;
      return AppRoutes.notifications;
    }
    return landing;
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
