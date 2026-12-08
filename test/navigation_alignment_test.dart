import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:tuberya/core/screens/splash_screen.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/core/theme/theme_provider.dart';
import 'package:tuberya/features/admin/screens/admin_settings_screen.dart';
import 'package:tuberya/features/admin/screens/analysis_screen.dart';
import 'package:tuberya/features/admin/screens/node_management_screen.dart';
import 'package:tuberya/features/admin/screens/system_config_screen.dart';
import 'package:tuberya/features/auth/screens/link_phone_screen.dart';
import 'package:tuberya/features/auth/screens/login_screen.dart';
import 'package:tuberya/features/auth/screens/pending_approval_screen.dart';
import 'package:tuberya/features/auth/screens/phone_login_screen.dart';
import 'package:tuberya/features/auth/screens/register_screen.dart';
import 'package:tuberya/features/auth/screens/verify_email_screen.dart';
import 'package:tuberya/features/onboarding/screens/onboarding_screen.dart';
import 'package:tuberya/features/resident/screens/alert_detail_screen.dart';
import 'package:tuberya/features/resident/screens/home_screen.dart';
import 'package:tuberya/features/resident/screens/reports_screen.dart';
import 'package:tuberya/features/resident/screens/sensor_connections_screen.dart';
import 'package:tuberya/features/resident/screens/settings_screen.dart';
import 'package:tuberya/features/auth/auth_service.dart';
import 'package:tuberya/main.dart';
import 'package:tuberya/models/app_user.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/routes/app_routes.dart';
import 'package:tuberya/shared/layouts/admin_shell.dart';
import 'package:tuberya/shared/layouts/resident_shell.dart';
import 'package:tuberya/shared/widgets/app_header_banner.dart';
import 'package:tuberya/shared/widgets/custom_button.dart';
import 'package:tuberya/shared/widgets/tuberya_navigation_bar.dart';

final _alert = LeakAlert(
  id: 'local-layout-only',
  pipeSegmentId: 'local-layout-only',
  segmentLabel: 'Between Sensor A and Sensor B',
  severity: 'leak_detected',
  triggeredAt: DateTime(2026, 10, 20),
  status: LeakAlert.statusActive,
  explanation: 'Layout fixture only.',
  suggestedAction: 'Inspect the monitored segment.',
);

Future<void> _mount(
  WidgetTester tester,
  Widget screen, {
  double scale = 1,
  bool dark = false,
  RouteFactory? routes,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>.value(
      value: ThemeProvider(),
      child: MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 24, bottom: 24),
          ),
          child: child!,
        ),
        onGenerateRoute: routes,
        home: screen,
      ),
    ),
  );
  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/branding/tuberya-mark.png'),
      tester.element(find.byType(MaterialApp)),
    );
  });
  // A fixed pump avoids advancing verification polls and sensor simulation.
  await tester.pump(const Duration(milliseconds: 100));
}

Widget _routePage(Route<dynamic> route, BuildContext context) {
  if (route is MaterialPageRoute) return route.builder(context);
  if (route is CupertinoPageRoute) return route.builder(context);
  throw StateError('Unexpected page route: ${route.runtimeType}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    final poppins = FontLoader('Poppins')
      ..addFont(rootBundle.load('assets/fonts/Poppins-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Poppins-Bold.ttf'));
    await Future.wait([inter.load(), poppins.load()]);
    // Without a Firebase app, monitoring stays idle and no remote reads occur.
  });

  testWidgets('named routes select the matching resident and admin tabs', (
    tester,
  ) async {
    // Protected routes now require an approved session; without one they
    // correctly fall back to the login screen.
    AuthService.instance.debugSetCurrentUser(
      const AppUser(
        id: 'route-test-admin',
        name: 'Route Test',
        role: 'admin',
        requestedRole: 'admin',
        status: 'approved',
      ),
    );
    addTearDown(() => AuthService.instance.debugSetCurrentUser(null));
    await _mount(tester, const SizedBox());
    final context = tester.element(find.byType(SizedBox).first);
    // Read the real route factory without mounting startup or its auth flow.
    final routes = TuBeryaApp.onGenerateRoute;
    for (final entry in {
      AppRoutes.adminDashboard: 0,
      AppRoutes.adminAnalysis: 1,
      AppRoutes.adminConfig: 3,
      AppRoutes.adminSettings: 4,
    }.entries) {
      final route = routes(RouteSettings(name: entry.key))!;
      final page = _routePage(route, context) as AdminShell;
      expect(page.initialIndex, entry.value, reason: entry.key);
    }
    for (final entry in {
      AppRoutes.residentHome: 0,
      AppRoutes.alerts: 1,
      AppRoutes.alertHistory: 2,
      AppRoutes.reports: 3,
    }.entries) {
      final route = routes(RouteSettings(name: entry.key))!;
      final page = _routePage(route, context) as ResidentShell;
      expect(page.initialIndex, entry.value, reason: entry.key);
    }
    for (final name in [
      AppRoutes.login,
      AppRoutes.register,
      AppRoutes.phoneLogin,
      AppRoutes.verifyEmail,
      AppRoutes.pendingApproval,
      AppRoutes.linkPhone,
      AppRoutes.settings,
      AppRoutes.sensorConnections,
      AppRoutes.adminNodeManagement,
      AppRoutes.adminApprovals,
      AppRoutes.adminUserManagement,
    ]) {
      final route = routes(RouteSettings(name: name))!;
      expect(_routePage(route, context), isNot(isA<Scaffold>()), reason: name);
    }
    final detail = routes(
      RouteSettings(name: AppRoutes.alertDetail, arguments: _alert),
    )!;
    expect(
      (_routePage(detail, context) as AlertDetailScreen).alert,
      same(_alert),
    );
  });

  final screens = <String, Widget>{
    'splash': const SplashScreen(),
    'onboarding': const OnboardingScreen(),
    'login': const LoginScreen(),
    'register': const RegisterScreen(),
    'phone login': const PhoneLoginScreen(),
    'link phone': const LinkPhoneScreen(),
    'verify email': const VerifyEmailScreen(),
    'pending approval': const PendingApprovalScreen(),
    'resident settings': const SettingsScreen(),
    'admin settings': const AdminSettingsScreen(),
    'resident reports': const Scaffold(body: ReportsScreen()),
    'sensor connections': const SensorConnectionsScreen(),
    'admin nodes': const NodeManagementScreen(),
    'admin analysis': const Scaffold(body: AnalysisScreen()),
    'admin config': const Scaffold(body: SystemConfigScreen()),
    'alert detail': AlertDetailScreen(alert: _alert),
  };
  for (final dark in [false, true]) {
    for (final entry in screens.entries) {
      testWidgets(
        '${entry.key} fits 320px at 2x text (${dark ? 'dark' : 'light'})',
        (tester) async {
          await _mount(tester, entry.value, scale: 2, dark: dark);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets(
    'resident tabs change pages and header back returns to dashboard',
    (tester) async {
      await _mount(tester, const ResidentShell());
      final nav = find.byType(TuBeryaNavigationBar);
      for (final entry in {
        1: 'Active alerts',
        2: 'Alert history',
        3: 'Reports',
      }.entries) {
        final label = ['Dashboard', 'Alerts', 'History', 'Reports'][entry.key];
        await tester.tap(find.descendant(of: nav, matching: find.text(label)));
        await tester.pump();
        expect(
          tester.widget<IndexedStack>(find.byType(IndexedStack)).index,
          entry.key,
        );
        expect(find.text(entry.value), findsWidgets);
        await tester.tap(find.byType(AppHeaderBackButton));
        await tester.pump();
        expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
        expect(find.byType(HomeScreen), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final label in ['Sign up', 'Continue with phone']) {
    testWidgets('login $label opens its named route and returns', (
      tester,
    ) async {
      String? opened;
      await _mount(
        tester,
        const LoginScreen(),
        routes: (settings) {
          opened = settings.name;
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) =>
                Scaffold(appBar: AppBar(title: const Text('Destination'))),
          );
        },
      );
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(
        opened,
        label == 'Sign up' ? AppRoutes.register : AppRoutes.phoneLogin,
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  }

  for (final count in [4, 5]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$count navigation targets stay aligned at ${scale}x and activate correct indices',
        (tester) async {
          final labels = count == 4
              ? ['Dashboard', 'Alerts', 'History', 'Reports']
              : ['Dashboard', 'Analysis', 'Reports', 'Config', 'Settings'];
          var selected = 0;
          await _mount(
            tester,
            StatefulBuilder(
              builder: (context, setState) {
                return Scaffold(
                  bottomNavigationBar: TuBeryaNavigationBar(
                    currentIndex: selected,
                    onTap: (index) => setState(() => selected = index),
                    items: labels
                        .map(
                          (label) => BottomNavigationBarItem(
                            icon: const Icon(Icons.circle_outlined),
                            label: label,
                          ),
                        )
                        .toList(),
                  ),
                );
              },
            ),
            scale: scale,
          );
          final targets = find.descendant(
            of: find.byType(TuBeryaNavigationBar),
            matching: find.byType(InkWell),
          );
          final first = tester.getRect(targets.first);
          for (var index = 0; index < count; index++) {
            final rect = tester.getRect(targets.at(index));
            expect(rect.width, closeTo(320 / count, 0.1));
            expect(rect.height, greaterThanOrEqualTo(48));
            expect(rect.top, closeTo(first.top, 0.1));
            expect(rect.bottom, closeTo(first.bottom, 0.1));
            final icon = find.descendant(
              of: targets.at(index),
              matching: find.byType(Icon),
            );
            expect(tester.getCenter(icon).dx, closeTo(rect.center.dx, 0.1));
            await tester.tap(targets.at(index));
            await tester.pumpAndSettle();
            expect(selected, index);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'primary and outlined actions align and grow with long 2x labels',
    (tester) async {
      await _mount(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                CustomButton(
                  label: 'Save Configuration',
                  icon: Icons.save_outlined,
                  onPressed: () {},
                ),
                const SizedBox(height: 12),
                CustomButton(
                  label: 'Back to Dashboard',
                  icon: Icons.arrow_back,
                  isOutlined: true,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
        scale: 2,
      );
      final primary = tester.getRect(find.byType(ElevatedButton));
      final secondary = tester.getRect(find.byType(OutlinedButton));
      expect(primary.left, secondary.left);
      expect(primary.right, secondary.right);
      expect(primary.height, greaterThanOrEqualTo(48));
      expect(secondary.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );
}
