import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/modern_button.dart';

import 'phone.dart';

class _SlowRoute extends MaterialPageRoute<void> {
  _SlowRoute({required super.builder});

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 1200);
}

void main() {
  Future<void> open(WidgetTester tester, {required bool reduceMotion}) async {
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('Second page')),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
      reduceMotion: reduceMotion,
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
  }

  double opacityOf(WidgetTester tester, String text) => tester
      .widgetList<FadeTransition>(
        find.ancestor(
          of: find.text(text, skipOffstage: false),
          matching: find.byType(FadeTransition),
        ),
      )
      .fold(1, (value, fade) => value * fade.opacity.value);

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    final variant = TargetPlatformVariant.only(platform);

    testWidgets('a page fades in place under Reduce Motion', (tester) async {
      await open(tester, reduceMotion: true);
      final seen = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getTopLeft(find.text('Second page')), Offset.zero);
        if (i == 2) expect(opacityOf(tester, 'Second page'), lessThan(1));
        seen.add(opacityOf(tester, 'Second page'));
      }
      expect(seen, [...seen]..sort());
      expect(seen.last, 1);

      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Second page'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Second page'), findsNothing);
      expect(find.text('Open').hitTestable(), findsOneWidget);
    }, variant: variant);
  }

  testWidgets(
    'a page slides at the ordinary setting',
    (tester) async {
      await open(tester, reduceMotion: false);
      await tester.pump(const Duration(milliseconds: 48));
      expect(tester.getTopLeft(find.text('Second page')).dx, greaterThan(0));
      expect(opacityOf(tester, 'Second page'), 1);
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'a finger can still drag a page back under Reduce Motion',
    (tester) async {
      await open(tester, reduceMotion: true);
      await tester.pumpAndSettle();
      final finger = await tester.startGesture(const Offset(5, 300));
      await finger.moveBy(const Offset(120, 0));
      await tester.pump();
      await finger.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(tester.getTopLeft(find.text('Second page')).dx, greaterThan(100));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('Second page'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  group('the control at the bottom of a page', () {
    final iOS = TargetPlatformVariant.only(TargetPlatform.iOS);
    late int taps;

    /// Shows the control, and opens a page above it.
    Future<void> openAbove(
      WidgetTester tester, {
      PageRoute<void> Function(WidgetBuilder builder)? route,
    }) async {
      taps = 0;
      await pumpOnPhone(
        tester,
        AppPage(
          title: 'First page',
          dock: ModernButton(text: 'Save', onPressed: () => taps += 1),
          body: const SizedBox.expand(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      unawaited(
        Navigator.of(tester.element(find.text('Save'))).push(
          (route ?? (builder) => MaterialPageRoute<void>(builder: builder))(
            (_) => const Scaffold(body: Text('Second page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final control = find.text('Save', skipOffstage: false);

    Future<void> goBack(WidgetTester tester) async {
      Navigator.of(tester.element(find.text('Second page'))).pop();
      await tester.pump();
    }

    testWidgets('ignores the second tap of a tremor after Back', (
      tester,
    ) async {
      await openAbove(tester);
      final position = tester.getCenter(control);
      await goBack(tester);
      for (var waited = 0; waited < 560; waited += 80) {
        await tester.tapAt(position);
        await passTime(tester, const Duration(milliseconds: 80));
      }
      expect(taps, 0);

      // The pause is over soon after the page has left.
      await passTime(tester, const Duration(milliseconds: 80));
      await tester.tapAt(position);
      expect(taps, 1);
      await tester.pumpAndSettle();
    }, variant: iOS);

    testWidgets('waits for a page that leaves more slowly', (tester) async {
      await openAbove(tester, route: (builder) => _SlowRoute(builder: builder));
      final position = tester.getCenter(control);
      await goBack(tester);
      await passTime(tester, const Duration(milliseconds: 1000));
      expect(find.text('Second page'), findsOneWidget);
      await tester.tapAt(position);
      expect(taps, 0);
      await passTime(tester, const Duration(milliseconds: 240));
      await tester.tapAt(position);
      expect(taps, 1);
      await tester.pumpAndSettle();
    }, variant: iOS);

    testWidgets('works after a swipe back that was cancelled', (tester) async {
      await openAbove(tester);
      final finger = await tester.startGesture(const Offset(5, 300));
      await finger.moveBy(const Offset(60, 0));
      await tester.pump();
      await finger.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('Second page'), findsOneWidget);

      await goBack(tester);
      await tester.pumpAndSettle();
      await tester.tap(control);
      expect(taps, 1);
      await tester.pumpAndSettle();
    }, variant: iOS);

    testWidgets('works after a swipe across the whole width', (tester) async {
      await openAbove(tester);
      final finger = await tester.startGesture(const Offset(5, 300));
      await finger.moveBy(const Offset(100, 0));
      await tester.pump();
      await finger.moveBy(const Offset(500, 0));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.text('Second page'), findsNothing);
      await tester.tap(control);
      expect(taps, 1);
      await tester.pumpAndSettle();
    }, variant: iOS);
  });
}
