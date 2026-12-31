import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/floating_tabs_view.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

const Size middlePhone = Size(375, 667);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'parkiwell_main_tutorial_completed_v1': true,
    });
    final singleton = Singleton();
    singleton
      ..firstTime = false
      ..page = AppTab.home;
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
  });

  /// The action that VoiceOver and TalkBack send for the item they move to.
  Future<void> showForScreenReader(WidgetTester tester, Finder item) async {
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.showOnScreen,
        nodeId: tester.getSemantics(item).id,
        viewId: tester.view.viewId,
      ),
    );
    await tester.pumpAndSettle();
  }

  final save = find.widgetWithText(ModernButton, 'Save');
  Widget rows({required bool isLazy, FocusNode Function(int)? node}) {
    Widget row(int i) => SizedBox(
      height: 60,
      child: TextButton(
        focusNode: node?.call(i),
        onPressed: () {},
        child: Text('Row $i'),
      ),
    );
    return AppPage(
      title: 'Rows',
      dock: ModernButton(text: 'Save', onPressed: () {}),
      body: isLazy
          ? PageScroll.builder(itemCount: 60, itemBuilder: (_, i) => row(i))
          : PageScroll(
              child: Column(children: [for (var i = 0; i < 60; i++) row(i)]),
            ),
    );
  }

  for (final isLazy in [false, true]) {
    final kind = isLazy ? 'a list built on demand' : 'a page';

    testWidgets('a screen reader brings an item of $kind above the dock', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpOnPhone(tester, rows(isLazy: isLazy));
      await tester.pumpAndSettle();
      final dock = tester.getRect(save);
      // Shows under the dock before anything asks for it.
      final item = find.text('Row 12', skipOffstage: false);
      expect(tester.getRect(item).bottom, greaterThan(dock.top));
      await showForScreenReader(tester, item);
      expect(tester.getRect(item).bottom, lessThanOrEqualTo(dock.top));
      expect(item.hitTestable(), findsOneWidget);
      handle.dispose();
    });

    testWidgets('keyboard focus walks through $kind above the dock', (
      tester,
    ) async {
      final nodes = [for (var i = 0; i < 60; i++) FocusNode()];
      addTearDown(() {
        for (final node in nodes) {
          node.dispose();
        }
      });
      await pumpOnPhone(tester, rows(isLazy: isLazy, node: (i) => nodes[i]));
      await tester.pumpAndSettle();
      nodes.first.requestFocus();
      await tester.pump();
      final dock = tester.getRect(save);
      for (var i = 1; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(nodes[i].hasPrimaryFocus, isTrue, reason: 'Row $i');
        final row = tester.getRect(find.text('Row $i'));
        expect(row.bottom, lessThanOrEqualTo(dock.top), reason: 'Row $i');
      }
      // Going back up needs no room at the bottom.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (var i = 28; i > 5; i--) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(find.text('Row $i').hitTestable(), findsOneWidget);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    });
  }

  testWidgets('a list built on demand still paints under the bar', (
    tester,
  ) async {
    await pumpOnPhone(tester, rows(isLazy: true));
    await tester.pumpAndSettle();
    final painted = [
      for (final element in find.textContaining('Row ').evaluate())
        tester.getRect(find.byWidget(element.widget)).bottom,
    ];
    expect(
      painted.last,
      greaterThan(tester.getRect(save).bottom),
      reason: 'content passes under the dock to the edge of the screen',
    );
  });

  testWidgets('an item stays below the floating control of a tab', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpOnPhone(
      tester,
      Scaffold(
        body: FloatingTabsView(
          title: 'Practice',
          labels: const ['Plan', 'History'],
          index: 0,
          onChanged: (_) {},
          semanticLabel: 'View',
          child: PageScroll.slivers(
            key: const ValueKey(0),
            slivers: [
              const FloatingTabsInset(),
              SliverList.builder(
                itemCount: 40,
                itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(PageScroll), const Offset(0, -600));
    await tester.pumpAndSettle();
    final item = find.text('7', skipOffstage: false);
    await showForScreenReader(tester, item);
    expect(
      tester.getRect(item).top,
      greaterThanOrEqualTo(tester.getRect(find.byType(SegmentedTabs)).bottom),
    );
    handle.dispose();
  });

  testWidgets('a second tap on a view switch reaches nothing in the new view', (
    tester,
  ) async {
    var index = 0;
    final pressed = <int>[];
    await pumpOnPhone(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: FloatingTabsView(
            title: 'Practice',
            labels: const ['Plan', 'History'],
            index: index,
            onChanged: (next) => setState(() => index = next),
            semanticLabel: 'View',
            child: Center(
              key: ValueKey(index),
              child: TextButton(
                onPressed: () => pressed.add(index),
                child: Text('Button $index'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Button 0'));
    await tester.tap(find.text('History'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Button 1'), warnIfMissed: false);
    expect(pressed, [0]);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Button 1'));
    expect(pressed, [0, 1]);
  });

  for (final scale in [1.0, largestText]) {
    testWidgets('no item rests behind a bar of the app at $scale', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      for (final (screen, targets, cover) in [
        (
          const EditScheduleScreen() as Widget,
          ['Add another time', 'Save and add another'],
          find.widgetWithText(ModernButton, 'Save medication'),
        ),
        (
          const EditLogScreen(initialSymptom: 'Tremor'),
          ['Another time', 'Very severe'],
          find.widgetWithText(ModernButton, 'Save symptom'),
        ),
        (
          const Navbar(),
          ['Log symptoms', 'Speech videos'],
          find.byType(LiquidTabBar),
        ),
      ]) {
        for (final target in targets) {
          await tester.pumpWidget(const SizedBox());
          await pumpOnPhone(
            tester,
            screen,
            size: middlePhone,
            textScale: scale,
          );
          await tester.pump(const Duration(seconds: 1));
          final item = find.text(target, skipOffstage: false).first;
          // Just below the screen, where a screen reader finds the next item.
          final position = Scrollable.of(tester.element(item)).position;
          final below = tester.getRect(item).top - middlePhone.height - 20;
          if (below > 0) position.jumpTo(position.pixels + below);
          await tester.pump();
          await showForScreenReader(tester, item);
          expect(
            tester.getRect(item).bottom,
            lessThanOrEqualTo(tester.getRect(cover).top),
            reason: target,
          );
        }
      }
      handle.dispose();
    });
  }

  group('with the keyboard and the largest text', () {
    for (final (size, keyboard) in [
      (smallPhone, 253.0),
      (middlePhone, 260.0),
    ]) {
      for (final (name, screen, label) in <(String, Widget, String)>[
        ('the medication form', const EditScheduleScreen(), 'Save medication'),
        ('the symptom form', const EditLogScreen(), 'Save symptom'),
        (
          'the erase page',
          ErasePage(isGuest: true, restart: () async {}),
          'Erase all data',
        ),
      ]) {
        testWidgets('$name shows the line being typed on $size', (
          tester,
        ) async {
          await pumpOnPhone(tester, screen, size: size, textScale: largestText);
          await tester.pumpAndSettle();
          final field = find.byType(TextField, skipOffstage: false).first;
          await tester.ensureVisible(field);
          await tester.pumpAndSettle();
          await tester.showKeyboard(field);
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
          await tester.pumpAndSettle();
          await tester.enterText(field, 'Levodopa');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final node = tester.widget<EditableText>(
            find.byType(EditableText).first,
          );
          expect(node.focusNode.hasFocus, isTrue, reason: 'keeps the focus');
          final line = tester.getRect(find.byType(EditableText).first);
          expect(line.top, greaterThanOrEqualTo(20 + kAppTopBarHeight));
          expect(line.bottom, lessThanOrEqualTo(size.height - keyboard));

          // The button ends the form and works there.
          final button = find.text(label, skipOffstage: false).last;
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          expect(
            tester.getRect(button).bottom,
            lessThanOrEqualTo(size.height - keyboard),
          );

          // The page is whole again once the keyboard is gone.
          await tester.tap(find.byTooltip('Close keyboard'));
          tester.view.viewInsets = FakeViewPadding.zero;
          await tester.pumpAndSettle();
          expect(node.focusNode.hasFocus, isFalse);
          expect(find.byTooltip('Close keyboard'), findsNothing);
          final end = tester.getRect(find.text(label).last);
          if (screen is ErasePage) {
            // This button never stands in the place of a usual action.
            expect(
              tester.getRect(find.widgetWithText(FilledButton, label)).top,
              greaterThan(tester.getRect(field).bottom),
            );
          } else {
            expect(end.bottom, greaterThan(size.height - 140));
          }
        });
      }
    }
  });

  testWidgets('ordinary text keeps the button above the keyboard', (
    tester,
  ) async {
    await pumpOnPhone(tester, const EditScheduleScreen(), keyboard: 336);
    await tester.pumpAndSettle();
    final button = tester.getRect(
      find.widgetWithText(ModernButton, 'Save medication'),
    );
    expect(button.bottom, lessThanOrEqualTo(874 - 336));
    expect(button.bottom, greaterThan(874 - 336 - 40));
  });

  for (final keyboard in [0.0, 336.0]) {
    testWidgets('nothing shows through the dock, keyboard $keyboard', (
      tester,
    ) async {
      await pumpOnPhone(
        tester,
        AppPage(
          title: 'Page',
          dock: ModernButton(text: 'Save', onPressed: () {}),
          body: PageScroll(
            child: Container(height: 3000, color: const Color(0xFFFF0000)),
          ),
        ),
        keyboard: keyboard,
      );
      await tester.pumpAndSettle();
      final button = tester.getRect(find.byType(ModernButton));
      final view = tester.binding.renderViews.single;
      final pixels = await tester.runAsync(() async {
        final image = await (view.debugLayer! as OffsetLayer).toImage(
          Offset.zero & tester.view.physicalSize,
        );
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!;
      });
      Color at(double x, double y) {
        final start = (y.floor() * usualPhone.width.toInt() + x.floor()) * 4;
        return Color.fromARGB(
          pixels!.getUint8(start + 3),
          pixels.getUint8(start),
          pixels.getUint8(start + 1),
          pixels.getUint8(start + 2),
        );
      }

      // The content reaches the dock, fades above it, and is gone around the
      // round ends of the button.
      expect(at(200, button.top - 60), const Color(0xFFFF0000));
      final fading = at(200, button.top - 16);
      expect(fading, isNot(const Color(0xFFFF0000)));
      for (final spot in [
        button.topLeft + const Offset(2, 2),
        button.bottomRight + const Offset(-3, -3),
        button.bottomCenter + const Offset(0, 4),
      ]) {
        expect(
          at(spot.dx, spot.dy),
          AppTheme.lightColors.background,
          reason: 'at $spot',
        );
      }
    });
  }
}
