import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';

void main() {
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

  Future<void> pumpBar(WidgetTester tester, {bool reduceMotion = false}) async {
    selected = [];
    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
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
    );
  }

  testWidgets('a tap selects one tab once', (tester) async {
    await pumpBar(tester);
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    expect(selected, [1]);

    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    expect(selected, [1], reason: 'the open tab does not reload');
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
}
