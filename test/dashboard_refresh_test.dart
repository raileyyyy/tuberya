import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tuberya/core/theme/app_theme.dart';
import 'package:tuberya/shared/widgets/dashboard_surface.dart';
import 'support/dashboard_preview.dart';

final _captureKey = GlobalKey();

Future<void> _mount(
  WidgetTester tester,
  Widget screen, {
  bool dark = true,
  double scale = 1,
  Size size = const Size(390, 1040),
  bool reduceMotion = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduceMotion,
          padding: const EdgeInsets.only(top: 24),
        ),
        child: RepaintBoundary(key: _captureKey, child: child!),
      ),
      home: screen,
    ),
  );
  await tester.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/branding/tuberya-mark.png'),
      tester.element(find.byType(MaterialApp).first),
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
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final output = Directory('../design-previews')..createSync(recursive: true);
    File(
      '${output.path}/$name.png',
    ).writeAsBytesSync(data!.buffer.asUint8List());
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
    testWidgets(
      'resident dashboard renders grouped sensor readings in $theme',
      (tester) async {
        await _mount(tester, const DashboardPreview(), dark: dark);
        expect(find.text('Sensor readings'), findsOneWidget);
        expect(find.text('PIPELINE CONDITION'), findsNothing);
        expect(find.text('13.30'), findsOneWidget);
        expect(find.text('13.10'), findsOneWidget);
        expect(find.text('+0.20'), findsOneWidget);
        expect(find.text('0.32'), findsOneWidget);
        expect(find.text('0.28'), findsOneWidget);
        expect(find.text('45.0'), findsOneWidget);
        expect(find.text('Simulated'), findsNothing);
        expect(tester.takeException(), isNull);
        await _capture(tester, 'resident-$theme');
      },
    );
    testWidgets(
      'admin incident view includes actionable reports queue in $theme',
      (tester) async {
        await _mount(
          tester,
          const DashboardPreview(admin: true, alerts: true),
          dark: dark,
        );
        expect(find.text('3 pending · 2 in progress'), findsOneWidget);
        expect(find.text('View details →'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _capture(tester, 'admin-$theme');
      },
    );
    testWidgets(
      'offline readings stay unavailable at full 2x text on a narrow $theme phone',
      (tester) async {
        await _mount(
          tester,
          const DashboardPreview(offline: true),
          dark: dark,
          scale: 2,
          size: const Size(320, 640),
        );
        // Inlet, outlet, Sensor A and Sensor B are offline; the flow
        // difference is unavailable too. Pressure is still online.
        expect(find.text('Offline'), findsNWidgets(4));
        expect(find.text('—'), findsNWidgets(5));
        expect(find.text('13.30'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('service errors hide cached readings in $theme', (
      tester,
    ) async {
      await _mount(
        tester,
        const DashboardPreview(error: true, admin: true),
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
      );
      expect(find.text('Readings unavailable'), findsOneWidget);
      expect(find.text('Reports unavailable'), findsOneWidget);
      expect(find.text('13.30'), findsNothing);
      expect(find.text('3 pending · 2 in progress'), findsNothing);
      expect(tester.takeException(), isNull);
    });
    testWidgets('five admin destinations fit at full 2x text in $theme', (
      tester,
    ) async {
      await _mount(
        tester,
        const DashboardPreview(admin: true, alerts: true),
        dark: dark,
        scale: 2,
        size: const Size(320, 640),
      );
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'reduced motion disables custom reading and navigation transitions',
    (tester) async {
      await _mount(tester, const DashboardPreview(), reduceMotion: true);
      final switchers = tester.widgetList<AnimatedSwitcher>(
        find.descendant(
          of: find.byType(ReadingValue),
          matching: find.byType(AnimatedSwitcher),
        ),
      );
      expect(switchers, isNotEmpty);
      expect(
        switchers.every((widget) => widget.duration == Duration.zero),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('navigation exposes accessible activation and selection', (
    tester,
  ) async {
    await _mount(tester, const DashboardPreview());
    final destinations = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((widget) => widget.properties.label == 'Dashboard')
        .toList();
    expect(destinations, hasLength(1));
    expect(destinations.single.properties.selected, isTrue);
    expect(destinations.single.properties.onTap, isNotNull);
  });
  if (const bool.fromEnvironment('UI_PREVIEWS')) {
    testWidgets('render the three-screen visual comparison', (tester) async {
      await _mount(
        tester,
        const DashboardDesignGallery(),
        size: const Size(1270, 1210),
      );
      expect(tester.takeException(), isNull);
      await _capture(tester, 'dashboard-comparison');
    });
  }
}
