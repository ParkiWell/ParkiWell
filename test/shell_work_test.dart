import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/community.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Main/profile.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/app_shaders.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

/// Guards how much the tab shell does. The tests count widgets, frames, and
/// layers, so their result does not depend on the speed of the machine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test font is wide enough to wrap a title, which moves every tab.
  setUpAll(loadAppFont);
  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton()
      ..firstTime = false
      ..page = AppTab.home;
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule
      ..clear()
      ..add(['Levodopa', '1 tablet', 'Everyday', '08:00']);
    singleton.scheduleIDs
      ..clear()
      ..add('a');
    singleton.medicationEvents.clear();
  });

  const tabs = [
    HomeScreen,
    ManageScreen,
    RecoveryScreen,
    CommunityScreen,
    ProfileScreen,
  ];

  Future<void> show(WidgetTester tester, AppTab tab) async {
    singleton.setPage(tab);
    await tester.pumpAndSettle();
  }

  /// Opens the shell and every tab, and returns to Home.
  Future<void> openAllTabs(WidgetTester tester) async {
    await pumpOnPhone(tester, const Navbar());
    await tester.pump(const Duration(seconds: 2));
    for (final tab in [...AppTab.values.skip(1), AppTab.home]) {
      await show(tester, tab);
    }
  }

  /// Counts the widgets that [act] rebuilds in each tab.
  Future<Map<Type, int>> rebuilds(Future<void> Function() act) async {
    final counts = <Type, int>{};
    debugOnRebuildDirtyWidget = (element, _) {
      // A picture pauses its own animation in a hidden tab.
      if (element.widget is Image) return;
      void count(Type type) {
        if (tabs.contains(type)) counts[type] = (counts[type] ?? 0) + 1;
      }

      count(element.widget.runtimeType);
      element.visitAncestorElements((ancestor) {
        count(ancestor.widget.runtimeType);
        return ancestor.widget is! Navbar;
      });
    };
    try {
      await act();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
    return counts;
  }

  /// Saves a symptom entry as the form does.
  Future<void> save(WidgetTester tester, String symptom) async {
    await tester.runAsync(
      () => singleton.saveLog(
        formatLogTimestamp(DateTime.now()),
        symptom,
        'Mild',
      ),
    );
  }

  testWidgets('a tab change builds no opened tab again', (tester) async {
    await openAllTabs(tester);
    for (final tab in [...AppTab.values.skip(1), AppTab.home]) {
      final counts = await rebuilds(() async {
        singleton.setPage(tab);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
      });
      // Community asks whether it is on screen, to load new posts when it is.
      counts.remove(CommunityScreen);
      expect(counts, isEmpty, reason: 'to ${tab.name}');
    }
  });

  testWidgets('text size and theme still reach the kept tabs', (tester) async {
    await openAllTabs(tester);
    RenderParagraph label() =>
        tester.renderObject<RenderParagraph>(find.text('Log symptoms'));
    expect(label().textScaler.scale(10), 10);
    final ink = label().text.style?.color;
    await pumpOnPhone(tester, const Navbar(), textScale: 1.6, dark: true);
    await tester.pumpAndSettle();
    expect(label().textScaler.scale(10), 16);
    expect(label().text.style?.color, isNot(ink));
  });

  testWidgets('a save rebuilds only the visible tab', (tester) async {
    await openAllTabs(tester);
    singleton.openView(TabView.symptoms);
    await tester.pumpAndSettle();
    await show(tester, AppTab.profile);
    final counts = await rebuilds(() async {
      await save(tester, 'Stiffness');
      await tester.pumpAndSettle();
    });
    expect(counts.keys, [ProfileScreen]);

    // A tab that waited reads the records once, when it is opened.
    expect(find.text('Stiffness', skipOffstage: false), findsOneWidget);
    await show(tester, AppTab.health);
    // The shortcut, the recent entry, and the bar of the trend.
    expect(find.text('Stiffness', skipOffstage: false), findsNWidgets(3));
    final again = await rebuilds(() => show(tester, AppTab.profile));
    expect(again, isEmpty);
    await show(tester, AppTab.home);
  });

  testWidgets('a save on a page above the shell waits for the way back', (
    tester,
  ) async {
    await openAllTabs(tester);
    final navigator = Navigator.of(tester.element(find.byType(Navbar)));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const LogScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final counts = await rebuilds(() async {
      await save(tester, 'Tremor');
      await tester.pumpAndSettle();
    });
    expect(counts, isEmpty);
    expect(find.text('Tremor'), findsOneWidget, reason: 'the page is shown');

    final back = await rebuilds(() async {
      navigator.pop();
      await tester.pumpAndSettle();
    });
    expect(back.keys, [HomeScreen]);
  });

  testWidgets('a scroll builds nothing and draws no row again', (tester) async {
    await openAllTabs(tester);
    for (final (tab, name) in tabs.indexed) {
      await show(tester, AppTab.values[tab]);
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(name),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      // Past the title, where only the page moves.
      position.jumpTo(50);
      await tester.pump();
      var builds = 0;
      var paints = 0;
      debugOnRebuildDirtyWidget = (_, _) => builds++;
      debugOnProfilePaint = (_) => paints++;
      try {
        position.jumpTo(54);
        await tester.pump();
      } finally {
        debugOnRebuildDirtyWidget = null;
        debugOnProfilePaint = null;
      }
      expect(builds, 0, reason: '$name');
      expect(paints, lessThan(15), reason: '$name');
    }
  });

  testWidgets('an idle shell schedules no frame', (tester) async {
    await openAllTabs(tester);
    for (final (tab, name) in tabs.indexed) {
      await show(tester, AppTab.values[tab]);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '$name');
      expect(tester.binding.transientCallbackCount, 0, reason: '$name');
    }
  });

  testWidgets('the shell draws one backdrop filter and no other extra layer', (
    tester,
  ) async {
    await tester.runAsync(AppShaders.load);
    await openAllTabs(tester);
    for (final (tab, name) in tabs.indexed) {
      await show(tester, AppTab.values[tab]);
      final costly = <Layer>[];
      void visit(Layer? layer) {
        for (; layer != null; layer = layer.nextSibling) {
          if (layer is BackdropFilterLayer ||
              layer is ShaderMaskLayer ||
              layer is ImageFilterLayer ||
              layer is ColorFilterLayer ||
              (layer is OpacityLayer && layer.alpha != 255) ||
              (layer is ClipPathLayer &&
                  layer.clipBehavior == Clip.antiAliasWithSaveLayer)) {
            costly.add(layer);
          }
          if (layer is ContainerLayer) visit(layer.firstChild);
        }
      }

      visit(tester.binding.renderViews.first.debugLayer);
      expect(costly, hasLength(1), reason: '$name');
      expect(costly.single, isA<BackdropFilterLayer>());
    }
  });
}
