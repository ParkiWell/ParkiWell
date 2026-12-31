import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/severity_picker.dart';
import 'package:parkiwell/Manage/symptom_moment.dart';
import 'package:parkiwell/Manage/symptom_trend_card.dart';
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart' show tapAndSettle;
import 'real_font.dart';
import 'symptoms.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    singleton.log.clear();
    singleton.logIDs.clear();
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(402, 1400),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: screen,
      ),
    );
    await tester.pumpAndSettle();
  }

  void addSymptom(String id, String time, String text, String severity) {
    singleton.log.add([time, text, severity]);
    singleton.logIDs.add(id);
  }

  group('symptom form on a small phone with the keyboard open', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('keeps the note and the button in reach at $scale', (
        tester,
      ) async {
        await pumpScreen(
          tester,
          const EditLogScreen(),
          size: const Size(375, 667),
          textScale: scale,
        );
        await tester.showKeyboard(find.byType(TextField));
        await pumpScreen(
          tester,
          const EditLogScreen(),
          size: const Size(375, 667),
          textScale: scale,
        );
        await tester.ensureVisible(find.byType(TextField));
        await tester.tap(find.byType(TextField));
        await tester.pump();
        // The keyboard opens after the field has focus, as on a phone.
        tester.view.viewInsets = FakeViewPadding(
          bottom: 260 * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        final note = tester.getRect(find.byType(TextField));
        final button = find.widgetWithText(ModernButton, 'Save symptom');
        if (scale == 1) {
          expect(tester.getRect(button).bottom, lessThanOrEqualTo(667 - 260));
          expect(note.top, lessThan(tester.getRect(button).top));
        } else {
          // Large text needs the room, so the button follows the form.
          final line = tester.getRect(find.byType(EditableText));
          expect(line.top, greaterThanOrEqualTo(kAppTopBarHeight));
          expect(line.top, lessThan(667 - 260 - 60));
          await tester.ensureVisible(
            find.widgetWithText(
              ModernButton,
              'Save symptom',
              skipOffstage: false,
            ),
          );
          await tester.pumpAndSettle();
          expect(button.hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the severity says which level is selected', (tester) async {
    await pumpScreen(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.text('Moderate'));
    await tester.pumpAndSettle();
    expect(find.text('Some effect on daily activities'), findsOneWidget);
    await tester.pump(kTouchSettle);
    await tester.tap(find.bySemanticsLabel('Tremor, moderate'));
    await tester.pumpAndSettle();
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Moderate, severity 3 of 5')),
      isSemantics(isChecked: true, isButton: true),
    );
    handle.dispose();
  });

  testWidgets('sleep, balance, and mood say what the severity rates', (
    tester,
  ) async {
    const question = 'How much trouble did you have with sleep?';
    await pumpScreen(tester, const EditLogScreen());
    await tester.tap(find.text('Sleep'));
    await tester.pumpAndSettle();
    expect(find.text(question), findsOneWidget);
    await tester.tap(find.text('Tremor'));
    await tester.pumpAndSettle();
    expect(find.text('How severe was each symptom?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SeverityPanel),
        matching: find.text(question),
      ),
      findsOneWidget,
    );
  });

  group('symptom history', () {
    String daysAgo(int days) {
      final now = DateTime.now();
      return formatLogTimestamp(DateTime(now.year, now.month, now.day - days));
    }

    Future<void> choose(WidgetTester tester, String field, String value) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^$field, ')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    testWidgets('can be limited to a symptom and a period', (tester) async {
      addSymptom('a', daysAgo(0), 'Tremor: left hand', 'Mild');
      addSymptom('b', daysAgo(13), 'Pain', 'Severe');
      addSymptom('c', daysAgo(14), 'Tremor', 'Severe');
      await pumpScreen(tester, const LogScreen());
      expect(find.text('3 symptom entries'), findsOneWidget);

      await choose(tester, 'Symptom', 'Tremor');
      expect(find.text('2 entries'), findsOneWidget);
      expect(find.byType(SymptomMomentCard), findsNWidgets(2));

      await choose(tester, 'Time period', 'Last 14 days');
      expect(find.text('1 entry'), findsOneWidget);
      expect(find.text('left hand'), findsOneWidget);

      await choose(tester, 'Symptom', 'All symptoms');
      expect(find.text('2 entries'), findsOneWidget);

      // One tap leads back to all entries from a list that has matches.
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('3 symptom entries'), findsOneWidget);
      expect(find.text('Clear filters'), findsNothing);
    });

    testWidgets('says a severity only where there is one', (tester) async {
      addSymptom('a', daysAgo(0), 'Tremor', 'Mild');
      addSymptom('b', daysAgo(1), 'Pain', 'Worse than usual');
      addSymptom('c', daysAgo(2), 'Mood', '');
      addSymptom('d', daysAgo(3), 'Sleep', '4');
      await pumpScreen(tester, const LogScreen());
      for (final words in ['Mild', '“Worse than usual”', 'Not rated', '“4”']) {
        expect(find.text(words), findsOneWidget);
      }
      // Empty bars would look like a severity of zero.
      expect(
        tester.widget<SeverityMeter>(find.byType(SeverityMeter)).level,
        SeverityLevel.mild,
      );
      final titles = [
        for (final name in ['Tremor', 'Pain', 'Mood', 'Sleep'])
          tester.getTopLeft(find.text(name)).dx,
      ];
      expect(titles.toSet(), hasLength(1));
    });

    testWidgets('shows symptoms of one time together, with one note', (
      tester,
    ) async {
      final time = daysAgo(1);
      addSymptom('b', time, 'Tiredness: after lunch', '');
      addSymptom('a', time, 'Tremor: after lunch', 'Mild');
      addSymptom('c', daysAgo(2), 'Pain', 'Severe');
      await pumpScreen(tester, const LogScreen());
      expect(find.byType(SymptomMomentCard), findsNWidgets(2));
      expect(find.text('after lunch'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Tremor')).dy,
        lessThan(tester.getTopLeft(find.text('Tiredness')).dy),
        reason: 'The order is the one of the form.',
      );
      await tester.tap(find.text('Tiredness'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditLogScreen>(find.byType(EditLogScreen)).entryId,
        'b',
      );
    });

    testWidgets('the last 30 days are a period', (tester) async {
      addSymptom('a', daysAgo(29), 'Tremor', 'Mild');
      addSymptom('b', daysAgo(30), 'Pain', 'Severe');
      await pumpScreen(tester, const LogScreen());
      await choose(tester, 'Time period', 'Last 30 days');
      expect(find.text('1 entry'), findsOneWidget);
      expect(find.text('Tremor'), findsOneWidget);
    });

    testWidgets('puts notes without a symptom together', (tester) async {
      addSymptom('a', daysAgo(0), 'Fell on the stairs', 'Mild');
      addSymptom('b', daysAgo(1), 'Slept badly', 'Severe');
      addSymptom('c', daysAgo(2), 'Tremor', 'Severe');
      await pumpScreen(tester, const LogScreen());
      expect(find.text('Fell on the stairs'), findsOneWidget);
      await choose(tester, 'Symptom', 'Other notes');
      expect(find.text('2 entries'), findsOneWidget);
      expect(find.text('Fell on the stairs'), findsOneWidget);
      expect(find.text('Slept badly'), findsOneWidget);
      expect(find.text('Tremor'), findsNothing);
    });

    testWidgets('no match and no entry at all are different', (tester) async {
      addSymptom('a', '09:00, 1 February 2020', 'Tremor', 'Mild');
      await pumpScreen(tester, const LogScreen());
      await choose(tester, 'Time period', 'Last 14 days');
      expect(find.text('No matching entries'), findsOneWidget);
      expect(find.text('No symptom entries yet'), findsNothing);

      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.byType(SymptomMomentCard), findsOneWidget);

      singleton.log.clear();
      singleton.logIDs.clear();
      await tester.pumpWidget(const SizedBox());
      await pumpScreen(tester, const LogScreen());
      expect(find.text('No symptom entries yet'), findsOneWidget);
      expect(find.text('Time period'), findsNothing);
    });
  });

  group('the trend card', () {
    final now = DateTime(2026, 12, 23, 12);
    Future<void> pumpCard(WidgetTester tester, List<List<String>> log) =>
        pumpScreen(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: SymptomTrendCard(entries: symptomsOf(log), now: now),
            ),
          ),
        );

    testWidgets('charts one symptom, and another one on request', (
      tester,
    ) async {
      await pumpCard(tester, [
        ['09:00, 20 December 2026', 'Tremor', 'Mild'],
        ['09:00, 21 December 2026', 'Tremor', 'Severe'],
        ['09:00, 22 December 2026', 'Pain', 'Very severe'],
      ]);
      final handle = tester.ensureSemantics();
      String chart(String symptom) => tester
          .getSemantics(
            find.bySemanticsLabel('$symptom severity, last 14 days'),
          )
          .value;
      expect(
        chart('Tremor'),
        'Sunday, December 20: 1 entry, mild. '
        'Monday, December 21: 1 entry, severe. No entries in 12 other days.',
      );

      await tester.tap(find.text('Symptom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pain'));
      await tester.pumpAndSettle();
      expect(
        chart('Pain'),
        'Tuesday, December 22: 1 entry, very severe. '
        'No entries in 13 other days.',
      );
      handle.dispose();
    });

    testWidgets('says how many entries of a day have a level', (tester) async {
      await pumpCard(tester, [
        ['09:00, 20 December 2026', 'Tremor', 'Mild'],
        ['10:00, 20 December 2026', 'Tremor', ''],
        ['11:00, 20 December 2026', 'Tremor', 'Worse than usual'],
        ['11:00, 21 December 2026', 'Tremor', '4'],
      ]);
      final handle = tester.ensureSemantics();
      expect(
        tester
            .getSemantics(
              find.bySemanticsLabel('Tremor severity, last 14 days'),
            )
            .value,
        'Sunday, December 20: 3 entries, 1 rated: mild. '
        'Monday, December 21: 1 entry. No entries in 12 other days.',
      );
      handle.dispose();
    });

    testWidgets('buttons step through the days with entries', (tester) async {
      await pumpCard(tester, [
        ['09:00, 12 December 2026', 'Tremor', 'Mild'],
        ['09:00, 20 December 2026', 'Tremor', 'Severe'],
        ['11:00, 20 December 2026', 'Tremor', 'Moderate'],
      ]);
      expect(find.byTooltip('Next day with entries'), findsNothing);
      final handle = tester.ensureSemantics();
      final chart = find.bySemanticsLabel('Tremor severity, last 14 days');
      await tester.tapAt(
        tester.getRect(chart).centerRight - const Offset(9, 0),
      );
      await tester.pump();
      expect(find.text('Sunday, December 20'), findsOneWidget);
      expect(find.text('2 entries, moderate to severe'), findsOneWidget);
      final next = find.widgetWithIcon(IconButton, AppIcons.forward);
      expect(tester.widget<IconButton>(next).onPressed, isNull);
      expect(tester.getSize(next).shortestSide, greaterThanOrEqualTo(48));

      await tester.tap(find.byTooltip('Previous day with entries'));
      await tester.pump();
      expect(find.text('Saturday, December 12'), findsOneWidget);
      expect(find.text('1 entry, mild'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a comparison comes with what it cannot say', (tester) async {
      await pumpScreen(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: SymptomTrendCard(
              entries: symptomsOf([
                ['09:00, 20 December 2026', 'Tremor: left hand', 'Mild'],
                ['09:00, 21 December 2026', 'Tremor: at rest', 'Mild'],
              ]),
              now: now,
              comparison: 'Tremor was rated the same.',
              sample: 'Based on 2 entries.',
            ),
          ),
        ),
        size: const Size(760, 1400),
      );
      expect(find.text('Tremor was rated the same.'), findsOneWidget);
      expect(find.text('Based on 2 entries.'), findsOneWidget);
      expect(find.textContaining('what causes a symptom'), findsOneWidget);
      expect(find.text('View symptom history'), findsNothing);
      // The note is no part of the name.
      expect(find.text('Tremor severity'), findsOneWidget);
    });

    testWidgets('the comparison and its caution have one size and fit a small '
        'phone', (tester) async {
      const comparison =
          'Tremor had an average severity of 2.9 in the 4 hours after a dose '
          'you recorded as taken and 1.8 at other times on days with a dose '
          'you recorded as taken. On this scale, 1 is very mild and 5 is very '
          'severe.';
      const caution = "This comparison doesn't show what causes a symptom.";
      const sample = 'Based on 26 entries.';
      for (final textScale in [1.0, 3.12]) {
        await pumpScreen(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: SymptomTrendCard(
                key: UniqueKey(),
                entries: symptomsOf([
                  ['09:00, 20 December 2026', 'Tremor', 'Mild'],
                ]),
                now: now,
                comparison: comparison,
                sample: sample,
              ),
            ),
          ),
          size: const Size(320, 568),
          textScale: textScale,
        );
        expect(tester.takeException(), isNull);
        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        double? sizeOf(String text) =>
            tester.widget<Text>(find.text(text)).style?.fontSize;
        expect(top(comparison), lessThan(top(caution)));
        expect(top(caution), lessThan(top(sample)));
        expect(sizeOf(caution), sizeOf(comparison));
        for (final text in [comparison, caution, sample]) {
          final box = tester.getRect(find.text(text));
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(320));
        }
      }
    });

    testWidgets('the chart names all five levels, and none touches another', (
      tester,
    ) async {
      await loadAppFont();
      for (final (size, textScale) in const [
        (Size(402, 874), 1.0),
        (Size(320, 568), 1.0),
        (Size(320, 568), 3.12),
      ]) {
        await pumpScreen(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: SymptomTrendCard(
                key: UniqueKey(),
                entries: symptomsOf([
                  ['09:00, 20 December 2026', 'Tremor', 'Mild'],
                ]),
                now: now,
              ),
            ),
          ),
          size: size,
          textScale: textScale,
        );
        // The names stand at the start of the plot, the mildest first.
        final names = <Rect>[];
        final plot = find.descendant(
          of: find.byType(SymptomTrendCard),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint &&
                '${widget.painter.runtimeType}' == '_PlotPainter',
          ),
        );
        expect(
          tester.renderObject(plot),
          paints..everything((method, arguments) {
            if (method != #drawParagraph) return true;
            final paragraph = arguments[0] as ui.Paragraph;
            final at = arguments[1] as Offset;
            if (at.dx == 0) {
              names.add(at & Size(paragraph.longestLine, paragraph.height));
            }
            return true;
          }),
        );
        final reason = '$size at $textScale';
        expect(names, hasLength(5), reason: reason);
        for (final (index, name) in names.indexed.skip(1)) {
          expect(
            names[index - 1].top - name.bottom,
            greaterThan(4),
            reason: reason,
          );
        }
        expect(names.last.top, greaterThanOrEqualTo(0), reason: reason);
      }
    });

    testWidgets('an empty period leads to the latest entry', (tester) async {
      await pumpCard(tester, [
        ['09:00, 20 November 2026', 'Tremor', 'Mild'],
      ]);
      await tester.tap(find.text('14 days'));
      await tester.pumpAndSettle();
      expect(find.text('No symptom entries in this period'), findsOneWidget);
      expect(
        find.text('The latest entry is from November 20, 2026.'),
        findsOneWidget,
      );
      await tester.tap(find.text('View the last 90 days'));
      await tester.pumpAndSettle();
      expect(find.text('1 symptom entry'), findsOneWidget);
    });
  });

  testWidgets('a changed entry stands clear of the message about it', (
    tester,
  ) async {
    for (var i = 0; i < 9; i++) {
      addSymptom('s$i', '0${9 - i}:00, 22 December 2026', 'Tremor', 'Mild');
    }
    await pumpScreen(tester, const LogScreen(), size: const Size(402, 874));
    final entry = find.text('6:00\u00A0AM');
    final row = find.descendant(
      of: find.ancestor(of: entry, matching: find.byType(SymptomMomentCard)),
      matching: find.text('Tremor'),
    );
    expect(tester.getCenter(row).dy, inInclusiveRange(560, 740));
    await tapAndSettle(tester, row);
    await tester.tap(find.bySemanticsLabel('Tremor, mild'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Severe'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Save changes'));
    expect(find.text('Changes saved'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(
      tester.getRect(row).bottom,
      lessThan(tester.getRect(find.text('Changes saved')).top),
    );
  });
}
