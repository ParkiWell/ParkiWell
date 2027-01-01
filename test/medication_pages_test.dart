import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Manage/dose_history_screen.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/record_filter.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/home/dose_sheet.dart';
import 'package:parkiwell/services/dose_changes.dart' show localDoseTime;
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/settings/settings_widgets.dart' show ValueRow;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/date_words.dart' show weekdayNames;
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/when_field.dart' show DayField;
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';
import 'semantics_roles.dart';
import 'stores.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late Singleton store;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'parkiwell_main_tutorial_completed_v1': true,
    });
    store = Singleton()
      ..firstTime = false
      ..page = AppTab.home;
    store.log.clear();
    store.logIDs.clear();
    store.schedule.clear();
    store.scheduleIDs.clear();
    store.medicationEvents.clear();
  });

  final now = DateTime.now();

  /// A time of the day that many days ago, midnight by default. Hours added to
  /// midnight would give another time on a day when the clocks change.
  DateTime ago(int days, [int hour = 0, int millisecond = 0]) =>
      DateTime(now.year, now.month, now.day - days, hour, 0, 0, millisecond);

  void addMedication(
    String id,
    String name, {
    String details = '',
    String days = 'Everyday',
    String times = '00:00',
    DateTime? startsAt,
    DateTime? endsAt,
  }) {
    store.schedule.add(
      MedicationRow.of(
        name: name,
        details: details,
        days: days,
        times: times,
        startsAt: startsAt,
        endsAt: endsAt,
      ),
    );
    store.scheduleIDs.add(id);
  }

  void addDose(String id, String name, DateTime slot, {bool taken = true}) =>
      store.medicationEvents.add({
        'id': 'e${store.medicationEvents.length}',
        'schedule_id': id,
        'medication_name': name,
        'scheduled_at': slot.toUtc().toIso8601String(),
        'taken_at': taken ? slot.toUtc().toIso8601String() : null,
        'status': taken ? 'taken' : 'skipped',
      });

  /// Waits until the recorder accepts the next dose.
  Future<void> settle(WidgetTester tester) async {
    await waitInRealTime(tester, DoseRecorder.defaultSettle);
    await tester.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(402, 2000),
    double textScale = 1,
  }) async {
    await pumpOnPhone(
      tester,
      page is ManageScreen ? Scaffold(body: page) : page,
      size: size,
      textScale: textScale,
    );
    await tester.pumpAndSettle();
  }

  bool isStopped(String id) =>
      MedicationRow(store.schedule[store.scheduleIDs.indexOf(id)]).endsAt !=
      null;

  testWidgets('the list of medications names the dose that was skipped', (
    tester,
  ) async {
    addMedication('a', 'Levodopa', times: '00:00,00:01');
    addDose('a', 'Levodopa', ago(0));
    addDose(
      'a',
      'Levodopa',
      ago(0).add(const Duration(minutes: 1)),
      taken: false,
    );
    addMedication('b', 'Vitamin D', times: '');
    addDose('b', 'Vitamin D', ago(0, 0, 1), taken: false);
    await pump(tester, const ScheduleScreen());
    expect(find.text("Today's 12:01\u00A0AM dose skipped"), findsOneWidget);
    expect(find.text("Today's dose skipped"), findsOneWidget);
  });

  group('the medication pages lead to the reminders', () {
    final service = MedicationReminderService();
    tearDown(() => service.status.value = null);

    for (final (name, page) in [
      ('all of them', const ScheduleScreen() as Widget),
      ('one', const MedicationDetailScreen(scheduleId: 'a')),
    ]) {
      testWidgets('from the page of $name', (tester) async {
        addMedication('a', 'Levodopa');
        await pump(tester, page);
        final row = find.widgetWithText(ValueRow, 'Medication reminders');
        expect(tester.widget<ValueRow>(row).value, 'Off');
        await tester.runAsync(() => service.setRemindersEnabled(true));
        service.status.value = const ReminderStatus(planned: 1);
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        expect(tester.widget<ValueRow>(row).value, 'On');
        await tapAndSettle(tester, row);
        expect(find.byType(RemindersPage), findsOneWidget);
      });
    }

    testWidgets('but not from one that has none', (tester) async {
      addMedication('a', 'Levodopa', endsAt: ago(1));
      addMedication('b', 'Rescue', days: MedicationRow.asNeeded, times: '');
      for (final id in ['a', 'b']) {
        await pump(tester, MedicationDetailScreen(scheduleId: id));
        expect(find.text('Schedule'), findsOneWidget);
        expect(find.text('Medication reminders'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('stopping a medication', () {
    testWidgets('ends its doses and keeps its records', (tester) async {
      addMedication('a', 'Levodopa');
      addDose('a', 'Levodopa', ago(1));
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      expect(find.text('Mark as taken'), findsOneWidget);

      await tapAndSettle(tester, find.text('Stop tracking'));
      expect(find.text('Stop tracking Levodopa?'), findsOneWidget);
      expect(
        find.textContaining('will remain in your history'),
        findsOneWidget,
      );
      await tapAndSettle(tester, find.text('Cancel'));
      expect(isStopped('a'), isFalse);

      await tapAndSettle(tester, find.text('Stop tracking'));
      await tapAndSettle(tester, find.text('Stop tracking').last);
      expect(isStopped('a'), isTrue);
      expect(find.text('Tracking stopped for Levodopa'), findsOneWidget);
      expect(find.text('Tracking stopped today'), findsOneWidget);
      expect(find.text('Mark as taken'), findsNothing);
      expect(find.text('Stop tracking'), findsNothing);
      expect(store.medicationEvents, hasLength(1));

      await tapAndSettle(tester, find.text('Undo'));
      expect(isStopped('a'), isFalse);
      expect(find.text('Mark as taken'), findsOneWidget);
    });

    testWidgets('says that it is still inactive after a failed undo', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      await tapAndSettle(tester, find.text('Stop tracking'));
      await tapAndSettle(tester, find.text('Stop tracking').last);

      FullStore.install(refused: 'mutations');
      await tapAndSettle(tester, find.text('Undo'));
      expect(
        find.text("Couldn't undo. Levodopa is still inactive."),
        findsOneWidget,
      );
      expect(isStopped('a'), isTrue);
    });

    testWidgets('offers no undo once it is in use again', (tester) async {
      addMedication('a', 'Levodopa');
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      await tapAndSettle(tester, find.text('Stop tracking'));
      await tapAndSettle(tester, find.text('Stop tracking').last);
      expect(find.text('Undo'), findsOneWidget);
      await tester.runAsync(() => store.restartMedication('a'));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Tracking stopped for Levodopa'), findsNothing);
    });

    testWidgets('moves it to its own section, and one button resumes it', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      addMedication('b', 'Rasagiline', endsAt: ago(3));
      addMedication('c', 'Pramipexole', endsAt: ago(1));
      await pump(tester, const ScheduleScreen());
      final heading = find.text('Inactive medications');
      double top(Finder finder) => tester.getTopLeft(finder).dy;
      expect(top(find.text('Levodopa')), lessThan(top(heading)));
      expect(top(heading), lessThan(top(find.text('Pramipexole'))));
      // The one that was stopped last comes first.
      expect(
        top(find.text('Pramipexole')),
        lessThan(top(find.text('Rasagiline'))),
      );
      expect(find.text('Tracking stopped yesterday'), findsOneWidget);

      await tapAndSettle(tester, find.text('Resume tracking').last);
      expect(isStopped('b'), isFalse);
      expect(isStopped('c'), isTrue);
      expect(find.text('Tracking resumed for Rasagiline'), findsOneWidget);
      expect(top(find.text('Rasagiline').first), lessThan(top(heading)));
    });

    testWidgets('is offered before deleting, and deleting says what goes', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      expect(
        tester.getTopLeft(find.text('Stop tracking')).dy,
        lessThan(tester.getTopLeft(find.text('Delete medication')).dy),
      );
      await tapAndSettle(tester, find.text('Delete medication'));
      expect(find.textContaining('permanently deleted'), findsOneWidget);
      expect(find.textContaining('stop tracking the medication'), findsOne);
      expect(
        tester.getTopLeft(find.text('Keep medication')).dy,
        lessThan(tester.getTopLeft(find.text('Delete')).dy),
      );
      await tapAndSettle(tester, find.text('Keep medication'));
      expect(store.schedule, hasLength(1));
    });

    testWidgets('leaves its records open to correction', (tester) async {
      addMedication('a', 'Levodopa', endsAt: ago(1));
      addDose('a', 'Levodopa', ago(2));
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      await tapAndSettle(tester, find.text('Taken at 12:00\u00A0AM'));
      await tapAndSettle(tester, find.text('Mark as skipped'));
      expect(store.medicationEvents.single['status'], 'skipped');
      await settle(tester);

      // The day it was stopped long after its last dose has no empty chart.
      expect(find.text('Last 7 days'), findsOneWidget);
      store.medicationEvents.clear();
      addDose('a', 'Levodopa', ago(40));
      store.schedule[0] = MedicationRow.of(
        name: 'Levodopa',
        details: '',
        days: 'Everyday',
        times: '00:00',
        endsAt: ago(39),
      );
      await tester.pumpWidget(const SizedBox());
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      expect(find.text('Last 7 days'), findsNothing);
      expect(find.text('Recent doses'), findsOneWidget);
    });
  });

  testWidgets('two medications with one name are mentioned on their page', (
    tester,
  ) async {
    addMedication('a', 'Levodopa');
    addMedication('b', 'Levodopa', times: '00:10');
    addMedication('c', 'Rasagiline');
    await pump(tester, const ScheduleScreen());
    expect(
      find.text(
        'Levodopa is listed more than once. Check that each schedule is '
        'right.',
      ),
      findsOneWidget,
    );
    await tester.runAsync(() => store.stopMedication('b'));
    await tester.pumpAndSettle();
    expect(find.textContaining('more than once'), findsNothing);
  });

  group('the dose history', () {
    String month(int back) {
      final first = DateTime(now.year, now.month - back);
      return '${logMonthNames[first.month - 1]} ${first.year}';
    }

    DateTime inMonth(int back, int day) =>
        DateTime(now.year, now.month - back, day);

    bool canTap(WidgetTester tester, String tooltip) =>
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip(tooltip),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed !=
        null;

    group('of a day whose doses are still to come', () {
      final today = DateTime(2026, 12, 23, 10);

      Future<void> openDay(WidgetTester tester, {String? scheduleId}) => pump(
        tester,
        DoseHistoryScreen(
          scheduleId: scheduleId,
          day: today,
          readClock: () => today,
        ),
      );

      setUp(() => addDose('a', 'Levodopa', DateTime(2026, 12, 22, 20)));

      for (final (name, times) in [('a set time', '20:00'), ('no time', '')]) {
        for (final medication in [null, 'a']) {
          testWidgets('denies no dose with $name, medication: $medication', (
            tester,
          ) async {
            addMedication('a', 'Levodopa', times: times);
            await openDay(tester, scheduleId: medication);
            expect(find.text('No doses recorded yet'), findsOneWidget);
            expect(find.textContaining('No doses on'), findsNothing);
            expect(find.text('No matching doses'), findsNothing);
          });
        }
      }

      testWidgets('says so when there is none', (tester) async {
        addMedication('a', 'Levodopa', times: '20:00', days: 'Every Tuesday');
        await openDay(tester);
        expect(find.text('No doses on December 23'), findsOneWidget);
      });
    });

    testWidgets('says under the count where the records begin', (tester) async {
      addMedication('a', 'Levodopa', times: '08:00');
      for (final day in [20, 21]) {
        addDose('a', 'Levodopa', DateTime(2026, 12, day, 8));
      }
      await pump(
        tester,
        DoseHistoryScreen(readClock: () => DateTime(2026, 12, 21, 10)),
      );
      final begin = tester.getRect(
        find.text('Your dose records begin on December 20.'),
      );
      expect(tester.getRect(find.text('2 taken')).bottom, lessThan(begin.top));
      expect(begin.bottom, lessThan(tester.getRect(find.text('Today')).top));
    });

    testWidgets('of a deleted medication offers no other one to record', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      addDose('gone', 'Amantadine', ago(1));
      await pump(tester, const DoseHistoryScreen(scheduleId: 'gone'));
      expect(find.text('Record a dose'), findsNothing);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Record a dose'), findsOneWidget);
    });

    testWidgets('goes back month by month to the first record', (tester) async {
      addMedication('a', 'Levodopa', times: '');
      addDose('a', 'Levodopa', inMonth(2, 5));
      addDose('a', 'Levodopa', inMonth(1, 7));
      addDose('a', 'Levodopa', inMonth(1, 8), taken: false);
      await pump(tester, const DoseHistoryScreen());
      expect(find.text(month(0)), findsOneWidget);
      expect(canTap(tester, 'Later month'), isFalse);

      await tester.tap(find.byTooltip('Earlier month'));
      await tester.pumpAndSettle();
      expect(find.text(month(1)), findsOneWidget);
      expect(find.byType(DoseHistoryRow), findsAtLeastNWidgets(2));
      expect(canTap(tester, 'Later month'), isTrue);

      // The end of the month leads on as well.
      final end = find.widgetWithText(ModernButton, 'Earlier month');
      await tester.scrollUntilVisible(end, 400);
      await tester.pumpAndSettle();
      await tester.tap(end);
      await tester.pumpAndSettle();
      expect(find.text(month(2)), findsOneWidget);
      expect(canTap(tester, 'Earlier month'), isFalse);
      expect(end, findsNothing);

      await tester.tap(find.byTooltip('Later month'));
      await tester.pumpAndSettle();
      expect(find.text(month(1)), findsOneWidget);
    });

    testWidgets('opens any month from its title', (tester) async {
      addMedication('a', 'Levodopa');
      addDose('a', 'Levodopa', inMonth(14, 5));
      await pump(tester, const DoseHistoryScreen());
      await tester.tap(find.text(month(0)));
      await tester.pumpAndSettle();
      expect(find.text('Choose a month'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(month(14)),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text(month(14)));
      await tester.pumpAndSettle();
      expect(find.text('Choose a month'), findsNothing);
      expect(find.text(month(14)), findsOneWidget);
      expect(canTap(tester, 'Earlier month'), isFalse);
    });

    testWidgets('shows which filter is active and keeps it between months', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '');
      addMedication('b', 'Rasagiline', times: '');
      for (final day in [3, 4]) {
        addDose('a', 'Levodopa', inMonth(1, day));
        addDose('b', 'Rasagiline', inMonth(1, day));
      }
      await pump(tester, const DoseHistoryScreen(scheduleId: 'a'));
      List<bool> active() => [
        for (final field in tester.widgetList<FilterField>(
          find.byType(FilterField),
        ))
          field.isActive,
      ];
      expect(active(), [true, false]);
      await tester.tap(find.byTooltip('Earlier month'));
      await tester.pumpAndSettle();
      expect(active(), [true, false]);
      expect(find.text('Rasagiline'), findsNothing);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(active(), [false, false]);
      expect(find.text('Rasagiline'), findsWidgets);
    });

    testWidgets('names an unscheduled dose', (tester) async {
      addMedication('a', 'Levodopa');
      addDose('a', 'Levodopa', inMonth(1, 6));
      final extra = inMonth(
        1,
        6,
      ).add(const Duration(hours: 5, milliseconds: 1));
      addDose('a', 'Levodopa', extra);
      await pump(tester, const DoseHistoryScreen());
      await tester.tap(find.byTooltip('Earlier month'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Unscheduled dose'), 400);
      expect(find.text('Unscheduled dose'), findsOneWidget);
    });

    testWidgets('lists a day in the order of the doses', (tester) async {
      addMedication('a', 'Levodopa', times: '17:00');
      addMedication('v', 'Vitamin D', times: '');
      final day = inMonth(1, 6);
      addDose('a', 'Levodopa', day.add(const Duration(hours: 17)));
      addDose(
        'v',
        'Vitamin D',
        day.add(const Duration(hours: 8, milliseconds: 1)),
      );
      await pump(tester, const DoseHistoryScreen());
      await tester.tap(find.byTooltip('Earlier month'));
      await tester.pumpAndSettle();
      final row = find.text('Taken at 8:00\u00A0AM');
      await tester.scrollUntilVisible(row, 400);
      expect(
        tester.getTopLeft(row).dy,
        lessThan(tester.getTopLeft(find.text('Taken at 5:00\u00A0PM')).dy),
      );
    });

    testWidgets('counts by state, and an unrecorded dose is no dose', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '08:00', startsAt: inMonth(1, 1));
      for (final day in [3, 4]) {
        addDose('a', 'Levodopa', inMonth(1, day).add(const Duration(hours: 8)));
      }
      addDose(
        'a',
        'Levodopa',
        inMonth(1, 5).add(const Duration(hours: 8)),
        taken: false,
      );
      await pump(tester, const DoseHistoryScreen());
      await tester.tap(find.byTooltip('Earlier month'));
      await tester.pumpAndSettle();
      final days = DateUtils.getDaysInMonth(
        inMonth(1, 1).year,
        inMonth(1, 1).month,
      );
      expect(
        find.bySemanticsLabel('2 taken, 1 skipped, ${days - 3} not recorded'),
        findsOneWidget,
      );

      Future<void> filter(String status) async {
        await tester.tap(find.bySemanticsLabel(RegExp('^Dose status')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(status).last);
        await tester.pumpAndSettle();
      }

      await filter('Taken');
      expect(find.bySemanticsLabel('2 taken doses'), findsOneWidget);
      await filter('Not recorded');
      expect(find.text('${days - 3} not recorded'), findsOneWidget);
      await filter('Skipped');
      expect(find.bySemanticsLabel('1 skipped dose'), findsOneWidget);
      // The scheduled time tells which one was skipped.
      expect(find.text('Scheduled for 8:00\u00A0AM'), findsOneWidget);
      expect(find.text('Skipped'), findsWidgets);
    });

    testWidgets('names the second dose of one local time after a flight', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '12:00');
      final noon = ago(1, 12);
      addDose('a', 'Levodopa', noon);
      addDose('a', 'Levodopa', noon.subtract(const Duration(hours: 17)));
      store.medicationEvents.last['scheduled_local'] = localDoseTime(noon);
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      await tester.scrollUntilVisible(find.byType(DoseHistoryRow).last, 400);
      // The dose of today is above the earlier ones.
      Finder earlier(String text) => find.descendant(
        of: find.byType(DoseHistoryRow),
        matching: find.text(text),
      );
      expect(earlier('Taken at 12:00\u00A0PM'), findsNWidgets(2));
      expect(earlier('Scheduled for 12:00\u00A0PM'), findsOneWidget);
      // Both were scheduled, each in its own time zone.
      expect(earlier('Unscheduled dose'), findsNothing);
    });
  });

  group('a medication that was added after its time of today', () {
    // Midnight is over at any time of a test run.
    void add({String days = 'Everyday'}) =>
        addMedication('v', 'Vitamin D', days: days, startsAt: now);

    testWidgets('names its next dose and denies none', (tester) async {
      add();
      for (final page in [
        const MedicationDetailScreen(scheduleId: 'v'),
        const ManageScreen(),
        const ScheduleScreen(),
      ]) {
        await pump(tester, page);
        expect(
          find.text('Next dose tomorrow at 12:00\u00A0AM'),
          findsOneWidget,
          reason: '$page',
        );
        expect(find.textContaining('No doses scheduled'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('and was used before has a next dose', (tester) async {
      // It was stopped three days ago and resumed now.
      store.schedule.add(
        MedicationRow.of(
          name: 'Vitamin D',
          details: '',
          days: 'Everyday',
          times: '00:00',
          startsAt: ago(30),
          earlier: [
            (until: ago(3), days: 'Everyday', times: '00:00'),
            (until: now, days: '', times: ''),
          ],
        ),
      );
      store.scheduleIDs.add('v');
      for (final page in [
        const MedicationDetailScreen(scheduleId: 'v'),
        const ManageScreen(),
        const ScheduleScreen(),
      ]) {
        await pump(tester, page);
        expect(find.textContaining('Next dose tomorrow'), findsOneWidget);
        expect(find.textContaining('No doses scheduled'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('names the weekday of its next dose', (tester) async {
      final next = DateTime(now.year, now.month, now.day + 2);
      add(
        days:
            'Every ${weekdayNames[now.weekday - 1]}, '
            '${weekdayNames[next.weekday - 1]}',
      );
      await pump(tester, const MedicationDetailScreen(scheduleId: 'v'));
      expect(
        find.text(
          'Next dose on ${weekdayNames[next.weekday - 1]} at 12:00\u00A0AM',
        ),
        findsOneWidget,
      );
    });

    testWidgets('has no dose today on another day of the week', (tester) async {
      final next = DateTime(now.year, now.month, now.day + 2);
      add(days: 'Every ${weekdayNames[next.weekday - 1]}');
      await pump(tester, const MedicationDetailScreen(scheduleId: 'v'));
      expect(find.text('No doses scheduled today'), findsOneWidget);
      expect(find.textContaining('Next dose on'), findsOneWidget);
    });

    testWidgets('can have a scheduled dose of yesterday', (tester) async {
      add();
      await pump(tester, const MedicationDetailScreen(scheduleId: 'v'));
      await tester.runAsync(
        () => store.recordDose(
          'v',
          mark: DoseMark.taken,
          slot: ago(1),
          takenAt: ago(1),
          now: now,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Scheduled for 12:00\u00A0AM'), findsOneWidget);
      expect(find.textContaining('Unscheduled'), findsNothing);
    });
  });

  testWidgets('a medication that is taken as needed says when it was taken', (
    tester,
  ) async {
    addMedication('r', 'Rescue', days: MedicationRow.asNeeded, times: '');
    addMedication('n', 'Never', days: MedicationRow.asNeeded, times: '');
    addDose('r', 'Rescue', ago(1, 21, 1));
    addDose('r', 'Rescue', ago(1, 9, 1));
    await pump(tester, const ScheduleScreen());
    expect(find.text('As needed'), findsNWidgets(2));
    expect(find.text('Last taken yesterday at 9:00\u00A0PM'), findsOneWidget);
    expect(find.textContaining('Last taken'), findsOneWidget);
    expect(find.textContaining('upcoming'), findsNothing);
    expect(find.text('Mark as taken'), findsNothing);
  });

  group('a dose without a set time of an earlier day', () {
    /// The day that the newest record belongs to.
    DateTime recordedDay() => DateUtils.dateOnly(
      DateTime.parse(
        store.medicationEvents.last['scheduled_at'] as String,
      ).toLocal(),
    );

    /// Opens the history of a medication that has one record, three days ago,
    /// at the month of the day [back] days ago.
    Future<void> openHistory(
      WidgetTester tester, {
      int back = 2,
      bool taken = true,
    }) async {
      addMedication('v', 'Vitamin D', times: '', startsAt: ago(3));
      final nine = ago(3, 9, 1);
      addDose('v', 'Vitamin D', nine, taken: taken);
      await pump(tester, const DoseHistoryScreen(scheduleId: 'v'));
      if (ago(back).month != now.month) {
        await tester.tap(find.byTooltip('Earlier month'));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('is marked as taken on that day', (tester) async {
      await openHistory(tester);
      await tapAndSettle(tester, find.text('Not recorded').last);
      expect(find.textContaining('Any time today'), findsNothing);
      expect(
        find.textContaining(RegExp('^Any time (yesterday|on )')),
        findsOneWidget,
      );
      // The first button leads to the time, because it was not taken just now.
      await tapAndSettle(tester, find.text('Mark as taken'));
      expect(store.medicationEvents, hasLength(1));
      await tapAndSettle(tester, find.text('Mark as taken'));
      expect(store.medicationEvents.last['status'], 'taken');
      expect(recordedDay(), ago(2));
      expect(store.doses.all.last.record.takenAt!.day, ago(2).day);
    });

    testWidgets('is marked as skipped on that day', (tester) async {
      await openHistory(tester);
      await tapAndSettle(tester, find.text('Not recorded').last);
      await tapAndSettle(tester, find.text('Mark as skipped'));
      expect(store.medicationEvents.last['status'], 'skipped');
      expect(recordedDay(), ago(2));
    });

    testWidgets('stays on that day when a skipped one becomes taken', (
      tester,
    ) async {
      await openHistory(tester, back: 3, taken: false);
      await tapAndSettle(tester, find.text('Skipped').last);
      await tapAndSettle(tester, find.text('Mark as taken'));
      // The form asks for the time only.
      expect(find.byType(DayField), findsNothing);
      await tapAndSettle(tester, find.text('Mark as taken'));
      expect(store.medicationEvents.single['status'], 'taken');
      expect(recordedDay(), ago(3));
    });

    testWidgets('that was taken after midnight stays between the two days', (
      tester,
    ) async {
      await openHistory(tester);
      await tester.runAsync(
        () => store.recordDose(
          'v',
          mark: DoseMark.taken,
          now: now,
          day: ago(2),
          takenAt: ago(1).add(const Duration(minutes: 5)),
        ),
      );
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.textContaining('12:05\u00A0AM').last);
      await tapAndSettle(tester, find.text('Edit time taken'));
      final days = tester.widget<DayField>(find.byType(DayField));
      expect((days.first, days.last!.day), (ago(2), ago(1).day));
    });
  });

  // Long names of medications that people with Parkinson's take.
  const names = [
    'Carbidopa-Levodopa-Entacapone',
    'Carbidopa/levodopa/entacapone extended-release',
    'Dihydroergocryptine',
    'Apomorphine hydrochloride',
    'Trihexyphenidyl hydrochloride',
    'Levodopa-Benserazide',
    'Rotigotine transdermal patch',
    'Ropinirole extended release',
    'Amantadine hydrochloride',
    'Istradefylline',
    'Foslevodopa-Foscarbidopa',
  ];

  for (final scale in [1.0, 1.2, 1.35, 1.6, 2.0, 2.4, 2.76, 3.12]) {
    testWidgets('no word breaks on a small phone at $scale', (tester) async {
      Future<void> check(String place) async {
        final position = tester
            .stateList<ScrollableState>(find.byType(Scrollable))
            .where((state) => state.position.axis == Axis.vertical)
            .first
            .position;
        for (var i = 0; ; i++) {
          expect(splitWords(tester), isEmpty, reason: '$place, view $i');
          expect(tester.takeException(), isNull, reason: place);
          if (position.extentAfter < 1 || i > 60) break;
          position.jumpTo(
            (position.pixels + 400).clamp(0, position.maxScrollExtent),
          );
          await tester.pump();
        }
      }

      for (final (index, name) in names.indexed) {
        addMedication(
          'm$index',
          name,
          details: '25/100 mg, 1 tablet with food',
          times: index.isEven ? '00:00,23:59' : '',
          endsAt: index > 7 ? ago(2) : null,
        );
        addDose('m$index', name, ago(2), taken: index.isOdd);
      }
      store.log.add([formatLogTimestamp(ago(1)), 'Tremor: Left hand', 'Mild']);
      store.logIDs.add('s');

      for (final (place, page) in <(String, Widget)>[
        ('Health', const ManageScreen()),
        ('the medications', const ScheduleScreen()),
        ('the dose history', const DoseHistoryScreen()),
        ('the symptom history', const LogScreen()),
        ('the medication form', const EditScheduleScreen(scheduleId: 'm0')),
        ('the symptom form', const EditLogScreen()),
        for (var i = 0; i < names.length; i += 3)
          (names[i], MedicationDetailScreen(scheduleId: 'm$i')),
      ]) {
        await pump(tester, page, size: smallPhone, textScale: scale);
        await check(place);
        if (page is ManageScreen) {
          await tester.tap(find.text('Symptoms'));
          await tester.pumpAndSettle();
          await check('the symptoms');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('no word breaks in the sheet of a dose', (tester) async {
    for (final scale in [1.0, 1.35, 2.0, 3.12]) {
      for (final name in names) {
        await pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDoseSheet(context, [
                  PlannedDose(scheduleId: 'a', name: name, slot: ago(0)),
                ], now: now),
                child: const Text('Go'),
              ),
            ),
          ),
          size: smallPhone,
          textScale: scale,
        );
        await tester.tap(find.text('Go'));
        await tester.pumpAndSettle();
        expect(splitWords(tester), isEmpty, reason: '$name at $scale');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the sheet of an earlier dose names its day at any text size', (
    tester,
  ) async {
    for (final (slot, day) in [
      (DateTime(2026, 12, 22, 8), 'on Tue, Dec 22'),
      (DateTime(2026, 12, 29, 8), 'yesterday'),
    ]) {
      for (final scale in [1.0, 2.0]) {
        await pump(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDoseSheet(context, [
                  PlannedDose(scheduleId: 'a', name: 'Levodopa', slot: slot),
                ], now: DateTime(2026, 12, 30, 9)),
                child: const Text('Go'),
              ),
            ),
          ),
          textScale: scale,
        );
        await tester.tap(find.text('Go'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('8:00\u00A0AM $day'),
          findsOneWidget,
          reason: '$scale',
        );
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('each button that records a dose names it', (tester) async {
    final handle = tester.ensureSemantics();
    addMedication('a', 'Levodopa', times: '00:00');
    addMedication('b', 'Rasagiline', times: '');
    for (final page in [const ManageScreen(), const ScheduleScreen()]) {
      await pump(tester, page);
      for (final label in [
        // The card of Health asks about one dose and names it in its title.
        if (page is ScheduleScreen) 'Mark Levodopa, 12:00\u00A0AM, as taken',
        'Mark Rasagiline, any time today, as taken',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: '$page');
      }
      await tester.pumpWidget(const SizedBox());
    }
    handle.dispose();
  });

  testWidgets('everything that can be tapped has a role and a name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    addMedication('a', 'Levodopa', times: '00:00,23:59');
    addMedication('b', 'Rasagiline', times: '');
    addMedication('c', 'Pramipexole', endsAt: ago(1));
    addDose('a', 'Levodopa', ago(1));
    addDose('a', 'Levodopa', ago(2), taken: false);
    addDose('c', 'Pramipexole', ago(2));
    store.log.add([formatLogTimestamp(ago(1)), 'Tremor: Left hand', 'Mild']);
    store.logIDs.add('s');

    for (final (place, page, headings) in <(String, Widget, List<String>)>[
      ('Health', const ManageScreen(), ["Today's medications"]),
      (
        'the medications',
        const ScheduleScreen(),
        ['Doses to record', 'Inactive medications'],
      ),
      (
        'a medication',
        const MedicationDetailScreen(scheduleId: 'a'),
        ['Levodopa', 'Schedule', 'Last 7 days', 'Recent doses'],
      ),
      (
        'an inactive one',
        const MedicationDetailScreen(scheduleId: 'c'),
        ['Pramipexole', 'Schedule'],
      ),
      ('the dose history', const DoseHistoryScreen(), const []),
      ('the symptom history', const LogScreen(), const []),
      ('the medication form', const EditScheduleScreen(), ['Schedule']),
      (
        'the symptom form',
        const EditLogScreen(initialSymptom: 'Tremor'),
        [
          'Which symptoms did you experience?',
          'How severe was it?',
          'Date and time',
        ],
      ),
    ]) {
      await pump(tester, page);
      expect(tapsWithoutRole(tester), isEmpty, reason: place);
      for (final heading in headings) {
        expect(
          tester.getSemantics(find.text(heading).first),
          isSemantics(isHeader: true),
          reason: '$heading in $place',
        );
      }
      if (page is ManageScreen) {
        await tester.tap(find.text('Symptoms'));
        await tester.pumpAndSettle();
        expect(tapsWithoutRole(tester), isEmpty, reason: 'the symptoms');
      }
      await tester.pumpWidget(const SizedBox());
    }
    handle.dispose();
  });
}
