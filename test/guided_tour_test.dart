import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/services/tutorial_service.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';

/// The tour over the real tabs, and the paths that texts name.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({
    'parkiwell_main_tutorial_completed_v1': true,
  });
  final singleton = Singleton();
  final tour = TutorialService();
  const tabs = ['Home', 'Health', 'Practice', 'Community', 'Profile'];

  setUp(() => singleton.page = AppTab.profile);
  tearDown(tour.dismiss);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// The title of the card. The bar and the page can show the same word.
  Finder card(String title) => find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.data == title &&
        widget.style?.fontSize ==
            AppTheme.lightTheme().textTheme.headlineSmall!.fontSize,
  );

  for (final (name, size, scale) in [
    ('an ordinary phone', usualPhone, 1.0),
    ('the smallest phone at the largest text', smallPhone, largestText),
  ]) {
    testWidgets('Help repeats the tour through every tab on $name', (
      tester,
    ) async {
      await pumpOnPhone(tester, const Navbar(), size: size, textScale: scale);
      await settle(tester);
      Future<void> open(String row) async {
        await tester.ensureVisible(find.text(row));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text(row));
        await settle(tester);
      }

      await open('Help and about');
      await open('Replay the tour');

      final bar = tester.getRect(find.byType(LiquidTabBar));
      for (final (index, tab) in tabs.indexed) {
        expect(find.text('Step ${index + 1} of 5'), findsOneWidget);
        expect(card(tab), findsOneWidget);
        expect(singleton.page, AppTab.values[index]);
        final next = find.text(index == 4 ? 'Done' : 'Next');
        expect(next.hitTestable(), findsOneWidget);
        // The card leaves the tab that it points at in view. The largest text
        // needs the whole screen.
        if (scale == 1) expect(tester.getRect(next).bottom, lessThan(bar.top));
        await tester.tap(next);
        await settle(tester);
      }
      // The tour ends where the day starts, whichever tab came last.
      expect(singleton.page, AppTab.home);
      expect(tour.isActive, isFalse);
      expect(await tour.shouldShowTutorial(), isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  test('no text sends a person to a page that does not exist', () {
    // Preferences, data, and the account are in Profile.
    final gone = RegExp(
      r'(in|under|from|open) Settings[,.]? (under|then|open|for|and)|'
      r'under Settings|from Settings|settingsScreen',
      caseSensitive: false,
    );
    final files = [
      ...Directory('lib').listSync(recursive: true),
      ...Directory('legal').listSync(),
    ].whereType<File>();
    for (final file in files) {
      if (!file.path.endsWith('.dart') && !file.path.endsWith('.md')) continue;
      // A sentence can go over several literals.
      final text = file.readAsStringSync().replaceAll(
        RegExp(r"'\s*\n\s*'"),
        '',
      );
      expect(gone.firstMatch(text)?.group(0), isNull, reason: file.path);
    }
    for (final route in const ['/scheduleScreen', '/logScreen']) {
      expect(namedRoutes, contains(route));
    }
  });
}
