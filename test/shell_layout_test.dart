import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/home/first_steps.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';
import 'semantics_roles.dart';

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
    singleton.page = AppTab.home;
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

    final hero = tester.getRect(find.byType(FirstSteps));
    final title = tester.getRect(
      find.descendant(of: find.byType(TabTitle), matching: find.byType(Text)),
    );
    // The content column is 720 wide and centred, so it spans 156 to 876.
    expect(hero.center.dx, closeTo(516, 1));
    expect(title.left, closeTo(156 + 20, 1));
    expect(hero.top, lessThan(900));
    expect(find.text('Log a symptom').hitTestable(), findsOneWidget);
  });

  for (final (size, top, bottom) in const [
    (Size(402, 874), 62.0, 34.0),
    (Size(375, 667), 20.0, 0.0),
  ]) {
    testWidgets('a guest sees both numbers to call at once, '
        '${size.width.round()} points wide', (tester) async {
      await loadAppFont();
      singleton.page = AppTab.community;
      await pumpOnPhone(tester, const Navbar(), size: size);
      tester.view
        ..padding = FakeViewPadding(top: top, bottom: bottom)
        ..viewPadding = FakeViewPadding(top: top, bottom: bottom);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final bar = tester.getRect(find.byType(LiquidTabBar));
      final call = tester.getRect(find.text('Call the 988 crisis line'));
      final helpline = find.textContaining('1-800-473-4636');
      expect(call.bottom, lessThan(bar.top));
      // The number is the first line under the name of the helpline.
      final line = tester.renderObject<RenderBox>(helpline).size.height / 4;
      expect(tester.getTopLeft(helpline).dy + line, lessThan(bar.top));
    });
  }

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

    for (final label in tabs) {
      final node = tester.getSemantics(find.bySemanticsLabel(label).first);
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: '"$label" must be activatable by a screen reader.',
      );
    }
    handle.dispose();
  });

  testWidgets(
    'a screen reader meets the title, then the views, then the page',
    (tester) async {
      final handle = tester.ensureSemantics();
      // A view that has just appeared ignores touches for a moment.
      Future<void> settle() async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 400));
        }
      }

      for (final size in [const Size(320, 568), const Size(834, 1194)]) {
        await pumpShell(tester, size: size);
        for (final (tab, views, inPage) in [
          (
            'Health',
            ['Medications', 'Symptoms'],
            ['Add a medication', 'Log Tremor'],
          ),
          (
            'Practice',
            ['Plan', 'History'],
            ['This week', 'No completed sessions yet'],
          ),
        ]) {
          singleton.setPage(tab == 'Health' ? AppTab.health : AppTab.practice);
          await settle();
          for (final (index, view) in views.indexed) {
            await tester.tap(find.text(view).first);
            await settle();
            final order = readingOrder(tester);
            final places = [
              for (final label in [tab, ...views, inPage[index]])
                order.indexOf(label),
            ];
            expect(places, isNot(contains(-1)), reason: '$view in $order');
            expect(places, [...places]..sort(), reason: '$view at $size');
          }
        }
      }
      handle.dispose();
    },
  );

  testWidgets('glass is present at the default contrast setting', (
    tester,
  ) async {
    await pumpShell(tester, size: const Size(402, 874));

    expect(find.byType(BackdropFilter), findsWidgets);
  });

  for (final (name, size, scale) in <(String, Size, double)>[
    ('a current iPhone', const Size(402, 874), 1.0),
    ('a small phone with the largest text', const Size(375, 667), 3.1),
  ]) {
    testWidgets('the end of every tab scrolls clear of the bar on $name', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpShell(tester, size: size, textScale: scale);
      for (final (index, tab) in tabs.indexed) {
        singleton.setPage(AppTab.values[index]);
        // A view that has just appeared ignores touches for a moment.
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 400));
        }
        final layer = find.byWidgetPredicate(
          (widget) => widget is TickerMode && widget.enabled,
        );
        final scrollable = find
            .descendant(of: layer.last, matching: find.byType(Scrollable))
            .first;
        final position = tester.state<ScrollableState>(scrollable).position;
        // A lazy list learns its full length as it scrolls.
        for (var i = 0; i < 40 && position.extentAfter > 0; i++) {
          position.jumpTo(position.maxScrollExtent);
          await tester.pump(const Duration(milliseconds: 50));
        }
        final bar = tester.getRect(find.byType(LiquidTabBar));
        var lowest = 0.0;
        for (final text
            in find
                .descendant(of: scrollable, matching: find.byType(RichText))
                .evaluate()) {
          final box = text.renderObject! as RenderBox;
          lowest = math.max(
            lowest,
            box.localToGlobal(Offset(0, box.size.height)).dy,
          );
        }
        expect(lowest, greaterThan(0), reason: '$tab shows text');
        expect(lowest, lessThanOrEqualTo(bar.top), reason: tab);
      }
      handle.dispose();
    });
  }

  testWidgets('a link opens a tab with the view that it names', (tester) async {
    await pumpShell(tester, size: const Size(402, 874));
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    // The tab is built by the link.
    singleton.openView(TabView.practiceHistory);
    await settle();
    expect(find.text('No completed sessions yet'), findsOneWidget);

    // The tab is hidden and shows its other view.
    singleton.openView(TabView.practicePlan);
    await settle();
    expect(find.text('No completed sessions yet'), findsNothing);
    singleton.setPage(AppTab.home);
    await settle();
    singleton.openView(TabView.practiceHistory);
    await settle();
    expect(
      find.text('No completed sessions yet').hitTestable(),
      findsOneWidget,
    );

    // Without a view, the tab keeps what it showed.
    singleton.setPage(AppTab.home);
    await settle();
    singleton.setPage(AppTab.practice);
    await settle();
    expect(
      find.text('No completed sessions yet').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('a focused field rests above the keyboard and the dock', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(375, 667)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: AppPage(
          title: 'Add a medication',
          dock: ModernButton(text: 'Save', onPressed: () {}),
          body: PageScroll(
            child: Column(
              children: [
                for (var i = 0; i < 8; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: TextField(key: ValueKey(i)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    const last = ValueKey(7);
    await tester.ensureVisible(find.byKey(last));
    await tester.showKeyboard(find.byKey(last));
    tester.view.viewInsets = const FakeViewPadding(bottom: 291);
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byKey(last));
    final button = tester.getRect(find.byType(ModernButton));
    expect(button.bottom, lessThanOrEqualTo(667 - 291));
    expect(field.bottom, lessThanOrEqualTo(button.top));
    expect(field.top, greaterThanOrEqualTo(kAppTopBarHeight + kTopBarGap));
  });

  testWidgets('the storage warning leaves room for the page', (tester) async {
    singleton.localPersistenceFailed = true;
    addTearDown(() => singleton.localPersistenceFailed = false);
    await pumpShell(tester, size: const Size(375, 667), textScale: 3.1);
    expect(tester.takeException(), isNull);
    final warning = tester.getRect(
      find
          .ancestor(
            of: find.textContaining("can't save anything"),
            matching: find.byType(SingleChildScrollView),
          )
          .first,
    );
    expect(warning.height, lessThan(667 * 0.35));
  });
}
