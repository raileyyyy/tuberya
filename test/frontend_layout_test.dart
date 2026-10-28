import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/features/auth/screens/login_screen.dart';
import 'package:tuberya/features/auth/screens/register_screen.dart';
import 'package:tuberya/models/leak_alert.dart';
import 'package:tuberya/models/pipe_segment.dart';
import 'package:tuberya/models/sensor_node.dart';
import 'package:tuberya/shared/widgets/app_header_banner.dart';
import 'package:tuberya/shared/widgets/app_content_card.dart';
import 'package:tuberya/shared/widgets/app_section_header.dart';
import 'package:tuberya/shared/widgets/alert_preview_card.dart';
import 'package:tuberya/shared/widgets/live_sensor_cards.dart';
import 'package:tuberya/shared/widgets/segment_status_row.dart';

final _captureKey = GlobalKey();

Future<void> _mount(
  WidgetTester tester,
  Widget screen, {
  bool dark = true,
  double scale = 1,
  Size size = const Size(390, 844),
  double keyboard = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          padding: const EdgeInsets.only(top: 24),
          viewInsets: EdgeInsets.only(bottom: keyboard),
        ),
        child: RepaintBoundary(key: _captureKey, child: child!),
      ),
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/branding/tuberya-mark.png'),
      tester.element(find.byType(MaterialApp)),
    );
  });
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('UI_PREVIEWS')) return;
  await tester.runAsync(() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory('../ui-previews')..createSync(recursive: true);
    File(
      '${folder.path}/$name.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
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
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([inter.load(), poppins.load(), icons.load()]);
  });
  for (final dark in [true, false]) {
    final theme = dark ? 'dark' : 'light';
    testWidgets('login renders in $theme with bundled design fonts', (
      tester,
    ) async {
      await _mount(tester, const LoginScreen(), dark: dark);
      expect(find.text('Welcome Back'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'login-$theme');
    });
    testWidgets('dashboard components render in $theme', (tester) async {
      await _mount(tester, const _DashboardPreview(), dark: dark);
      expect(find.text('Live Sensor Data'), findsOneWidget);
      expect(find.text('13.3'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(tester, 'dashboard-$theme');
    });
    testWidgets('uncapped 2x login fits a 320px phone in $theme', (
      tester,
    ) async {
      await _mount(
        tester,
        const LoginScreen(),
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
    });
    testWidgets('2x registration fits keyboard viewport in $theme', (
      tester,
    ) async {
      await _mount(
        tester,
        const RegisterScreen(),
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
        keyboard: 260,
      );
      expect(tester.takeException(), isNull);
    });
    testWidgets(
      'sensor cards stack at 2x and display offline honestly in $theme',
      (tester) async {
        await _mount(
          tester,
          const _DashboardPreview(offline: true),
          dark: dark,
          scale: 2,
          size: const Size(320, 640),
        );
        expect(find.text('—'), findsNWidgets(3));
        expect(find.text('Unavailable'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('long header grows at full 2x scaling in $theme', (
      tester,
    ) async {
      await _mount(
        tester,
        Scaffold(
          body: AppPageLayout(
            header: AppHeaderBanner(
              leading: AppHeaderBackButton(onPressed: () {}),
              title: 'Parameter Configuration',
              subtitle: 'Customize system settings',
            ),
            child: const AppContentCard(child: Text('Configuration contents')),
          ),
        ),
        dark: dark,
        scale: 2,
        size: const Size(320, 480),
      );
      final text = tester.widget<Text>(find.text('Parameter Configuration'));
      final context = tester.element(find.text('Parameter Configuration'));
      expect(MediaQuery.textScalerOf(context).scale(text.style!.fontSize!), 48);
      expect(tester.takeException(), isNull);
    });
  }
}

/// Synthetic readings are isolated to this test fixture. Production still
/// consumes its original services, models, and stream builders.
class _DashboardPreview extends StatelessWidget {
  const _DashboardPreview({this.offline = false});
  final bool offline;
  @override
  Widget build(BuildContext context) {
    final now = DateTime(2026, 10, 20, 10, 24);
    final sensors = [
      SensorNode(
        id: 'f',
        householdId: 'preview',
        type: SensorNode.typeFlow,
        label: 'Flow Rate',
        lastValue: 13.3,
        unit: 'L/min',
        lastUpdated: now,
        isOnline: !offline,
      ),
      SensorNode(
        id: 'p',
        householdId: 'preview',
        type: SensorNode.typePressure,
        label: 'Pressure',
        lastValue: 45,
        unit: 'PSI',
        lastUpdated: now,
        isSimulated: true,
      ),
      SensorNode(
        id: 'a',
        householdId: 'preview',
        type: SensorNode.typeVibration,
        position: 'a',
        label: 'Vibration A',
        lastValue: 0.32,
        unit: 'm/s²',
        lastUpdated: now,
        isOnline: !offline,
      ),
      SensorNode(
        id: 'b',
        householdId: 'preview',
        type: SensorNode.typeVibration,
        position: 'b',
        label: 'Vibration B',
        lastValue: 0.28,
        unit: 'm/s²',
        lastUpdated: now,
        isOnline: !offline,
      ),
    ];
    final alert = LeakAlert(
      id: 'preview',
      pipeSegmentId: 'preview',
      segmentLabel: 'Between Sensor A and Sensor B',
      severity: 'suspect',
      triggeredAt: now,
      status: LeakAlert.statusActive,
      explanation: 'Check the pipe joint near the kitchen.',
      suggestedAction: 'Inspect the monitored segment.',
    );
    final segment = PipeSegment(
      id: 'preview',
      householdId: 'preview',
      inletFlowSensorId: 'f',
      outletFlowSensorId: 'f-out',
      pressureSensorId: 'p',
      vibrationSensorAId: 'a',
      vibrationSensorBId: 'b',
      updatedAt: now,
    );
    return Scaffold(
      body: AppPageLayout(
        header: AppHeaderBanner(
          title: 'TuBerya',
          subtitle: 'Real-time monitoring',
          actions: [
            AppHeaderIconButton(
              icon: Icons.dark_mode_outlined,
              tooltip: 'Theme',
              onPressed: () {},
            ),
            AppHeaderIconButton(
              icon: Icons.settings_outlined,
              tooltip: 'Settings',
              onPressed: () {},
            ),
          ],
        ),
        child: AppContentCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppSectionHeader(title: 'System Status'),
              const SizedBox(height: 12),
              SegmentStatusRow(segment: offline ? null : segment),
              const SizedBox(height: 26),
              AppSectionHeader(
                title: 'Live Sensor Data',
                trailing: TextButton(
                  onPressed: () {},
                  child: const Text('Manage'),
                ),
              ),
              const SizedBox(height: 12),
              LiveSensorCards(sensors: sensors),
              const SizedBox(height: 26),
              AppSectionHeader(
                title: 'Recent Alerts',
                trailing: TextButton(
                  onPressed: () {},
                  child: const Text('View All'),
                ),
              ),
              const SizedBox(height: 12),
              AlertPreviewCard(alert: alert),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: 0,
        onTap: (_) {},
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.notifications_outlined),
            label: 'Alerts',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: 'History'),
          BottomNavigationBarItem(
            icon: Icon(Icons.description_outlined),
            label: 'Reports',
          ),
        ],
      ),
    );
  }
}
