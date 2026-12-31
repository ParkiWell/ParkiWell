import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
    expect(find.byType(CupertinoDatePicker), findsNothing);
    await openWheel(tester);
    expect(chosen(), day(1, 9, 30));
    expect(find.text('Yesterday at 9:30\u00A0AM'), findsOneWidget);

    await tap(tester, '1 hour earlier');
    await tap(tester, '5 minutes later');
    expect(chosen(), day(1, 8, 35));

    // The suggestion is one tap away, and the wheel closes.
    await tap(tester, 'Now');
    expect(chosen(), isNull);
    expect(find.byType(CupertinoDatePicker), findsNothing);
  });

  testWidgets('the wheel moves in steps of five minutes', (tester) async {
    await pumpField(tester, startAt: day(1, 9, 30));
    await openWheel(tester);
    final wheel = tester.widget<CupertinoDatePicker>(
      find.byType(CupertinoDatePicker),
    );
    expect(wheel.minuteInterval, 5);
    expect(roundedTime(DateTime(2026, 1, 1, 9, 34)).minute, 30);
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
    });
  }
}
