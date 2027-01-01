import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/record_filter.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/health_summary_screen.dart';
import 'package:parkiwell/summary/summary_document.dart';
import 'package:parkiwell/summary/summary_pdf.dart';
import 'package:parkiwell/summary/summary_preview_screen.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/app_page.dart' show GroupedRow;
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'export_channels.dart';
import 'pdf_reader.dart';
import 'phone.dart';
import 'real_font.dart';
import 'summary_samples.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final singleton = Singleton();
  final today = dayOf(DateTime.now());
  DateTime daysAgo(int days, [int hour = 9]) =>
      DateTime(today.year, today.month, today.day - days, hour, 5);
  late ExportChannels channels;

  void addSymptom(DateTime at, String text, String severity) {
    singleton.log.add([formatLogTimestamp(at), text, severity]);
    singleton.logIDs.add('$at $text');
  }

  void addDose(DateTime slot, {String status = 'taken'}) =>
      singleton.medicationEvents.add({
        'id': '$slot',
        'schedule_id': 'a',
        'medication_name': 'Levodopa',
        'scheduled_at': slot.toUtc().toIso8601String(),
        'taken_at': slot.toUtc().toIso8601String(),
        'status': status,
      });

  void clear() {
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
    singleton.recoverySessions.clear();
    singleton.name = 'Janet Rivera';
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    clear();
    addTearDown(clear);
    channels = ExportChannels.install();
    singleton.schedule.add(['Levodopa', '100 mg', 'Everyday', '08:00']);
    singleton.scheduleIDs.add('a');
    for (final days in [2, 3, 50]) {
      addDose(DateTime(today.year, today.month, today.day - days, 8));
    }
    addSymptom(daysAgo(1), 'Tremor: left hand', 'Mild');
    addSymptom(daysAgo(20), 'Stiffness', 'Severe');
    addSymptom(daysAgo(70), 'Tremor', 'Moderate');
    singleton.recoverySessions.add({
      'id': 's',
      'video_id': 'x',
      'title': 'Seated stretches',
      'type': Singleton.recoveryTypePhysical,
      'completed_at': daysAgo(4).toUtc().toIso8601String(),
    });
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(402, 3000),
    double textScale = 1,
    bool dark = false,
  }) => pumpOnPhone(
    tester,
    const HealthSummaryScreen(),
    size: size,
    textScale: textScale,
    dark: dark,
  );

  Future<void> choose(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// Opens the preview. The file is made in another isolate, which goes on while
  /// the page is there.
  Future<void> openPreview(WidgetTester tester) async {
    await tester.tap(find.text('Preview summary'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> waitForPdf(WidgetTester tester) async {
    await waitUntil(
      tester,
      () => find.textContaining('The PDF has').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
  }

  /// The line under the title of a choice.
  String detailOf(WidgetTester tester, String title) {
    final row = find.ancestor(
      of: find.text(title),
      matching: find.byType(MergeSemantics),
    );
    return tester
        .widgetList<Text>(
          find.descendant(of: row.first, matching: find.byType(Text)),
        )
        .last
        .data!;
  }

  bool isOn(WidgetTester tester, String title) => tester
      .widget<Switch>(
        find.descendant(
          of: find
              .ancestor(
                of: find.text(title),
                matching: find.byType(MergeSemantics),
              )
              .first,
          matching: find.byType(Switch),
        ),
      )
      .value;

  group('the choices', () {
    testWidgets('start with the usual parts and count the records', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Last 30 days'), findsOneWidget);
      expect(
        find.text(SummaryPeriod.lastDays(30, DateTime.now()).label),
        findsOneWidget,
      );
      expect(
        {
          for (final part in SummaryPart.values)
            if (find.text(part.label).evaluate().isNotEmpty)
              part: (isOn(tester, part.label), detailOf(tester, part.label)),
        },
        {
          SummaryPart.name: (false, 'Janet Rivera'),
          SummaryPart.symptoms: (true, '2 entries'),
          SummaryPart.notes: (
            false,
            '1 note. It may contain personal details.',
          ),
          SummaryPart.schedules: (true, '1 medication'),
          SummaryPart.doses: (true, '2 recorded doses'),
          SummaryPart.practice: (true, '1 session'),
          SummaryPart.results: (false, 'None in this period'),
          SummaryPart.entries: (
            true,
            'Lists each record with its date and time.',
          ),
        },
      );
    });

    testWidgets('stand in groups with a heading each', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      // The name comes first, so that nobody overlooks that it is off.
      final order = [
        for (final group in SummaryGroup.values) ...[
          group.label,
          for (final part in group.parts) part.label,
        ],
      ];
      expect(order, [
        'Personal information',
        'Your name',
        'Symptoms',
        'Symptom entries',
        'Notes',
        'Medications',
        'Medication list',
        'Dose records',
        'Practice',
        'Practice sessions',
        'Motion Coach results',
        'Level of detail',
        'Individual dates and times',
      ]);
      final places = [
        for (final text in order) tester.getTopLeft(find.text(text)).dy,
      ];
      expect(places, [...places]..sort());
      for (final group in SummaryGroup.values) {
        expect(
          tester.getSemantics(find.text(group.label)),
          isSemantics(label: group.label, isHeader: true),
        );
      }
      handle.dispose();
    });

    testWidgets('the level of detail says what it does now', (tester) async {
      await open(tester);
      const title = 'Individual dates and times';
      await choose(tester, title);
      expect(
        detailOf(tester, title),
        'Shows totals without individual dates and times.',
      );
      await choose(tester, title);
      expect(
        detailOf(tester, title),
        'Lists each record with its date and time.',
      );
    });

    for (final textScale in [1.0, 2.0, largestText]) {
      testWidgets('no switch moves another one, with text x$textScale', (
        tester,
      ) async {
        await open(
          tester,
          size: Size(402, 3000 * textScale),
          textScale: textScale,
        );
        Map<SummaryPart, Rect> places() => {
          for (final part in SummaryPart.values)
            part: tester.getRect(find.text(part.label)),
        };
        final before = places();
        // One after another, so that also the last kind of record goes off.
        for (final part in [...SummaryPart.values, ...SummaryPart.values]) {
          await tester.tap(find.text(part.label));
          await tester.pumpAndSettle();
          expect(places(), before, reason: part.label);
        }
      });
    }

    testWidgets('notes need symptoms, and a screen reader says so', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      Matcher row(String detail, {required bool isEnabled, String hint = ''}) =>
          isSemantics(
            label: 'Notes\n$detail',
            hint: hint,
            hasToggledState: true,
            isToggled: false,
            hasEnabledState: true,
            isEnabled: isEnabled,
          );
      const detail = '1 note. It may contain personal details.';
      SemanticsNode notes() => tester.getSemantics(find.text('Notes'));
      expect(notes(), row(detail, isEnabled: true));

      await choose(tester, 'Symptom entries');
      expect(
        notes(),
        row(
          detail,
          isEnabled: false,
          hint: 'Turn on Symptom entries to include the notes.',
        ),
      );
      await choose(tester, 'Notes');
      await choose(tester, 'Symptom entries');
      expect(isOn(tester, 'Notes'), isFalse);
      handle.dispose();
    });

    testWidgets('a part without records stays in its place and is off', (
      tester,
    ) async {
      singleton.name = '[Name]';
      singleton.recoverySessions.clear();
      await open(tester);
      for (final (part, detail) in [
        ('Practice sessions', 'None in this period'),
        ('Motion Coach results', 'None in this period'),
        ('Your name', 'No name saved'),
      ]) {
        expect(detailOf(tester, part), detail);
        await choose(tester, part);
        expect(isOn(tester, part), isFalse, reason: part);
      }
      // The report does not mention it either.
      await openPreview(tester);
      await waitForPdf(tester);
      expect(find.text('Doses'), findsOneWidget);
      expect(find.text('Practice'), findsNothing);
    });

    testWidgets('results that cannot be loaded are not called absent', (
      tester,
    ) async {
      await pumpOnPhone(
        tester,
        HealthSummaryScreen(history: _LockedHistory()),
        size: const Size(402, 3000),
      );
      await tester.pumpAndSettle();
      expect(
        detailOf(tester, 'Motion Coach results'),
        "Couldn't load your results. Go back and try again.",
      );
      expect(detailOf(tester, 'Practice sessions'), '1 session');
    });

    testWidgets('another period has its own dates and counts', (tester) async {
      await open(tester);
      await choose(tester, 'Last 30 days');
      final now = DateTime.now();
      for (final period in [
        SummaryPeriod.lastDays(14, now),
        SummaryPeriod.lastMonths(3, now),
        SummaryPeriod.lastMonths(12, now),
      ]) {
        expect(find.text(period.label), findsOneWidget);
      }
      await choose(tester, 'Last 14 days');
      expect(detailOf(tester, 'Symptom entries'), '1 entry');
      await choose(tester, 'Last 14 days');
      await choose(tester, 'Last 3 months');
      expect(detailOf(tester, 'Symptom entries'), '3 entries');
      expect(detailOf(tester, 'Dose records'), '3 recorded doses');
    });

    testWidgets('custom dates cannot be in the wrong order', (tester) async {
      await open(tester);
      await choose(tester, 'Last 30 days');
      await choose(tester, 'Custom dates');
      FilterField field(String label) => tester
          .widgetList<FilterField>(find.byType(FilterField))
          .firstWhere((field) => field.label == label);
      // They start with the days of the choice before.
      expect(field('Start date').value, shortDateWithYear(daysAgo(29)));
      expect(field('End date').value, shortDateWithYear(today));
      expect(detailOf(tester, 'Symptom entries'), '2 entries');

      await choose(tester, 'End date');
      // The first day is the limit, and "yesterday" one of the recent ones.
      await choose(tester, 'Yesterday');
      expect(field('End date').value, shortDateWithYear(daysAgo(1)));

      await choose(tester, 'Start date');
      expect(find.text('Today'), findsNothing);
      await choose(tester, 'Yesterday');
      expect(field('Start date').value, shortDateWithYear(daysAgo(1)));
      expect(field('End date').value, shortDateWithYear(daysAgo(1)));
      expect(detailOf(tester, 'Symptom entries'), '1 entry');

      // An earlier day is offered as far as the records go.
      await choose(tester, 'Start date');
      await choose(tester, 'Choose another date');
      final calendar = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(calendar.firstDate, dayOf(daysAgo(70)));
      expect(calendar.lastDate, dayOf(daysAgo(1)));
    });

    testWidgets('without records there is nothing to preview', (tester) async {
      clear();
      await open(tester);
      expect(find.text('Preview summary'), findsNothing);
      expect(
        find.textContaining('No records found for these dates.'),
        findsOneWidget,
      );
      addSymptom(DateTime.now(), 'Tremor', 'Mild');
      await open(tester, size: const Size(402, 2999));
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      expect(find.text('Preview summary'), findsOneWidget);
      // The same without a chosen part.
      for (final part in [
        'Symptom entries',
        'Dose records',
        'Practice sessions',
      ]) {
        await choose(tester, part);
      }
      expect(find.text('Preview summary'), findsNothing);
      expect(find.text('Select at least one type of record.'), findsOneWidget);
    });
  });

  group('the preview', () {
    Future<void> tapAndWait(WidgetTester tester, String text) async {
      final before = channels.calls.length;
      await tester.runAsync(() => tester.tap(find.text(text)));
      await waitUntil(
        tester,
        () =>
            channels.calls.length > before && !tester.binding.hasScheduledFrame,
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    testWidgets('shares the document that it shows', (tester) async {
      await open(tester);
      await openPreview(tester);
      expect(channels.calls, isEmpty);
      expect(find.text('Tremor'), findsWidgets);
      expect(find.text('left hand'), findsNothing);
      expect(find.textContaining("isn't encrypted"), findsOneWidget);
      await waitForPdf(tester);

      await tapAndWait(tester, 'Share');
      final (:method, :content, :arguments) = channels.calls.single;
      expect(method, 'share');
      final period = SummaryPeriod.lastDays(30, DateTime.now());
      expect(
        ((arguments['paths']! as List).single as String).split('/').last,
        'ParkiWell health summary '
        '${period.from.toIso8601String().substring(0, 10)} to '
        '${period.to.toIso8601String().substring(0, 10)}.pdf',
      );
      final document = PdfReader(content);
      expect(document.text, contains('Tremor'));
      expect(document.text, isNot(contains('left hand')));
      expect(document.text, isNot(contains('Janet')));
      // The sheet was closed, which is no error and no success.
      expect(find.byType(SnackBar), findsNothing);
      expect(channels.filesLeft, isEmpty);
    });

    for (final (action, answer, message) in <(String, Object?, String?)>[
      ('Save PDF', true, 'Summary saved.'),
      ('Save PDF', false, null),
      (
        'Save PDF',
        null,
        "Couldn't save the summary. Choose another location and try again.",
      ),
      (
        'Print',
        null,
        "Couldn't print the summary. Save it as a PDF, or try again.",
      ),
      ('Print', false, null),
      ('Share', null, "Couldn't open the sharing options. Try again."),
    ]) {
      testWidgets('$action answers $answer', (tester) async {
        // Null stands for a failure of the system.
        channels.answer = () =>
            answer ?? (throw PlatformException(code: 'document_failed'));
        await open(tester);
        await openPreview(tester);
        await waitForPdf(tester);
        await tapAndWait(tester, action);
        if (message == null) {
          expect(find.byType(SnackBar), findsNothing);
        } else {
          expect(find.text(message), findsOneWidget);
        }
        expect(channels.filesLeft, isEmpty);
        await tester.pumpAndSettle(const Duration(seconds: 13));
      });
    }

    testWidgets('every way out is in the first view', (tester) async {
      await loadAppFont();
      await open(tester, size: const Size(402, 874));
      await openPreview(tester);
      await waitForPdf(tester);
      const csv = 'Export as a spreadsheet (CSV)';
      for (final action in ['Save PDF', 'Share', 'Print', csv]) {
        expect(find.text(action).hitTestable(), findsOneWidget, reason: action);
      }
      // The two usual ways stay below the list, and saving is the filled one.
      final save = find.widgetWithText(ModernButton, 'Save PDF');
      final share = find.widgetWithText(ModernButton, 'Share');
      expect(tester.getTopLeft(save).dy, tester.getTopLeft(share).dy);
      expect(tester.getSize(save), tester.getSize(share));
      expect(tester.widget<ModernButton>(save).isOutlined, isFalse);
      expect(tester.widget<ModernButton>(share).isOutlined, isTrue);
      final before = tester.getTopLeft(save);
      await tester.drag(find.text(csv), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text(csv).hitTestable(), findsNothing);
      expect(tester.getTopLeft(save), before);
    });

    testWidgets('large text leaves one button and lists the other way', (
      tester,
    ) async {
      await loadAppFont();
      for (final (textScale, isLarge) in [
        (1.3, false),
        (1.4, true),
        (2, true),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await open(
          tester,
          size: const Size(402, 6000),
          textScale: textScale.toDouble(),
        );
        await openPreview(tester);
        await waitForPdf(tester);
        final reason = 'text x$textScale';
        expect(
          find.widgetWithText(ModernButton, 'Share'),
          isLarge ? findsNothing : findsOneWidget,
          reason: reason,
        );
        expect(
          find.widgetWithText(GroupedRow, 'Share'),
          isLarge ? findsOneWidget : findsNothing,
          reason: reason,
        );
        expect(
          find.widgetWithText(ModernButton, 'Save PDF'),
          findsOneWidget,
          reason: reason,
        );
        expect(tester.takeException(), isNull);
      }
      await tapAndWait(tester, 'Share');
      expect(channels.calls.single.method, 'share');
    });

    for (final action in ['Save PDF', 'Share', 'Print']) {
      testWidgets('$action shows that its window opens, once', (tester) async {
        final closed = Completer<Object?>();
        channels.answer = () => closed.future;
        await open(tester);
        await openPreview(tester);
        await waitForPdf(tester);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await tester.runAsync(() => tester.tap(find.text(action)));
        await tester.pump();
        final own = find.ancestor(
          of: find.text(action),
          matching: find.byWidgetPredicate(
            (widget) => widget is ModernButton || widget is GroupedRow,
          ),
        );
        expect(
          find.descendant(
            of: own,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        await waitUntil(tester, () => channels.calls.length == 1);
        // Neither the same action nor another one starts meanwhile.
        for (final other in ['Save PDF', 'Share', 'Print']) {
          await tester.runAsync(
            () => tester.tap(find.text(other), warnIfMissed: false),
          );
          await tester.pump();
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        expect(channels.calls, hasLength(1));

        await tester.runAsync(() async {
          closed.complete(action == 'Share' ? '' : false);
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });
    }

    testWidgets('printing is hidden where it is not available', (tester) async {
      channels.canPrint = false;
      await open(tester);
      await openPreview(tester);
      await waitForPdf(tester);
      expect(find.text('Save PDF'), findsOneWidget);
      expect(find.text('Print'), findsNothing);
    });

    testWidgets('a csv file is saved after a question', (tester) async {
      channels.answer = () => true;
      await open(tester);
      await openPreview(tester);
      await waitForPdf(tester);
      await choose(tester, 'Export as a spreadsheet (CSV)');
      expect(find.text('Export a CSV file?'), findsOneWidget);
      // The page behind the question says it once.
      expect(find.textContaining('encrypted'), findsOneWidget);
      await choose(tester, 'Cancel');
      expect(channels.calls, isEmpty);

      await choose(tester, 'Export as a spreadsheet (CSV)');
      await tapAndWait(tester, 'Save CSV');
      await tester.pumpAndSettle();
      final (:method, :content, :arguments) = channels.calls.single;
      expect(method, 'save');
      expect(arguments['name'], endsWith('.csv'));
      expect(arguments['mimeType'], 'text/csv');
      expect(utf8.decode(content), contains('Tremor,Mild,2'));
      expect(utf8.decode(content), isNot(contains('left hand')));
      expect(find.text('CSV file saved.'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 13));
    });

    testWidgets('the csv file says what it leaves out', (tester) async {
      await open(tester);
      await choose(tester, 'Your name');
      await openPreview(tester);
      await waitForPdf(tester);
      expect(
        find.text(
          'Includes the same records, without your name and the medication list.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the medication list alone has no csv file', (tester) async {
      await open(tester);
      for (final part in [
        'Symptom entries',
        'Dose records',
        'Practice sessions',
      ]) {
        await choose(tester, part);
      }
      await openPreview(tester);
      await waitForPdf(tester);
      expect(find.text('Save PDF'), findsOneWidget);
      expect(find.text('Export as a spreadsheet (CSV)'), findsNothing);
    });

    testWidgets('totals have no csv file', (tester) async {
      await open(tester);
      await choose(tester, 'Individual dates and times');
      await openPreview(tester);
      await waitForPdf(tester);
      expect(find.text('Save PDF'), findsOneWidget);
      expect(find.text('Export as a spreadsheet (CSV)'), findsNothing);
      expect(find.text('Symptom entries'), findsNothing);
    });

    HealthSummary sample() {
      final now = DateTime(2026, 12, 30, 14, 40);
      return Samples(
        now,
        days: 60,
      ).summary(SummaryPeriod.lastDays(30, now)).only(usualParts);
    }

    testWidgets('a failure keeps the words and offers another try', (
      tester,
    ) async {
      final makers = [
        () async => throw TimeoutException('slow'),
        () async => (bytes: Uint8List(0), pages: 1),
      ];
      await pumpOnPhone(
        tester,
        SummaryPreviewScreen(
          summary: sample(),
          create:
              (summary, {required blocks, required paper, required fonts}) =>
                  makers.removeAt(0)(),
        ),
        size: const Size(402, 2000),
      );
      await waitUntil(
        tester,
        () => find.text("Couldn't create the PDF").evaluate().isNotEmpty,
      );
      expect(find.text('Share'), findsNothing);
      expect(find.text('Save PDF'), findsNothing);
      expect(find.text('Export as a spreadsheet (CSV)'), findsOneWidget);
      expect(find.text('Health summary'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.text('Try again')));
      await waitForPdf(tester);
      expect(find.text('The PDF has 1 page.'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    });

    testWidgets('while the file is made, the words are there', (tester) async {
      final made = Completer<SummaryPdf>();
      await pumpOnPhone(
        tester,
        SummaryPreviewScreen(
          summary: sample(),
          create:
              (summary, {required blocks, required paper, required fonts}) =>
                  made.future,
        ),
        size: const Size(402, 2000),
      );
      await tester.pump();
      expect(find.text('Freezing'), findsOneWidget);
      expect(find.textContaining('The PDF has'), findsNothing);
      // A button waits for the file and then goes on.
      channels.answer = () => true;
      await tester.tap(find.text('Save PDF'));
      await tester.pump(const Duration(seconds: 1));
      expect(
        [
          for (final button in tester.widgetList<ModernButton>(
            find.byType(ModernButton),
          ))
            (button.text, button.isLoading),
        ],
        [('Save PDF', true), ('Share', false)],
      );
      expect(channels.calls, isEmpty);
      await tester.runAsync(() async {
        made.complete((bytes: Uint8List.fromList([1]), pages: 79));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await waitUntil(tester, () => channels.calls.length == 1);
      expect(
        find.text(
          'The PDF has 79 pages. To make it shorter, turn off individual dates '
          'and times.',
        ),
        findsOneWidget,
      );
      await waitUntil(
        tester,
        () => find.text('Summary saved.').evaluate().isNotEmpty,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 13));
    });

    for (final signsOut in [false, true]) {
      for (final action in [
        'Save PDF',
        'Share',
        'Print',
        'Export as a spreadsheet (CSV)',
      ]) {
        testWidgets('$action opens no dialog after '
            '${signsOut ? 'signing out' : 'leaving the page'}', (tester) async {
          final made = Completer<SummaryPdf>();
          await pumpOnPhone(
            tester,
            const Scaffold(),
            size: const Size(402, 2000),
          );
          final navigator = tester.state<NavigatorState>(
            find.byType(Navigator).first,
          );
          unawaited(
            navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => SummaryPreviewScreen(
                  summary: sample(),
                  create:
                      (
                        summary, {
                        required blocks,
                        required paper,
                        required fonts,
                      }) => made.future,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(action));
          await tester.pump(const Duration(milliseconds: 300));
          if (find.text('Save CSV').evaluate().isNotEmpty) {
            await tester.pump(const Duration(milliseconds: 300));
            await tester.tap(find.text('Save CSV'));
            await tester.pump();
          }
          if (signsOut) {
            singleton.name = '[Name]';
            // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
            singleton.notifyListeners();
          } else {
            navigator.popUntil((route) => route.isFirst);
          }
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(SummaryPreviewScreen), findsNothing);

          made.complete((bytes: Uint8List.fromList([1]), pages: 1));
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump();
          }
          expect(channels.calls, isEmpty);
          expect(channels.filesLeft, isEmpty);
        });
      }
    }

    testWidgets('it closes when the records of the person are gone', (
      tester,
    ) async {
      await open(tester);
      await openPreview(tester);
      await waitForPdf(tester);
      expect(find.byType(SummaryPreviewScreen), findsOneWidget);
      singleton.name = '[Name]';
      // Any change of the store tells the pages.
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      singleton.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.byType(SummaryPreviewScreen), findsNothing);
    });

    testWidgets('a screen reader hears each row as one', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      await openPreview(tester);
      await waitForPdf(tester);
      // A row of a table says its titles, which a person sees above it once.
      expect(
        find.semantics.byLabel(
          RegExp(r'^Stiffness\. Entries: 1\. Days: 1\. 1.severe$'),
        ),
        findsOne,
      );
      expect(
        find.semantics.byLabel(RegExp(r'^Days with symptom entries\n2 of 30$')),
        findsOne,
      );
      // An entry reads its symptom, its severity, and its time together.
      expect(
        find.semantics.byLabel(
          RegExp(r'^Tremor\nMild\n\w{3}, \w{3} \d+, 9:05'),
        ),
        findsOne,
      );
      handle.dispose();
    });
  });

  group('the parts of the preview', () {
    setUpAll(loadAppFont);
    final now = DateTime(2026, 12, 30, 14, 40);
    final month = Samples(
      now,
      days: 60,
      entriesPerDay: 1.5,
    ).summary(SummaryPeriod.lastDays(30, now));

    Future<void> show(
      WidgetTester tester, {
      required Size size,
      double textScale = 1,
    }) => pumpOnPhone(
      tester,
      SummaryPreviewScreen(
        summary: month,
        create: (summary, {required blocks, required paper, required fonts}) =>
            Completer<SummaryPdf>().future,
      ),
      size: size,
      textScale: textScale,
    );

    for (final (size, textScale) in [
      (smallPhone, 1.0),
      (smallPhone, 1.35),
      (usualPhone, 1.0),
      (usualPhone, 2.0),
      (usualPhone, largestText),
      (smallPhone, largestText),
    ]) {
      testWidgets('fit ${size.width.round()} points with text x$textScale', (
        tester,
      ) async {
        // A tall view reaches the end of a long document in fewer steps.
        await show(tester, size: Size(size.width, 2400), textScale: textScale);
        final list = tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position;
        var views = 0;
        while (true) {
          expect(tester.takeException(), isNull);
          expect(splitWords(tester), isEmpty);
          for (final paint in tester.renderObjectList<RenderBox>(
            find.byType(CustomPaint),
          )) {
            expect(paint.size.width, lessThanOrEqualTo(size.width));
          }
          views++;
          if (list.pixels >= list.maxScrollExtent) break;
          list.jumpTo(math.min(list.pixels + 1700, list.maxScrollExtent));
          await tester.pump();
        }
        expect(views, greaterThan(3));
        expect(find.text('Motion Coach results'), findsWidgets);
      });
    }

    testWidgets('are tables, and entries with labels for large text', (
      tester,
    ) async {
      await show(tester, size: const Size(402, 9000));
      expect(find.text('Taken'), findsWidgets);
      expect(find.textContaining('Taken: '), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await show(tester, size: const Size(402, 22000), textScale: largestText);
      expect(find.textContaining('Taken: '), findsWidgets);
      expect(find.text('Medication'), findsNothing);
    });

    testWidgets('describe each chart to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await show(tester, size: const Size(402, 9000));
      final plots = describeSummary(
        month,
      ).whereType<SummaryPlots>().expand((block) => block.plots);
      expect(plots, isNotEmpty);
      for (final plot in plots) {
        expect(find.semantics.byLabel(plot.description), findsOne);
      }
      expect(
        find.semantics.byLabel(
          RegExp(
            r'^Dec 7 to 13\. Taken: \d+\. Skipped: \d+\. Not recorded: \d+$',
          ),
        ),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('leave out what only a table needs', (tester) async {
      await show(tester, size: const Size(402, 20000));
      expect(find.text('Dose records'), findsOneWidget);
      expect(find.textContaining('An empty cell'), findsNothing);
      expect(find.textContaining('Taken at '), findsWidgets);
    });
  });

  group('fits every phone', () {
    setUpAll(loadAppFont);
    for (final (name, size, scale, dark) in [
      ('the smallest phone', smallPhone, 1.0, false),
      ('the smallest phone with double size', smallPhone, 2.0, true),
      ('the largest text', usualPhone, largestText, false),
      (
        'the largest text on the smallest phone',
        smallPhone,
        largestText,
        false,
      ),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, size: size, textScale: scale, dark: dark);
        expect(tester.takeException(), isNull);
        expect(splitWords(tester), isEmpty);
        // The period and the main button are in the first view.
        expect(find.text('Time period').hitTestable(), findsOneWidget);
        // The titles of short and long rows begin at one line.
        expect({
          for (final part in SummaryPart.values)
            tester.getTopLeft(find.text(part.label, skipOffstage: false)).dx,
        }, hasLength(1));
        await choose(tester, 'Last 30 days');
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Custom dates'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text('Custom dates'));
        await tester.pumpAndSettle();
        await choose(tester, 'Custom dates');
        expect(find.text('Start date'), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(splitWords(tester), isEmpty);
        await openPreview(tester);
        expect(find.text('Save PDF').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(splitWords(tester), isEmpty);
        // The page is built as far as it was scrolled.
        await tester.scrollUntilVisible(
          find.text('Your summary'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await waitForPdf(tester);
        final list = find.byType(Scrollable).last;
        for (var i = 0; i < 12; i++) {
          await tester.drag(list, const Offset(0, -400));
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(splitWords(tester), isEmpty);
        }
      });
    }
  });
}

/// Results whose key the device does not give out.
class _LockedHistory extends MotionSessionHistory {
  @override
  Future<List<MotionSessionRecord>> load() async => throw StateError('locked');
}
