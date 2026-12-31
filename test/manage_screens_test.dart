import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Manage/dose_history_screen.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/record_summary.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/Manage/severity_picker.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/symptom_trend.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
  });

  /// Waits until the recorder accepts the next dose.
  Future<void> settle(WidgetTester tester) async {
    await waitInRealTime(tester, DoseRecorder.defaultSettle);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(402, 1400),
    double textScale = 1,
    bool dark = false,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
        onGenerateRoute: onGenerateAppRoute,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: screen),
      ),
    );
    // The entrance starts on the first frame and ends well inside a second.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 900));
  }

  /// Opens [screen] above a page, so that finishing it has a way back.
  Future<void> openScreen(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(402, 1400),
  }) async {
    await pumpScreen(
      tester,
      size: size,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => screen)),
          child: const Text('Start page'),
        ),
      ),
    );
    await tester.tap(find.text('Start page'));
    await tester.pumpAndSettle();
  }

  void addMedication(String id, String name, {String times = ''}) {
    singleton.schedule.add([name, '', 'Everyday', if (times != '') times]);
    singleton.scheduleIDs.add(id);
  }

  void addSymptom(String id, String time, String text, String severity) {
    singleton.log.add([time, text, severity]);
    singleton.logIDs.add(id);
  }

  group('Health tab', () {
    testWidgets('records a dose with one tap', (tester) async {
      addMedication('a', 'Levodopa');
      await pumpScreen(tester, const ManageScreen());
      expect(find.text('Levodopa'), findsOneWidget);

      await tapLive(tester, find.widgetWithText(ModernButton, 'Mark as taken'));

      expect(singleton.medicationEvents.single['status'], 'taken');
      expect(find.textContaining('Levodopa marked as taken at'), findsOne);
      await settle(tester);
      expect(find.text("All of today's doses are recorded"), findsOneWidget);
      expect(find.text('1 dose taken'), findsOneWidget);

      await tapLive(tester, find.text('Undo'));
      expect(singleton.medicationEvents.single['status'], 'scheduled');
      expect(
        find.widgetWithText(ModernButton, 'Mark as taken'),
        findsOneWidget,
      );
    });

    testWidgets('a double tap never marks the dose that comes next', (
      tester,
    ) async {
      // Two times keep two separate cards. Both have passed or are open all
      // day whatever the hour of the test run.
      addMedication('a', 'Levodopa');
      addMedication('b', 'Rasagiline', times: '00:00');
      await pumpScreen(tester, const ManageScreen());

      // The card asks about one dose, and the list below it about the other.
      final buttons = find.widgetWithText(ModernButton, 'Mark as taken');
      expect(buttons, findsNWidgets(2));
      final target = tester.getCenter(buttons.first);
      for (var i = 0; i < 2; i++) {
        await tester.runAsync(() async {
          await tester.tapAt(target);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        });
        await tester.pump();
        await tester.pump();
      }
      expect(singleton.medicationEvents, hasLength(1));

      await settle(tester);
      await tapLive(tester, find.widgetWithText(ModernButton, 'Mark as taken'));
      expect(singleton.medicationEvents, hasLength(2));
      expect(
        {for (final event in singleton.medicationEvents) event['schedule_id']},
        {'a', 'b'},
      );
    });

    testWidgets('a repeated dose is asked about before it is recorded', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      // It was entered again after its dose of now was recorded.
      addMedication('b', 'Levodopa', times: '00:00');
      singleton.medicationEvents.add({
        'id': 'x',
        'schedule_id': 'gone',
        'medication_name': 'Levodopa',
        'scheduled_at': today.toUtc().toIso8601String(),
        'taken_at': now.toUtc().toIso8601String(),
        'status': 'taken',
      });
      await pumpScreen(tester, const ManageScreen());
      final take = find.widgetWithText(ModernButton, 'Mark as taken');

      Future<void> read() => tester.pump(kTouchSettle * 2);

      await tapLive(tester, take);
      expect(find.text('Record another dose?'), findsOneWidget);
      expect(
        find.textContaining('Levodopa is already recorded as taken at'),
        findsOneWidget,
      );
      // The second tap of a tremor answers nothing.
      await tester.tapAt(tester.getCenter(find.text('Record another dose')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Record another dose?'), findsOneWidget);
      expect(singleton.medicationEvents, hasLength(1));

      await read();
      await tapLive(tester, find.text('Keep one record'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Record another dose?'), findsNothing);
      expect(find.textContaining('Kept one record.'), findsOneWidget);
      expect(
        singleton.medicationEvents.where((item) => item['status'] == 'taken'),
        hasLength(1),
      );
      await settle(tester);
      expect(take, findsNothing);

      await tapLive(tester, find.text('Undo'));
      await tapLive(tester, take);
      await read();
      await tapLive(tester, find.text('Record another dose'));
      expect(singleton.medicationEvents, hasLength(2));
      expect(singleton.medicationEvents.last['status'], 'taken');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Levodopa marked as taken at'), findsOne);
      await settle(tester);
      await tapLive(tester, find.text('Undo'));
      expect(singleton.medicationEvents.first['status'], 'taken');
      expect(singleton.medicationEvents.last['status'], 'scheduled');
    });

    testWidgets('a skip binds to its planned time and can be corrected', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '00:00');
      await pumpScreen(tester, const ManageScreen());

      await tapLive(tester, find.text('Taken earlier or skipped'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Mark as skipped'));
      final event = singleton.medicationEvents.single;
      final now = DateTime.now();
      expect(event['status'], 'skipped');
      expect(
        DateTime.parse(event['scheduled_at'] as String).toLocal(),
        DateTime(now.year, now.month, now.day),
      );

      await settle(tester);
      // The legend of the week has the same word.
      await tapLive(tester, find.text('Skipped').first);
      await tester.pumpAndSettle();
      await tapLive(tester, find.textContaining('Change to taken'));
      expect(singleton.medicationEvents.single['status'], 'taken');
      await settle(tester);

      // Undo of a correction brings the skip back.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tapLive(tester, find.text('Undo'));
      expect(singleton.medicationEvents.single['status'], 'skipped');
      // The message closes on the clock that opened it.
      await tester.pumpAndSettle();
      await waitForSaves(tester);
    });

    testWidgets('follows the records without a rebuild from the shell', (
      tester,
    ) async {
      await pumpScreen(tester, const ManageScreen());
      await tester.tap(find.text('Symptoms'));
      await tester.pumpAndSettle();
      expect(find.text('Recent symptoms'), findsNothing);

      await tester.runAsync(
        () => singleton.saveLog('08:30, 12 February 2026', 'Sleep', 'Mild'),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Recent symptoms'), findsOneWidget);
      expect(find.text('Sleep'), findsOneWidget);
    });

    testWidgets('a symptom tile opens the form with that symptom chosen', (
      tester,
    ) async {
      await pumpScreen(tester, const ManageScreen());
      await tester.tap(find.text('Symptoms'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stiffness'));
      await tester.pumpAndSettle();

      final form = tester.widget<EditLogScreen>(find.byType(EditLogScreen));
      expect(form.initialSymptom, 'Stiffness');
    });
  });

  group('symptom form', () {
    testWidgets('saves a chosen symptom and returns to where it was opened', (
      tester,
    ) async {
      await openScreen(tester, const EditLogScreen());
      await tester.tap(find.text('Tremor'));
      await tester.tap(find.text('Severe'));
      await tester.enterText(find.byType(TextField), 'left hand');
      await tapLive(tester, find.text('Save symptom'));

      expect(singleton.log.single.sublist(1), ['Tremor: left hand', 'Severe']);
      await tester.pumpAndSettle();
      expect(find.text('Start page'), findsOneWidget);
      expect(find.text('Tremor logged'), findsOneWidget);

      await tapLive(tester, find.text('Undo'));
      expect(singleton.log, isEmpty);
    });

    testWidgets('asks for a symptom next to the choices', (tester) async {
      await openScreen(tester, const EditLogScreen());
      await tester.tap(find.text('Save symptom'));
      // The error is felt as two taps, the second one a moment later.
      await tester.pump(const Duration(milliseconds: 120));
      const missing = 'Choose a symptom or add your own.';
      expect(find.text(missing), findsOneWidget);
      expect(find.text('Select a severity.'), findsOneWidget);
      expect(singleton.log, isEmpty);

      // A note alone does not say what the entry is about.
      await tester.enterText(find.byType(TextField), 'Fell on the stairs');
      await tester.tap(find.text('Severe'));
      await tapLive(tester, find.text('Save symptom'));
      expect(find.text(missing), findsOneWidget);
      expect(singleton.log, isEmpty);

      await tester.ensureVisible(find.text('Mood'));
      await tester.tap(find.text('Mood'));
      await tester.pump();
      expect(find.text(missing), findsNothing);
    });

    testWidgets('an edit keeps the parts that were not touched', (
      tester,
    ) async {
      addSymptom('x', 'some other time', 'Shaky after lunch', '3');
      await openScreen(tester, const EditLogScreen(entryId: 'x'));
      expect(
        tester.widget<SeverityPicker>(find.byType(SeverityPicker)).value,
        isNull,
        reason: 'A number is no level.',
      );
      await tester.enterText(find.byType(TextField), 'Shaky after tea');
      await tapLive(tester, find.text('Save changes'));
      expect(singleton.log.single, ['some other time', 'Shaky after tea', '3']);
      expect(singleton.logIDs.single, 'x');
    });

    for (final (what, severity) in [
      ('a severity in own words', 'Worse than usual'),
      ('a missing severity', ''),
    ]) {
      testWidgets('an edit keeps $what', (tester) async {
        addSymptom('x', '08:30, 12 February 2026', 'Tremor', severity);
        await openScreen(tester, const EditLogScreen(entryId: 'x'));
        await tester.enterText(find.byType(TextField), 'left hand');
        await tapLive(tester, find.text('Save changes'));
        expect(singleton.log.single, [
          '08:30, 12 February 2026',
          'Tremor: left hand',
          severity,
        ]);
      });
    }

    testWidgets('deleting asks first and can be undone', (tester) async {
      addSymptom('x', '08:30, 12 February 2026', 'Tremor', 'Mild');
      await openScreen(
        tester,
        const EditLogScreen(entryId: 'x'),
        size: const Size(760, 1400),
      );
      await tapLive(tester, find.text('Delete entry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep entry'));
      await tester.pumpAndSettle();
      expect(singleton.log, hasLength(1));

      await tapLive(tester, find.text('Delete entry'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Delete'));
      expect(singleton.log, isEmpty);
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Undo'));
      expect(singleton.log.single, [
        '08:30, 12 February 2026',
        'Tremor',
        'Mild',
      ]);
      await tester.pumpAndSettle();
      await waitForSaves(tester);
    });
  });

  testWidgets('a long history builds only the rows on screen', (tester) async {
    for (var i = 0; i < 400; i++) {
      final day = (i % 28) + 1;
      addSymptom('id-$i', '08:30, $day February 2024', 'Entry $i', 'Mild');
    }
    await pumpScreen(tester, const LogScreen(), size: const Size(402, 874));
    expect(find.text('400 symptom entries'), findsOneWidget);
    expect(
      find.textContaining('Entry ', skipOffstage: false).evaluate().length,
      lessThan(20),
    );
  });

  group('medication form', () {
    testWidgets('saves days in week order and presets in clock order', (
      tester,
    ) async {
      await openScreen(tester, const EditScheduleScreen());
      await tester.enterText(find.byType(TextField).first, 'Levodopa');
      await tester.tap(find.text('Evening'));
      await tester.tap(find.text('Morning'));
      await tester.tap(find.text('Specific days'));
      await tester.pumpAndSettle();
      for (final day in ['Fri', 'Mon', 'Wed']) {
        await tester.tap(find.text(day));
      }
      await tester.pump();
      expect(
        find.text(
          'Monday, Wednesday, and Friday at 8:00\u00A0AM and 6:00\u00A0PM',
        ),
        findsOneWidget,
      );
      await tapLive(tester, find.text('Save medication'));

      expect(singleton.schedule.single.take(4), [
        'Levodopa',
        '',
        'Every Monday, Wednesday, Friday',
        '08:00,18:00',
      ]);
    });

    testWidgets('Save and add another starts clean', (tester) async {
      await openScreen(tester, const EditScheduleScreen());
      await tester.enterText(find.byType(TextField).first, 'Levodopa');
      await tester.tap(find.text('Morning'));
      final another = find.text('Save and add another');
      await tester.ensureVisible(another);
      await tester.pumpAndSettle();
      await tapLive(tester, another);
      expect(find.text('Levodopa added'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Rasagiline');
      await tapLive(tester, find.text('Save medication'));
      expect(singleton.schedule.last.take(4), [
        'Rasagiline',
        '',
        'Everyday',
        '',
      ]);

      await tester.pumpAndSettle();
      expect(find.text('Start page'), findsOneWidget);
      await tapLive(tester, find.text('Undo'));
      expect(singleton.schedule.single.first, 'Levodopa');
    });

    testWidgets('errors stand under their fields', (tester) async {
      await openScreen(tester, const EditScheduleScreen());
      await tester.tap(find.text('Specific days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save medication'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the medication name.'), findsOneWidget);
      expect(find.text('Select at least one day.'), findsOneWidget);
      expect(singleton.schedule, isEmpty);
    });

    testWidgets('an edit addresses the medication by id', (tester) async {
      addMedication('a', 'Levodopa', times: '08:00,10:30');
      await openScreen(tester, const EditScheduleScreen(scheduleId: 'a'));
      // A reload can move rows while the form is open.
      singleton.schedule.insert(0, ['Other', '', 'Everyday']);
      singleton.scheduleIDs.insert(0, 'b');
      await tester.enterText(find.byType(TextField).first, 'Levodopa 100 mg');
      await tapLive(tester, find.text('Save changes'));
      expect(singleton.schedule, [
        ['Other', '', 'Everyday'],
        ['Levodopa 100 mg', '', 'Everyday', '08:00,10:30'],
      ]);
    });

    testWidgets('new times on a day with a record ask when they start', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      addMedication('a', 'Levodopa', times: '00:00');
      singleton.medicationEvents.add({
        'id': 'x',
        'schedule_id': 'a',
        'medication_name': 'Levodopa',
        'scheduled_at': today.toUtc().toIso8601String(),
        'taken_at': today.toUtc().toIso8601String(),
        'status': 'taken',
      });
      await openScreen(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tester.tap(find.text('Evening'));
      await tester.pump();

      await tapLive(tester, find.text('Save changes'));
      expect(find.text('When should the new schedule start?'), findsOneWidget);
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(singleton.schedule.single, hasLength(4));
      expect(find.text('Edit medication'), findsOneWidget);

      await tapLive(tester, find.text('Save changes'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Tomorrow'));
      final row = MedicationRow(singleton.schedule.single);
      expect(row.times, '00:00,18:00');
      expect(row.earlier, [
        (until: tomorrow, days: 'Everyday', times: '00:00'),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Start page'), findsOneWidget);
    });

    testWidgets('free text from an earlier version is kept until changed', (
      tester,
    ) async {
      singleton.schedule.add(['Cream', '', 'Twice a day']);
      singleton.scheduleIDs.add('a');
      await openScreen(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tapLive(tester, find.text('Save changes'));
      expect(singleton.schedule.single[2], 'Twice a day');
    });

    testWidgets('the keyboard never covers the save button', (tester) async {
      await pumpScreen(
        tester,
        const EditScheduleScreen(),
        size: const Size(402, 874),
      );
      tester.view.viewInsets = FakeViewPadding(
        bottom: 336 * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const EditScheduleScreen(),
        ),
      );
      await tester.pumpAndSettle();
      final button = tester.getRect(
        find.widgetWithText(ModernButton, 'Save medication'),
      );
      expect(button.bottom, lessThanOrEqualTo(874 - 336));
    });
  });

  group('a medication', () {
    final now = DateTime.now();
    DateTime on(int daysAgo, int hour, [int minute = 0]) =>
        DateTime(now.year, now.month, now.day - daysAgo, hour, minute);

    void addRecord(String id, DateTime slot, {DateTime? takenAt}) =>
        singleton.medicationEvents.add({
          'id': id,
          'schedule_id': 'a',
          'medication_name': 'Levodopa',
          'scheduled_at': slot.toUtc().toIso8601String(),
          'taken_at': takenAt?.toUtc().toIso8601String(),
          'status': takenAt == null ? 'skipped' : 'taken',
        });

    testWidgets('shows both times of an earlier dose and corrects it', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '08:00');
      addRecord('x', on(2, 8), takenAt: on(2, 9, 15));
      await pumpScreen(tester, const MedicationDetailScreen(scheduleId: 'a'));
      expect(find.text('Scheduled for 8:00\u00A0AM'), findsWidgets);

      await tapLive(tester, find.text('Taken at 9:15\u00A0AM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit time taken'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Time taken'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 minutes later'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();
      await tapLive(tester, find.text('Save time taken'));

      final event = singleton.medicationEvents.single;
      expect(event['id'], 'x');
      expect(DateTime.parse('${event['scheduled_at']}').toLocal(), on(2, 8));
      expect(DateTime.parse('${event['taken_at']}').toLocal(), on(2, 9, 20));
      await settle(tester);
      expect(find.text('Taken at 9:20\u00A0AM'), findsOneWidget);
      await tester.pumpAndSettle();
      await waitForSaves(tester);
    });

    testWidgets('records an earlier dose under its scheduled time', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '00:00');
      await pumpScreen(tester, const MedicationDetailScreen(scheduleId: 'a'));
      await tapLive(tester, find.text('Record an earlier dose'));
      await tester.pumpAndSettle();
      expect(find.text('Which dose was it?'), findsOneWidget);
      expect(find.text('Not a scheduled dose'), findsOneWidget);
      await tapLive(tester, find.text('Mark as taken').last);

      final event = singleton.medicationEvents.single;
      expect(DateTime.parse('${event['scheduled_at']}').toLocal(), on(0, 0));
      expect(DateTime.parse('${event['taken_at']}').toLocal(), on(0, 0));
      await settle(tester);
      await tester.pumpAndSettle();
      await waitForSaves(tester);
    });

    testWidgets('says when an earlier dose becomes a separate record', (
      tester,
    ) async {
      const notice =
          'This adds a separate record for a dose you have already taken.';
      addMedication('a', 'Levodopa', times: '00:00');
      await pumpScreen(tester, const MedicationDetailScreen(scheduleId: 'a'));
      Future<void> open() async {
        await tester.tap(find.text('Record an earlier dose'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text(notice), findsNothing);
      await tester.tap(find.text('Not a scheduled dose'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      // The selection stays when the time changes.
      await tester.tap(find.text('Time taken'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);
      Navigator.of(tester.element(find.text(notice))).pop();
      await tester.pumpAndSettle();

      // With a record for every scheduled dose, only a separate one is left.
      addRecord('x', on(0, 0), takenAt: on(0, 0));
      addRecord('y', on(1, 0), takenAt: on(1, 0));
      await open();
      expect(find.text('Which dose was it?'), findsNothing);
      expect(find.text(notice), findsOneWidget);
    });

    testWidgets('the week tells recorded and unrecorded doses apart', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '00:00');
      addRecord('x', on(3, 0), takenAt: on(3, 0));
      addRecord('y', on(2, 0));
      await pumpScreen(tester, const MedicationDetailScreen(scheduleId: 'a'));
      expect(find.textContaining('1 taken · 1 skipped · '), findsOneWidget);
      final handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp(': 1 skipped')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(': 1 not recorded')), findsWidgets);
      handle.dispose();
    });

    testWidgets('the dose history filters and keeps deleted medications', (
      tester,
    ) async {
      final now = DateTime.now();
      // Days of the last month exist on every day of a test run.
      DateTime day(int day) => DateTime(now.year, now.month - 1, day);
      addMedication('a', 'Levodopa', times: '00:00');
      addMedication('b', 'Rasagiline', times: '00:00');
      // Proves that the dose of the 11th was already on the schedule.
      addRecord('w', day(10), takenAt: day(10));
      addRecord('x', day(12), takenAt: day(12));
      addRecord('y', day(13));
      singleton.medicationEvents.add({
        ...singleton.medicationEvents.first,
        'id': 'z',
        'schedule_id': 'gone',
        'medication_name': 'Amantadine',
      });
      await pumpScreen(
        tester,
        const DoseHistoryScreen(),
        size: const Size(402, 6000),
      );
      await tester.tap(find.byTooltip('Earlier month'));
      await tester.pumpAndSettle();
      final month = '${logMonthNames[day(1).month - 1]} ${day(1).year}';
      expect(find.text(month), findsOneWidget);
      expect(find.text('Amantadine'), findsOneWidget);
      expect(find.text('12:00\u00A0AM dose · Skipped'), findsOneWidget);
      expect(find.text('Not recorded'), findsWidgets);

      Future<void> filter(String field, String choice) async {
        await tester.tap(find.text(field));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice).last);
        await tester.pumpAndSettle();
      }

      await filter('Status', 'Skipped');
      expect(find.text('1 skipped dose'), findsOneWidget);
      expect(find.text('Amantadine'), findsNothing);
      await filter('Medication', 'Amantadine');
      expect(find.text('No matching doses'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Clear filters'), findsNothing);

      // A dose of a deleted medication can be corrected, and no further one
      // can be added to it.
      await tapLive(tester, find.text('Amantadine'));
      await tester.pumpAndSettle();
      expect(find.text('Clear dose record'), findsOneWidget);
      expect(find.text('Record another dose'), findsNothing);
      await tapLive(tester, find.text('Change to skipped'));
      expect(singleton.medicationEvents.last['status'], 'skipped');
      await settle(tester);

      // An old dose without a record was not taken just now.
      await tapLive(tester, find.text('Not recorded').last);
      await tester.pumpAndSettle();
      expect(find.text('Taken at 12:00\u00A0AM'), findsWidgets);
      expect(find.text('Taken just now'), findsNothing);
      await tapLive(tester, find.text('Mark as skipped'));
      expect(singleton.medicationEvents, hasLength(5));
      await settle(tester);
      await tester.pumpAndSettle();
      await waitForSaves(tester);
    });

    for (final scale in [1.0, 3.1]) {
      testWidgets('a group can be recorded in part, text at $scale', (
        tester,
      ) async {
        addMedication('a', 'Levodopa', times: '00:00');
        addMedication('b', 'Rasagiline', times: '00:00');
        await pumpScreen(
          tester,
          const ManageScreen(),
          size: const Size(375, 667),
          textScale: scale,
        );
        final options = find.text('Taken earlier or skipped');
        await tester.ensureVisible(options);
        await tester.pumpAndSettle();
        await tapLive(tester, options);
        await tester.pumpAndSettle();
        final handle = tester.ensureSemantics();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();

        Future<void> toggle(String name) async {
          await tester.ensureVisible(find.text(name).last);
          await tester.pumpAndSettle();
          await tester.tap(find.text(name).last);
          await tester.pumpAndSettle();
        }

        await toggle('Levodopa');
        await toggle('Rasagiline');
        expect(find.text('Select at least one medication.'), findsOneWidget);
        await toggle('Levodopa');
        await tester.ensureVisible(find.text('Mark as skipped'));
        await tester.pumpAndSettle();
        await tapLive(tester, find.text('Mark as skipped'));

        expect(singleton.medicationEvents.single['schedule_id'], 'a');
        await settle(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        await waitForSaves(tester);
      });
    }
  });

  testWidgets('deleting a medication asks first', (tester) async {
    addMedication('a', 'Levodopa');
    await openScreen(tester, const MedicationDetailScreen(scheduleId: 'a'));
    await tapLive(tester, find.text('Delete medication'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep medication'));
    await tester.pumpAndSettle();
    expect(singleton.schedule, hasLength(1));

    await tapLive(tester, find.text('Delete medication'));
    await tester.pumpAndSettle();
    await tapLive(tester, find.text('Delete'));
    await tester.pumpAndSettle();
    expect(singleton.schedule, isEmpty);
    expect(find.text('Start page'), findsOneWidget);
  });

  group('layout and access', () {
    void fill() {
      addMedication('a', 'Levodopa', times: '08:00,13:00,18:00');
      addMedication(
        'b',
        'Carbidopa and levodopa extended release capsules 25 mg / 100 mg',
      );
      addSymptom('x', '08:30, 12 February 2026', 'Tremor: left hand', 'Mild');
    }

    const screens = <String, Widget>{
      'Health': ManageScreen(),
      'the symptom form': EditLogScreen(),
      'the symptom history': LogScreen(),
      'the record summary': RecordSummaryScreen(range: TrendRange.year),
      'the medications list': ScheduleScreen(),
      'a medication': MedicationDetailScreen(scheduleId: 'a'),
      'the medication form': EditScheduleScreen(scheduleId: 'a'),
      'the dose history': DoseHistoryScreen(),
    };
    for (final MapEntry(:key, :value) in screens.entries) {
      testWidgets('$key fits a small phone with double-size text', (
        tester,
      ) async {
        fill();
        await pumpScreen(
          tester,
          value,
          size: const Size(320, 640),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
      });

      for (final dark in [false, true]) {
        testWidgets('$key meets the guidelines, dark: $dark', (tester) async {
          final handle = tester.ensureSemantics();
          fill();
          await pumpScreen(tester, value, dark: dark);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        });
      }
    }
  });
}
