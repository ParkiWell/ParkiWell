import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/widgets/date_time_controls.dart';
import 'package:parkiwell/widgets/day_chooser.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  setUpAll(loadAppFont);

  final today = DateUtils.dateOnly(DateTime.now());
  DateTime ago(int days) => DateTime(today.year, today.month, today.day - days);

  DateTime? chosen;
  setUp(() => chosen = null);

  Future<void> choose(
    WidgetTester tester, {
    required DateTime first,
    DateTime? selected,
    double textScale = 1,
    Size size = usualPhone,
  }) async {
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await showDayChooser(
              context: context,
              title: 'Date taken',
              selected: selected ?? today,
              first: first,
              last: DateTime.now(),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
      size: size,
      textScale: textScale,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  for (final scale in [1.0, largestText]) {
    testWidgets('a scheduled dose offers only its valid days at $scale', (
      tester,
    ) async {
      await choose(tester, first: ago(1), textScale: scale, size: smallPhone);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Choose another date'), findsNothing);
      await tester.tap(find.text('Yesterday'));
      await tester.pumpAndSettle();
      expect(chosen, ago(1));
    });
  }

  testWidgets('a long range starts with the last seven days', (tester) async {
    await choose(tester, first: DateTime(2000));
    for (var i = 0; i < 7; i++) {
      expect(find.text(dayLabel(ago(i), DateTime.now())), findsOneWidget);
    }
    await tester.tap(find.text(dayLabel(ago(6), DateTime.now())));
    await tester.pumpAndSettle();
    expect(chosen, ago(6));
  });

  testWidgets('another date is one or more steps away', (tester) async {
    await choose(tester, first: DateTime(2000));
    await tester.ensureVisible(find.text('Choose another date'));
    await tester.tap(find.text('Choose another date'));
    await tester.pumpAndSettle();
    final later = find.widgetWithText(OutlinedButton, '1 day later');
    expect(tester.widget<OutlinedButton>(later).onPressed, isNull);
    await tester.tap(find.text('1 week earlier'));
    await tester.pump();
    await tester.tap(find.text('1 week earlier'));
    await tester.pump();
    await tester.tap(find.text('1 day earlier'));
    await tester.pump();
    expect(tester.widget<OutlinedButton>(later).onPressed, isNotNull);
    await tester.tap(find.text('Set date'));
    await tester.pumpAndSettle();
    expect(chosen, ago(15));
  });

  testWidgets('the largest text shows whole dates and no calendar', (
    tester,
  ) async {
    await choose(
      tester,
      first: DateTime(2000),
      selected: DateTime(2024, 3, 31),
      textScale: largestText,
      size: smallPhone,
    );
    final other = find.text('Choose another date', skipOffstage: false);
    await tester.ensureVisible(other);
    await tester.pumpAndSettle();
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(CalendarDatePicker), findsNothing);
    expect(find.text('Sunday, March 31, 2024'), findsOneWidget);
    // "Set date" is in view without scrolling.
    expect(find.text('Set date').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('−1 month', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('−1 month'));
    await tester.pump();
    await tester.tap(find.text('Set date'));
    await tester.pumpAndSettle();
    expect(chosen, DateTime(2024, 2, 29));
  });

  for (final (size, scale) in [
    for (final size in [smallPhone, const Size(375, 667), usualPhone])
      for (final scale in [1.0, 1.4, largestText]) (size, scale),
  ]) {
    testWidgets('the time picker needs no scroll on $size at $scale', (
      tester,
    ) async {
      TimeOfDay? time;
      final handle = tester.ensureSemantics();
      await pumpOnPhone(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => time = await showParkiWellTimePicker(
                context: context,
                initialTime: const TimeOfDay(hour: 8, minute: 0),
                title: 'Time',
              ),
              child: const Text('Open'),
            ),
          ),
        ),
        size: size,
        textScale: scale,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final step in [
        '1 hour later',
        '1 hour later',
        '1 hour earlier',
        '5 minutes later',
        '5 minutes later',
        '5 minutes earlier',
      ]) {
        final button = find.ancestor(
          of: find.bySemanticsLabel(step),
          matching: find.byType(OutlinedButton),
        );
        expect(
          tester.getBottomLeft(button.first).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(FilledButton)).dy),
          reason: '$step is in view',
        );
        await tester.tap(find.bySemanticsLabel(step));
        await tester.pump();
      }
      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();
      expect(time, const TimeOfDay(hour: 9, minute: 5));
      handle.dispose();
    });
  }
}
