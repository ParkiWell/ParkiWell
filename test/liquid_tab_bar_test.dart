import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';

import 'real_font.dart';

void main() {
  setUpAll(loadAppFont);

  const tabs = [
    LiquidTab(
      icon: AppIcons.home,
      activeIcon: AppIcons.homeFill,
      label: 'Home',
    ),
    LiquidTab(
      icon: AppIcons.health,
      activeIcon: AppIcons.healthFill,
      label: 'Health',
    ),
    LiquidTab(
      icon: AppIcons.profile,
      activeIcon: AppIcons.profileFill,
      label: 'Profile',
    ),
  ];

  late List<int> selected;

  const five = [
    ...tabs,
    LiquidTab(
      icon: AppIcons.practice,
      activeIcon: AppIcons.practiceFill,
      label: 'Practice',
    ),
    LiquidTab(
      icon: AppIcons.community,
      activeIcon: AppIcons.communityFill,
      label: 'Community',
    ),
  ];

  Future<void> pumpBar(
    WidgetTester tester, {
    bool reduceMotion = false,
    List<LiquidTab> tabs = tabs,
    double textScale = 1,
    double width = 800,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    selected = [];
    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 700),
            disableAnimations: reduceMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Material(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: StatefulBuilder(
                builder: (context, setState) => LiquidTabBar(
                  tabs: tabs,
                  currentIndex: index,
                  onSelected: (value) => setState(() {
                    selected.add(value);
                    index = value;
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a tap reports its tab, also when that tab is open', (
    tester,
  ) async {
    await pumpBar(tester);
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    expect(selected, [1]);

    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    expect(selected, [1, 1], reason: 'the page returns to its top');
  });

  testWidgets('a finger that slides opens the tab where it lifts', (
    tester,
  ) async {
    await pumpBar(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Health')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await finger.moveTo(tester.getCenter(find.text('Profile')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(selected, isEmpty, reason: 'nothing opens before release');
    await finger.up();
    await tester.pumpAndSettle();
    expect(selected, [2]);
  });

  testWidgets('a tremor during a tap keeps the tab that was touched', (
    tester,
  ) async {
    await pumpBar(tester, tabs: five, width: 378);
    final health = tester.getRect(find.bySemanticsLabel('Health'));
    // The finger lands near the edge and rolls over it before it lifts.
    final start = Offset(health.right - 4, health.center.dy);
    final finger = await tester.startGesture(start);
    for (final dx in [9.0, -14.0, 22.0, 30.0]) {
      await finger.moveTo(start + Offset(dx, dx / 2));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(selected, [1]);
  });

  testWidgets('a slide does not flicker at the edge between two tabs', (
    tester,
  ) async {
    await pumpBar(tester, tabs: five, width: 378);
    final health = tester.getRect(find.bySemanticsLabel('Health'));
    final profile = tester.getRect(find.bySemanticsLabel('Profile'));
    final finger = await tester.startGesture(health.centerLeft);
    await finger.moveTo(profile.center);
    // Drifts back over the edge by a few pixels while it lifts.
    await finger.moveTo(profile.centerLeft - const Offset(6, 0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(selected, [2]);
  });

  testWidgets('every tab is a full target on a small phone', (tester) async {
    for (final scale in [1.0, 3.1]) {
      await pumpBar(tester, tabs: five, width: 296, textScale: scale);
      expect(tester.takeException(), isNull);
      for (final tab in five) {
        final target = tester.getSize(find.bySemanticsLabel(tab.label));
        expect(target.width, greaterThanOrEqualTo(48), reason: tab.label);
        expect(target.height, greaterThanOrEqualTo(48), reason: tab.label);
      }
    }
  });

  testWidgets('labels grow past the size that equal tabs would allow', (
    tester,
  ) async {
    double sizeOf(String label) =>
        tester.widget<Text>(find.text(label)).textScaler!.scale(13);
    await pumpBar(tester, tabs: five, width: 560);
    expect(sizeOf('Community'), 13);
    final equal = tester.getSize(find.bySemanticsLabel('Home')).width;
    expect(tester.getSize(find.bySemanticsLabel('Community')).width, equal);

    await pumpBar(tester, tabs: five, width: 378, textScale: 3.1);
    final longest = tester.getRect(find.bySemanticsLabel('Community'));
    expect(longest.width, greaterThan((378 - 10) / 5));
    // Equal tabs would hold every label below 13 pixels here.
    expect(sizeOf('Home'), greaterThan(15));
    // Each label stays inside its own tab.
    for (final tab in five) {
      final cell = tester.getRect(find.bySemanticsLabel(tab.label));
      final label = tester.getRect(find.text(tab.label));
      expect(label.left, greaterThanOrEqualTo(cell.left), reason: tab.label);
      expect(label.right, lessThanOrEqualTo(cell.right), reason: tab.label);
    }
  });

  testWidgets('an ordinary iPhone keeps five equal tabs', (tester) async {
    await pumpBar(tester, tabs: five, width: 402 - 24);
    final widths = {
      for (final tab in five)
        tester.getSize(find.bySemanticsLabel(tab.label)).width,
    };
    expect(widths, hasLength(1));
    expect(
      tester.widget<Text>(find.text('Community')).textScaler!.scale(13),
      greaterThanOrEqualTo(12),
    );
  });

  testWidgets('a held tab shows its name at the full text size', (
    tester,
  ) async {
    await pumpBar(tester, tabs: five, width: 378);
    var finger = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('Profile')),
    );
    await tester.pump();
    expect(
      find.text('Profile'),
      findsOneWidget,
      reason: 'normal text needs none',
    );
    await finger.up();
    await tester.pumpAndSettle();

    await pumpBar(tester, tabs: five, width: 378, textScale: 2);
    expect(find.text('Health'), findsOneWidget);
    finger = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('Health')),
    );
    await tester.pump();
    final name = find.text('Health').last;
    expect(find.text('Health'), findsNWidgets(2));
    expect(tester.widget<Text>(name).textScaler!.scale(20), closeTo(40, 0.1));
    expect(
      tester.getBottomLeft(name).dy,
      lessThan(tester.getTopLeft(find.byType(LiquidTabBar)).dy),
      reason: 'the name is above the bar, clear of the finger',
    );
    await finger.up();
    await tester.pumpAndSettle();
    expect(find.text('Health'), findsOneWidget);
  });

  testWidgets('dragging away from the bar cancels', (tester) async {
    await pumpBar(tester);
    final start = tester.getCenter(find.text('Profile'));
    final finger = await tester.startGesture(start);
    await finger.moveTo(start - const Offset(0, 200));
    await finger.up();
    await tester.pumpAndSettle();
    expect(selected, isEmpty);
  });

  testWidgets('a second finger does not change the choice', (tester) async {
    await pumpBar(tester);
    final first = await tester.startGesture(
      tester.getCenter(find.text('Health')),
      pointer: 1,
    );
    final second = await tester.startGesture(
      tester.getCenter(find.text('Profile')),
      pointer: 2,
    );
    await second.up();
    await first.up();
    await tester.pumpAndSettle();
    expect(selected, [1]);
  });

  testWidgets('each tab crossed gives one tick', (tester) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments.toString());
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpBar(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Home')),
    );
    haptics.clear();
    await finger.moveTo(tester.getCenter(find.text('Health')));
    await finger.moveTo(tester.getCenter(find.text('Profile')));
    expect(haptics, hasLength(2));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('assistive technology can select a tab', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBar(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Home')),
      matchesSemantics(
        label: 'Home',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Profile'));
    await tester.pumpAndSettle();
    expect(selected, [2]);
    semantics.dispose();
  });

  testWidgets('Reduce Motion moves the marker at once', (tester) async {
    await pumpBar(tester, reduceMotion: true);
    await tester.tap(find.text('Profile'));
    await tester.pump();
    expect(selected, [2]);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('Reduce Motion still shows which tab a slide has reached', (
    tester,
  ) async {
    await pumpBar(tester, reduceMotion: true);
    expect(find.byIcon(AppIcons.homeFill), findsOneWidget);
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Home')),
    );
    await finger.moveTo(tester.getCenter(find.text('Profile')));
    await tester.pump();
    expect(find.byIcon(AppIcons.profileFill), findsOneWidget);
    expect(find.byIcon(AppIcons.homeFill), findsNothing);
    await finger.up();
    await tester.pump();
    expect(selected, [2]);
  });

  testWidgets('a bar at rest asks for no frames', (tester) async {
    await pumpBar(tester);
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
