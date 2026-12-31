import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/floating_tabs_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

/// The titles of the tabs, the section tabs below them, and the bar of a pushed
/// page. [pumpOnPhone] has a status bar of 20 pixels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  const labels = ['Medications', 'Symptoms'];

  Rect tabs(WidgetTester tester) =>
      tester.getRect(find.byType(SegmentedTabs).first);
  ScrollPosition position(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).last).position;

  /// Two views of [rows] rows each, with buttons that report a tap.
  Widget twoViews({
    List<int> rows = const [40, 40],
    void Function(String row)? onTap,
    VoidCallback? onBuild,
  }) {
    var index = 0;
    return StatefulBuilder(
      builder: (context, setState) {
        onBuild?.call();
        return Scaffold(
          body: TabFrame(
            child: FloatingTabsView(
              title: 'Health',
              labels: labels,
              index: index,
              semanticLabel: 'Health view',
              onChanged: (next) => setState(() => index = next),
              child: PageScroll.slivers(
                key: PageStorageKey(index),
                slivers: [
                  const FloatingTabsInset(),
                  SliverToBoxAdapter(
                    child: Column(
                      children: [
                        for (var i = 0; i < rows[index]; i++)
                          SizedBox(
                            height: 60,
                            width: double.infinity,
                            child: TextButton(
                              onPressed: () => onTap?.call('$index-$i'),
                              child: Text('Row $index-$i'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  testWidgets('the title scrolls away with the page and the tabs stay', (
    tester,
  ) async {
    await pumpOnPhone(tester, twoViews());
    final title = find.text('Health');
    final row = find.text('Row 0-3');
    final start = (tester.getRect(title).top, tester.getRect(row).top);
    final rest = tabs(tester).top;
    expect(rest, 20 + TabTitle.heightOf(tester.element(title)));

    for (final pixels in [7.0, 20.0, 41.0]) {
      position(tester).jumpTo(pixels);
      await tester.pump();
      // The same frame moves the page, the title, and the tabs.
      expect(tester.getRect(row).top, start.$2 - pixels);
      expect(tester.getRect(title).top, start.$1 - pixels);
      expect(tabs(tester).top, rest - pixels);
    }
    for (final pixels in [48.0, 300.0]) {
      position(tester).jumpTo(pixels);
      await tester.pump();
      expect(tabs(tester).top, 20);
    }
    position(tester).jumpTo(0);
    await tester.pump();
    expect(tabs(tester).top, rest);
  });

  for (final rows in [
    [40, 40],
    [40, 1],
  ]) {
    for (final pixels in [0.0, 30.0, 200.0]) {
      testWidgets('the tabs stay under the finger that changes the view, '
          'scrolled by $pixels, with $rows rows', (tester) async {
        await pumpOnPhone(tester, twoViews(rows: rows));
        await tester.pump(const Duration(seconds: 1));
        position(tester).jumpTo(pixels);
        await tester.pump();
        final before = tabs(tester).top;
        for (final label in [labels[1], labels[0]]) {
          await tester.tap(find.text(label));
          for (var i = 0; i < 50; i++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(tabs(tester).top, before, reason: '$label, frame $i');
          }
        }
        // A view that was scrolled keeps its place.
        if (pixels > 48) expect(position(tester).pixels, pixels);
      });
    }
  }

  testWidgets('nothing builds again while the page scrolls', (tester) async {
    await pumpOnPhone(tester, twoViews());
    await tester.pump(const Duration(seconds: 1));
    final rebuilt = <Type>{};
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    position(tester).jumpTo(100);
    await tester.pump();
    rebuilt.clear();
    for (final pixels in [140.0, 180.0, 260.0]) {
      position(tester).jumpTo(pixels);
      await tester.pump();
    }
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt, isEmpty);
  });

  testWidgets('a row that is hidden under the header takes no tap', (
    tester,
  ) async {
    final tapped = <String>[];
    await pumpOnPhone(tester, twoViews(onTap: tapped.add));
    await tester.pump(const Duration(seconds: 1));
    position(tester).jumpTo(400);
    await tester.pump();
    final bottom = tabs(tester).bottom;
    // The status bar, and the line of the tabs, which is not part of a label.
    await tester.tapAt(const Offset(200, 10));
    await tester.tapAt(Offset(8, bottom - 4));
    await tester.pump();
    expect(tapped, isEmpty);
    await tester.tapAt(Offset(200, bottom + 12));
    expect(tapped, hasLength(1));
  });

  testWidgets('a drag that starts on the title scrolls the page', (
    tester,
  ) async {
    await pumpOnPhone(tester, twoViews());
    await tester.pump(const Duration(seconds: 1));
    await tester.drag(
      find.text('Health'),
      const Offset(0, -200),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(position(tester).pixels, greaterThan(100));
  });

  testWidgets('titles and tabs keep their limits at every text size', (
    tester,
  ) async {
    for (final size in [smallPhone, usualPhone]) {
      for (final scale in [1.0, 1.6, 2.3, largestText]) {
        for (final bold in [false, true]) {
          await pumpOnPhone(
            tester,
            Scaffold(
              body: Column(
                children: [
                  for (final title in [
                    'Today',
                    'Health',
                    'Practice',
                    'Community',
                    'Profile',
                  ])
                    TabTitle(title),
                  for (final names in [
                    labels,
                    const ['Plan', 'History'],
                    const ['Posts', 'Resources'],
                  ])
                    SegmentedTabs(
                      labels: names,
                      index: 0,
                      isPinned: true,
                      onChanged: (_) {},
                    ),
                ],
              ),
            ),
            size: size,
            textScale: scale,
            boldText: bold,
          );
          final reason = '$size at $scale, bold $bold';
          expect(tester.takeException(), isNull, reason: reason);
          for (final element in find.byType(TabTitle).evaluate()) {
            final words = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byWidget(element.widget),
                matching: find.byType(RichText),
              ),
            );
            expect(
              words.textScaler.scale(27),
              inInclusiveRange(27, 40.5),
              reason: reason,
            );
            expect(
              words.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(words.size.width + 0.5),
              reason: '${words.text.toPlainText()}, $reason',
            );
          }
          for (final tab
              in find
                  .descendant(
                    of: find.byType(SegmentedTabs),
                    matching: find.byType(InkWell),
                  )
                  .evaluate()) {
            expect(tab.size!.height, greaterThanOrEqualTo(48), reason: reason);
          }
        }
      }
    }
  });

  testWidgets('the shown view is marked by weight, color, and a bar', (
    tester,
  ) async {
    for (final (dark, contrast, colors) in [
      (false, false, AppTheme.lightColors),
      (true, false, AppTheme.darkColors),
      (false, true, AppTheme.highContrastLightColors),
      (true, true, AppTheme.highContrastDarkColors),
    ]) {
      await pumpOnPhone(
        tester,
        Scaffold(
          body: SegmentedTabs(labels: labels, index: 1, onChanged: (_) {}),
        ),
        dark: dark,
        highContrast: contrast,
      );
      await tester.pumpAndSettle();
      TextStyle? style(String label) =>
          tester.widget<Text>(find.text(label)).style;
      expect(style('Symptoms')?.fontWeight, FontWeight.w700);
      expect(style('Symptoms')?.color, colors.textPrimary);
      expect(style('Medications')?.fontWeight, FontWeight.w500);
      final bar = find.descendant(
        of: find.byType(AnimatedPositioned),
        matching: find.byType(DecoratedBox),
      );
      final look = tester.widget<DecoratedBox>(bar).decoration as BoxDecoration;
      expect(look.color, colors.primary);
      expect(tester.getSize(bar), const Size(201, 4));
      expect(
        tester.getCenter(bar).dx,
        closeTo(tester.getCenter(find.text('Symptoms')).dx, 1),
      );
      expect(
        tester.widget<Divider>(find.byType(Divider)).color,
        colors.divider,
      );
    }
  });

  testWidgets('a line marks where a pushed page goes under its bar', (
    tester,
  ) async {
    await pumpOnPhone(
      tester,
      AppPage(
        title: 'Dose history',
        body: PageScroll.builder(
          itemCount: 40,
          itemBuilder: (_, i) => SizedBox(height: 60, child: Text('Row $i')),
        ),
      ),
    );
    double line() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byType(Divider),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(line(), 0);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(200);
    await tester.pumpAndSettle();
    expect(line(), 1);
    expect(tester.getRect(find.byType(Divider)).top, 20 + kAppTopBarHeight);
    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(line(), 0);
  });

  group('in the app', () {
    late Singleton singleton;
    setUp(() {
      SharedPreferences.setMockInitialValues({
        'parkiwell_main_tutorial_completed_v1': true,
      });
      singleton = Singleton()
        ..firstTime = false
        ..page = AppTab.home;
    });

    Finder shown(Finder finder) => find.descendant(
      of: find
          .byWidgetPredicate((widget) => widget is TickerMode && widget.enabled)
          .last,
      matching: finder,
    );
    Finder button(String tab) => find.bySemanticsLabel(tab).last;

    testWidgets('each tab starts with its title at the same place', (
      tester,
    ) async {
      await pumpOnPhone(tester, const Navbar());
      for (final (tab, title) in [
        (AppTab.home, 'Today'),
        (AppTab.health, 'Health'),
        (AppTab.practice, 'Practice'),
        (AppTab.community, 'Community'),
        (AppTab.profile, 'Profile'),
      ]) {
        singleton.setPage(tab);
        await tester.pumpAndSettle();
        final text = shown(
          find.descendant(
            of: find.byType(TabTitle),
            matching: find.text(title),
          ),
        );
        expect(tester.getTopLeft(text).dx, 20, reason: title);
        expect(tester.getCenter(text).dy, 44, reason: title);
      }
      expect(find.textContaining('Good '), findsNothing);
    });

    testWidgets('a second tap on the current tab returns to its title', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpOnPhone(tester, const Navbar());
      await tester.pump(const Duration(seconds: 1));
      for (final tab in ['Home', 'Health']) {
        await tester.tap(button(tab));
        await tester.pump(const Duration(seconds: 1));
        final scroll = tester
            .state<ScrollableState>(shown(find.byType(Scrollable)).first)
            .position;
        scroll.jumpTo(200);
        await tester.pump();
        await tester.tap(button(tab));
        await tester.pumpAndSettle();
        expect(scroll.pixels, 0, reason: tab);
      }
      handle.dispose();
    });

    testWidgets('the second tap of a tremor keeps the place in a tab', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      // The usual Home is longer than the screen.
      singleton.log.add(['08:10, 23 December 2026', 'Tremor', 'Mild']);
      singleton.logIDs.add('l1');
      addTearDown(singleton.log.clear);
      addTearDown(singleton.logIDs.clear);
      await pumpOnPhone(tester, const Navbar());
      await tester.pump(const Duration(seconds: 1));
      final home = tester
          .state<ScrollableState>(shown(find.byType(Scrollable)).first)
          .position;
      final place = home.maxScrollExtent;
      expect(place, greaterThan(20));
      home.jumpTo(place);
      await tester.tap(button('Profile'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(button('Home'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(button('Home'));
      await tester.pump(const Duration(seconds: 1));
      expect(home.pixels, place);
      handle.dispose();
    });
  });
}
