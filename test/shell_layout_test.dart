import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/home/next_step_hero.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUpAll(() {
    // The tour is covered by tutorial_overlay_test.dart. Marking it complete
    // keeps its overlay off the shell under test.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton();
  });

  setUp(() {
    singleton.firstTime = false;
    singleton.name = 'Janet Rivera';
    singleton.page = 0;
  });

  Future<void> pumpShell(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
    ThemeMode mode = ThemeMode.light,
    bool highContrast = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: mode,
        routes: namedRoutes,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            highContrast: highContrast,
          ),
          child: child!,
        ),
        home: const Navbar(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
  }

  const tabs = <String>['Home', 'Health', 'Practice', 'Community', 'Profile'];

  Future<void> visitEveryTab(WidgetTester tester) async {
    for (final tab in tabs) {
      await tester.tap(find.bySemanticsLabel(tab).first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.takeException(),
        isNull,
        reason: 'The $tab tab must lay out without an error.',
      );
    }
  }

  for (final (name, size, scale) in <(String, Size, double)>[
    ('a current iPhone', const Size(402, 874), 1.0),
    ('a small phone', const Size(320, 568), 1.0),
    ('a small phone with large text', const Size(320, 640), 1.6),
    ('a current iPhone with the largest text', const Size(402, 874), 2.0),
    ('an iPad', const Size(1032, 1376), 1.0),
  ]) {
    testWidgets('every tab lays out on $name', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpShell(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      await visitEveryTab(tester);
      handle.dispose();
    });
  }

  testWidgets('on an iPad the title and content share one centred column', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(1032, 1376));

    final hero = tester.getRect(find.byType(NextStepHero));
    final settings = tester.getRect(find.byTooltip('Settings'));
    // The content column is 720 wide and centred, so it spans 156 to 876.
    expect(hero.center.dx, closeTo(516, 1));
    expect(settings.right, lessThanOrEqualTo(876));
    // The title bar keeps its own height and does not push the body down.
    expect(hero.top, lessThan(900));
    expect(find.text('Log a symptom').hitTestable(), findsOneWidget);
  });

  testWidgets('the dock spans the content column on a phone and an iPad', (
    tester,
  ) async {
    for (final (size, expected) in <(Size, double)>[
      (const Size(402, 874), 402 - 40),
      (const Size(1032, 1376), 720 - 40),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: AppPage(
            title: 'Dock',
            dock: ModernButton(text: 'Save', onPressed: () {}),
            body: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pump();
      final button = tester.getRect(find.byType(ModernButton));
      // The button keeps the page gutter on each side.
      expect(button.width, closeTo(expected, 1), reason: '$size');
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('every tab lays out in dark mode', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpShell(tester, size: const Size(402, 874), mode: ThemeMode.dark);
    await visitEveryTab(tester);
    handle.dispose();
  });

  testWidgets('tab labels stay whole on a narrow phone', (tester) async {
    await pumpShell(tester, size: const Size(320, 568));

    for (final tab in tabs) {
      final label = tester.widget<Text>(find.text(tab).last);
      expect(label.overflow, isNot(TextOverflow.ellipsis));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Increase Contrast replaces glass with solid surfaces', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(402, 874), highContrast: true);

    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom buttons expose a tap action to assistive technology', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpShell(tester, size: const Size(402, 874));

    for (final label in [...tabs, 'Settings']) {
      final node = tester.getSemantics(find.bySemanticsLabel(label).first);
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: '"$label" must be activatable by a screen reader.',
      );
    }
    handle.dispose();
  });

  testWidgets('glass is present at the default contrast setting', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(402, 874));

    expect(find.byType(BackdropFilter), findsWidgets);
  });
}
