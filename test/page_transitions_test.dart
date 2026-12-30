import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'phone.dart';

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
}
