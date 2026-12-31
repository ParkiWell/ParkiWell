import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/choice_tile.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:parkiwell/widgets/time_wheel.dart';
import 'package:parkiwell/widgets/when_field.dart';

import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  setUpAll(loadAppFont);

  DateTime day(int back, int hour, int minute) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - back, hour, minute);
  }

  /// Shows the field and returns what it reported last.
  Future<DateTime? Function()> pumpField(
    WidgetTester tester, {
    required DateTime startAt,
    String suggestion = 'Now',
    Size size = usualPhone,
    double textScale = 1,
  }) async {
    DateTime? chosen;
    await pumpOnPhone(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: StatefulBuilder(
            builder: (context, setState) => WhenField(
              suggestion: suggestion,
              value: chosen,
              startAt: () => startAt,
              onChanged: (time) => setState(() => chosen = time),
            ),
          ),
        ),
      ),
      size: size,
      textScale: textScale,
    );
    return () => chosen;
  }

  Future<void> openWheel(WidgetTester tester) async {
    await tester.tap(find.text('Another time'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('another time opens the wheel, and what it shows is the answer', (
    tester,
  ) async {
    final chosen = await pumpField(tester, startAt: day(1, 9, 30));
    expect(find.byType(TimeWheel), findsNothing);
    await openWheel(tester);
    expect(chosen(), day(1, 9, 30));
    expect(find.text('Yesterday at 9:30\u00A0AM'), findsOneWidget);

    await tap(tester, '1 hour earlier');
    await tap(tester, '5 minutes later');
    expect(chosen(), day(1, 8, 35));

    // The suggestion is one tap away, and the wheel closes.
    await tap(tester, 'Now');
    expect(chosen(), isNull);
    expect(find.byType(TimeWheel), findsNothing);
  });

  /// Turns the hours or the minutes [by] one row.
  Future<void> turn(
    WidgetTester tester, {
    required bool hours,
    int by = 1,
  }) async {
    final wheel = find.byType(CupertinoPicker).at(hours ? 0 : 1);
    await tester.ensureVisible(wheel);
    await tester.pump();
    await tester.drag(wheel, Offset(0, -44.0 * by), touchSlopY: 0);
    await tester.pumpAndSettle();
  }

  testWidgets('the wheel moves in steps of five minutes', (tester) async {
    final chosen = await pumpField(tester, startAt: day(1, 9, 55));
    await openWheel(tester);
    await turn(tester, hours: true);
    expect(chosen(), day(1, 10, 55));
    // The minutes go on after the last ones, in the same hour.
    await turn(tester, hours: false);
    expect(chosen(), day(1, 10, 0));
    expect(roundedTime(DateTime(2026, 1, 1, 9, 34)).minute, 30);
  });

  ChoiceTile half(WidgetTester tester, String label) =>
      tester.widget(find.widgetWithText(ChoiceTile, label));

  testWidgets('AM and PM are one tap away, and the wheel keeps its hour', (
    tester,
  ) async {
    final chosen = await pumpField(tester, startAt: day(1, 18, 30));
    await openWheel(tester);
    expect(half(tester, 'PM').selected, isTrue);
    expect(half(tester, 'AM').selected, isFalse);
    final wheel = tester.element(find.byType(CupertinoPicker).first);

    await tap(tester, 'AM');
    expect(chosen(), day(1, 6, 30));
    expect(half(tester, 'AM').selected, isTrue);
    expect(tester.element(find.byType(CupertinoPicker).first), same(wheel));
    await turn(tester, hours: true);
    expect(chosen(), day(1, 7, 30));

    await tap(tester, 'PM');
    expect(chosen(), day(1, 19, 30));
    await turn(tester, hours: true);
    expect(chosen(), day(1, 20, 30));
  });

  testWidgets('the half changes between 11 and 12, in both directions', (
    tester,
  ) async {
    final chosen = await pumpField(tester, startAt: day(1, 11, 30));
    await openWheel(tester);
    await turn(tester, hours: true);
    expect(chosen(), day(1, 12, 30));
    expect(half(tester, 'PM').selected, isTrue);
    await turn(tester, hours: true, by: -1);
    expect(chosen(), day(1, 11, 30));
    expect(half(tester, 'AM').selected, isTrue);

    // It is the same for midnight, and after a tap on the other half.
    await tap(tester, 'PM');
    expect(chosen(), day(1, 23, 30));
    await turn(tester, hours: true);
    expect(chosen(), day(1, 0, 30));
    expect(half(tester, 'AM').selected, isTrue);
    await turn(tester, hours: true, by: -1);
    expect(chosen(), day(1, 23, 30));

    // The minutes leave the half alone, and the step buttons agree with the
    // wheel.
    await tap(tester, 'AM');
    for (var i = 0; i < 6; i++) {
      await turn(tester, hours: false);
    }
    expect(chosen(), day(1, 11, 0));
    await tap(tester, '1 hour later');
    expect(chosen(), day(1, 12, 0));
    await tap(tester, '5 minutes earlier');
    expect(chosen(), day(1, 11, 55));
    await tap(tester, '5 minutes later');
    expect(chosen(), day(1, 12, 0));
    await turn(tester, hours: true);
    expect(chosen(), day(1, 13, 0));
  });

  testWidgets('a fling over many hours ends in the right half', (tester) async {
    for (final (start, isPm) in [(9, false), (21, true), (9, true)]) {
      final chosen = await pumpField(tester, startAt: day(1, start, 30));
      await openWheel(tester);
      if (isPm != start >= 12) await tap(tester, 'PM');
      final from = chosen()!.hour;
      final picker = find.byType(CupertinoPicker).first;
      final controller = tester
          .widget<CupertinoPicker>(picker)
          .scrollController!;
      for (final distance in [-300.0, -500.0, 400.0]) {
        final row = controller.selectedItem;
        final hour = chosen()!.hour;
        await tester.fling(picker, Offset(0, distance), 2500);
        await tester.pumpAndSettle();
        final moved = controller.selectedItem - row;
        expect(moved.abs(), greaterThan(12), reason: 'from $from');
        expect(chosen(), day(1, (hour + moved) % 24, 30));
        final isNowPm = chosen()!.hour >= 12;
        expect(half(tester, isNowPm ? 'PM' : 'AM').selected, isTrue);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a clock with 24 hours has no halves', (tester) async {
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    final chosen = await pumpField(tester, startAt: day(1, 11, 30));
    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    await tester.pump();
    await openWheel(tester);
    expect(find.byType(ChoiceTile), findsNWidgets(5));
    expect(find.text('AM'), findsNothing);
    await turn(tester, hours: true);
    expect(chosen(), day(1, 12, 30));
    await turn(tester, hours: true);
    expect(chosen(), day(1, 13, 30));
    expect(find.text('Yesterday at 13:30'), findsOneWidget);
  });

  testWidgets('a screen reader can set each part of the time', (tester) async {
    final handle = tester.ensureSemantics();
    final chosen = await pumpField(tester, startAt: day(1, 9, 30));
    await openWheel(tester);
    final hours = find.semantics.byPredicate(
      (node) => node.value == "9 o'clock",
    );
    expect(hours, findsOne);
    tester.semantics.increase(hours);
    await tester.pumpAndSettle();
    expect(chosen(), day(1, 10, 30));
    expect(
      find.semantics.byPredicate((node) => node.value == '30 minutes'),
      findsOne,
    );
    expect(
      tester.getSemantics(find.widgetWithText(ChoiceTile, 'PM')),
      isSemantics(
        label: 'PM',
        isButton: true,
        hasCheckedState: true,
        isChecked: false,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a saved minute between two steps stays as it is', (
    tester,
  ) async {
    final chosen = await pumpField(tester, startAt: day(1, 9, 32));
    await openWheel(tester);
    expect(chosen(), day(1, 9, 32));
    // The buttons lead to the full steps.
    await tap(tester, '5 minutes earlier');
    expect(chosen(), day(1, 9, 30));
  });

  testWidgets('a time to come is named beside the wheel', (tester) async {
    await pumpField(
      tester,
      startAt: DateTime.now().add(const Duration(minutes: 2)),
    );
    await openWheel(tester);
    expect(find.text(futureTimeError), findsOneWidget);
  });

  testWidgets('a few possible days have a choice each', (tester) async {
    DateTime? chosen;
    await pumpOnPhone(
      tester,
      Scaffold(
        body: MomentPicker(
          value: day(1, 23, 30),
          first: day(1, 0, 0),
          onChanged: (time) => chosen = time,
        ),
      ),
    );
    expect(find.text('Another day'), findsNothing);
    await tap(tester, 'Today');
    expect(chosen, day(0, 23, 30));
  });

  for (final (size, scale) in [
    (usualPhone, 1.0),
    (smallPhone, 1.0),
    (smallPhone, 2.0),
    (smallPhone, largestText),
  ]) {
    testWidgets('fits $size at $scale', (tester) async {
      await pumpField(
        tester,
        startAt: day(1, 12, 30),
        size: size,
        textScale: scale,
      );
      await openWheel(tester);
      expect(tester.takeException(), isNull);
      expect(splitWords(tester), isEmpty);
      for (final label in ['−5 min', '5 minutes earlier']) {
        for (final element in find.text(label).evaluate()) {
          expect(element.size!.height, greaterThan(0));
        }
      }
      final halves = [
        for (final label in ['AM', 'PM'])
          tester.getRect(find.widgetWithText(ChoiceTile, label)),
      ];
      for (final rect in halves) {
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));
      }
      expect(halves.first.overlaps(halves.last), isFalse);
      if (scale >= 1.4) {
        expect(halves.first.top, halves.last.top, reason: 'side by side');
      }
    });
  }
}
