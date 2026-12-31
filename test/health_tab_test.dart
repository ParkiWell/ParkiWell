import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Manage/dose_history_screen.dart';
import 'package:parkiwell/Manage/dose_list.dart';
import 'package:parkiwell/Manage/dose_mark.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/symptom_moment.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/home/dose_sheet.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late Singleton store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'parkiwell_main_tutorial_completed_v1': true,
    });
    await CareFocusStore.shared.clear();
    MedicationReminderService().status.value = null;
    store = Singleton()
      ..firstTime = false
      ..page = AppTab.home;
    store.takeView(AppTab.health);
    store.log.clear();
    store.logIDs.clear();
    store.schedule.clear();
    store.scheduleIDs.clear();
    store.medicationEvents.clear();
  });

  void addMedication(String id, String name, {String times = ''}) {
    store.schedule.add(
      MedicationRow.of(name: name, details: '', days: 'Everyday', times: times),
    );
    store.scheduleIDs.add(id);
  }

  void addDose(String id, String name, DateTime slot, String status) =>
      store.medicationEvents.add({
        'id': 'e${store.medicationEvents.length}',
        'schedule_id': id,
        'medication_name': name,
        'scheduled_at': slot.toUtc().toIso8601String(),
        'taken_at': status == 'taken' ? slot.toUtc().toIso8601String() : null,
        'status': status,
      });

  void addSymptom(DateTime at, String text) {
    store.log.add([formatLogTimestamp(at), text, 'Mild']);
    store.logIDs.add('s${store.logIDs.length}');
  }

  final symptoms = find.text('Log symptoms');
  final take = find.widgetWithText(ModernButton, 'Mark as taken');

  Future<void> pumpHealth(
    WidgetTester tester, {
    Size size = const Size(402, 1600),
  }) async {
    await pumpOnPhone(tester, const Scaffold(body: ManageScreen()), size: size);
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, String view) async {
    await tester.tap(find.text(view));
    await tester.pumpAndSettle();
  }

  group('the two views', () {
    testWidgets('Health opens on the main priority', (tester) async {
      await tester.runAsync(
        () => CareFocusStore.shared.save({
          CareFocus.movement,
          CareFocus.symptoms,
        }, first: CareFocus.symptoms),
      );
      await pumpHealth(tester);
      expect(symptoms, findsOneWidget);

      await show(tester, 'Medications');
      expect(symptoms, findsNothing);

      // The choice of the person holds after that.
      await tester.runAsync(
        () => CareFocusStore.shared.save({
          CareFocus.symptoms,
        }, first: CareFocus.symptoms),
      );
      await tester.pumpAndSettle();
      expect(symptoms, findsNothing);
      expect(find.text('No medications yet'), findsOneWidget);
    });

    testWidgets('Health opens on the medications for everyone else', (
      tester,
    ) async {
      await pumpHealth(tester);
      expect(find.text('No medications yet'), findsOneWidget);
      expect(symptoms, findsNothing);
    });

    testWidgets('a link opens the view that it names, and the view stays', (
      tester,
    ) async {
      final inHealth = find.descendant(
        of: find.byType(ManageScreen),
        matching: symptoms,
      );
      await pumpOnPhone(tester, const Navbar());
      await tester.pump(const Duration(seconds: 1));
      store.openView(TabView.symptoms);
      await tester.pumpAndSettle();
      expect(inHealth, findsOneWidget);

      store.setPage(AppTab.home);
      await tester.pumpAndSettle();
      store.setPage(AppTab.health);
      await tester.pumpAndSettle();
      expect(inHealth, findsOneWidget);

      store.openView(TabView.medications);
      await tester.pumpAndSettle();
      expect(inHealth, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the second tap of a tremor does not reach the other view', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      await pumpHealth(tester);
      await tester.tap(find.text('Symptoms'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('1 dose to record'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(symptoms, findsOneWidget);
    });
  });

  group('a dose that waits', () {
    testWidgets('is one row above the symptoms, which leads to it', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      addMedication('b', 'Rasagiline', times: '00:00');
      await pumpHealth(tester);
      await show(tester, 'Symptoms');
      expect(
        tester.getTopLeft(find.text('2 doses to record')).dy,
        lessThan(tester.getTopLeft(symptoms).dy),
      );
      expect(find.textContaining('Rasagiline'), findsOneWidget);
      expect(take, findsNothing);

      await tester.tap(find.text('2 doses to record'));
      await tester.pumpAndSettle();
      expect(take, findsWidgets);
    });

    testWidgets('has no row when every dose has a record', (tester) async {
      final now = DateTime.now();
      addMedication('a', 'Levodopa', times: '00:00');
      addDose('a', 'Levodopa', DateTime(now.year, now.month, now.day), 'taken');
      await pumpHealth(tester);
      await show(tester, 'Symptoms');
      expect(find.textContaining('to record'), findsNothing);
    });

    testWidgets('is in the first view of a small phone at the largest text', (
      tester,
    ) async {
      addMedication('a', 'Carbidopa-Levodopa', times: '00:00');
      Finder inHealth(String text) => find.descendant(
        of: find.byType(ManageScreen),
        matching: find.text(text),
      );
      for (final size in [smallPhone, const Size(375, 667)]) {
        await pumpOnPhone(
          tester,
          const Navbar(),
          size: size,
          textScale: largestText,
        );
        store.openView(TabView.medications);
        await tester.pumpAndSettle();
        expect(
          inHealth('Mark as taken').first.hitTestable(),
          findsOneWidget,
          reason: '$size',
        );

        store.openView(TabView.symptoms);
        await tester.pumpAndSettle();
        expect(
          inHealth('Tremor').hitTestable(),
          findsOneWidget,
          reason: '$size',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('the state of a dose', () {
    final now = DateTime.now();
    PlannedDose dose({
      String id = 'a',
      Duration? after,
      String? status,
      DateTime? takenAt,
      bool isUnscheduled = false,
      String details = '',
    }) {
      final slot = after == null ? null : now.add(after);
      return PlannedDose(
        scheduleId: id,
        name: 'Levodopa',
        details: details,
        slot: slot,
        isUnscheduled: isUnscheduled,
        record: status == null
            ? null
            : DoseRecord(
                scheduledAt: slot ?? takenAt!,
                taken: status == 'taken',
                takenAt: takenAt ?? slot,
              ),
      );
    }

    Future<void> pumpList(
      WidgetTester tester,
      List<PlannedDose> doses, {
      ValueChanged<PlannedDose>? onTaken,
      ValueChanged<PlannedDose>? onOpen,
      double textScale = 1,
    }) => pumpOnPhone(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: DoseList(
            doses: doses,
            onTaken: onTaken ?? (_) {},
            onOpen: onOpen ?? (_) {},
          ),
        ),
      ),
      size: const Size(402, 1400),
      textScale: textScale,
    );

    testWidgets('large text keeps a strength that tells two doses apart', (
      tester,
    ) async {
      final small = dose(
        id: 'a',
        after: const Duration(hours: 6),
        details: '25-100 mg',
      );
      final large = dose(
        id: 'b',
        after: const Duration(hours: 6),
        details: '50-200 mg',
      );
      await pumpList(tester, [small], textScale: 2);
      expect(find.text('25-100 mg'), findsNothing);
      await pumpList(tester, [small, large], textScale: 2);
      expect(find.text('25-100 mg'), findsOneWidget);
      expect(find.text('50-200 mg'), findsOneWidget);
    });

    testWidgets('one tap records a dose that is due, and not one of later', (
      tester,
    ) async {
      final taken = <PlannedDose>[];
      final opened = <PlannedDose>[];
      final due = dose(id: 'due', after: const Duration(minutes: 20));
      final later = dose(id: 'later', after: const Duration(hours: 6));
      await pumpList(
        tester,
        [due, later],
        onTaken: taken.add,
        onOpen: opened.add,
      );
      expect(take, findsOneWidget);
      await tester.tap(take);
      expect(taken, [due]);

      // Any place of the row of a later dose leads to the question.
      await tester.tap(find.byType(DosePhaseMark).last);
      await tester.tap(find.text('Levodopa').last);
      expect(taken, [due]);
      expect(opened, [later, later]);
    });

    testWidgets('a tap just above "Mark as taken" opens nothing', (
      tester,
    ) async {
      final pressed = <PlannedDose>[];
      await pumpList(
        tester,
        [dose(after: const Duration(minutes: 20))],
        onTaken: pressed.add,
        onOpen: pressed.add,
      );
      final button = tester.getRect(take);
      for (final above in [2.0, 7.0]) {
        await tester.tapAt(button.topCenter - Offset(0, above));
      }
      expect(pressed, isEmpty);
      await tester.tapAt(button.topCenter - const Offset(0, 10));
      expect(pressed, hasLength(1));
    });

    testWidgets('has words of its own, and a shape', (tester) async {
      final noon = DateTime(now.year, now.month, now.day, 12);
      await pumpList(tester, [
        dose(id: 'a', after: const Duration(hours: -5)),
        dose(id: 'b', after: const Duration(hours: 6)),
        dose(id: 'c', after: const Duration(hours: -5), status: 'taken'),
        dose(id: 'c', status: 'taken', takenAt: noon, isUnscheduled: true),
        dose(id: 'd', after: const Duration(hours: -5), status: 'skipped'),
      ]);
      expect(find.textContaining('Not recorded'), findsOneWidget);
      expect(find.textContaining('Scheduled'), findsOneWidget);
      expect(find.textContaining('Skipped'), findsOneWidget);
      expect(find.textContaining('Taken at'), findsNWidgets(2));
      expect(find.textContaining('Unscheduled dose'), findsOneWidget);
      expect(find.textContaining(RegExp('missed|not taken')), findsNothing);
      expect(
        [
          for (final mark in tester.widgetList<DosePhaseMark>(
            find.byType(DosePhaseMark),
          ))
            mark.phase,
        ],
        [
          DosePhase.overdue,
          DosePhase.later,
          DosePhase.taken,
          DosePhase.taken,
          DosePhase.skipped,
        ],
      );
    });

    testWidgets('reads as one button with its options', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpList(tester, [dose(after: const Duration(hours: 6))]);
      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^Levodopa, '))),
        isSemantics(
          isButton: true,
          hasTapAction: true,
          hint: 'Opens the options for this dose',
        ),
      );
      handle.dispose();
    });

    testWidgets('a later dose is named before it can be marked as taken', (
      tester,
    ) async {
      final morning = DateTime(2026, 12, 23, 8);
      for (final (size, scale) in [
        (usualPhone, 1.0),
        (smallPhone, largestText),
        (const Size(375, 667), largestText),
      ]) {
        await pumpOnPhone(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDoseSheet(context, [
                  PlannedDose(
                    scheduleId: 'a',
                    name: 'Carbidopa-Levodopa',
                    details: '25/100 mg, 1 tablet with food',
                    slot: DateTime(2026, 12, 23, 14),
                  ),
                ], now: morning),
                child: const Text('Open'),
              ),
            ),
          ),
          size: size,
          textScale: scale,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final named = tester.getRect(
          find.text(
            "This is your 2:00\u00A0PM dose. It's coming up in about 6 hours.",
          ),
        );
        final strength = find.text('25/100 mg, 1 tablet with food');
        expect(tester.getRect(strength).bottom, lessThanOrEqualTo(named.top));
        expect(
          named.bottom,
          lessThan(tester.getRect(take).top),
          reason: '$size',
        );
        // With the largest text the answers follow further down.
        if (scale == 1) {
          expect(tester.getRect(take).bottom, lessThanOrEqualTo(size.height));
        }
        await tester.ensureVisible(take);
        await tester.pumpAndSettle();
        expect(take.hitTestable(), findsOneWidget, reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('says when the device blocks the reminders', (tester) async {
    addMedication('a', 'Levodopa');
    final reminders = MedicationReminderService();
    await pumpHealth(tester);
    expect(find.text('Off'), findsOneWidget);

    await tester.runAsync(() => reminders.setRemindersEnabled(true));
    reminders.status.value = const ReminderStatus(planned: 3);
    await waitUntil(tester, () => find.text('On').evaluate().isNotEmpty);
    expect(find.text('Notifications are turned off'), findsNothing);

    reminders.status.value = const ReminderStatus(planned: 3, isBlocked: true);
    await waitUntil(
      tester,
      () => find.text('Notifications off').evaluate().isNotEmpty,
    );
    expect(find.text('Notifications are turned off'), findsOneWidget);
    expect(find.text('Open device settings'), findsOneWidget);
  });

  testWidgets('a name that is listed twice is mentioned', (tester) async {
    addMedication('a', 'Levodopa', times: '08:00');
    addMedication('b', 'levodopa ', times: '20:00');
    await pumpHealth(tester);
    expect(
      find.textContaining('Levodopa is listed more than once'),
      findsOneWidget,
    );
  });

  testWidgets('twelve medications stay one short list until asked', (
    tester,
  ) async {
    for (var i = 0; i < 12; i++) {
      addMedication('m$i', 'Medication number $i', times: '00:00,00:30');
    }
    await pumpHealth(tester, size: const Size(402, 4000));
    expect(find.text('0 of 24 doses recorded'), findsOneWidget);
    final marks = find.byType(DosePhaseMark);
    final short = marks.evaluate().length;
    expect(short, lessThan(8));

    await tester.tap(find.text('View all 24 doses'));
    await tester.pumpAndSettle();
    expect(marks.evaluate().length, greaterThan(short));
    expect(find.text('View all 24 doses'), findsNothing);

    // One tap answers for all doses of one time, and says so.
    await tapLive(tester, find.text('Mark all 12 as taken'));
    expect(store.medicationEvents, hasLength(12));
    await waitInRealTime(tester, DoseRecorder.defaultSettle);
    await tester.pumpAndSettle();
  });

  testWidgets('hidden doses of the morning are named above the list', (
    tester,
  ) async {
    addMedication(
      'a',
      'Levodopa',
      times: '00:00,00:01,00:02,00:03,00:04,00:05,00:06',
    );
    final now = DateTime.now();
    for (var i = 0; i < 3; i++) {
      final slot = DateTime(now.year, now.month, now.day, 0, i);
      addDose('a', 'Levodopa', slot, 'taken');
    }
    await pumpHealth(tester, size: const Size(402, 2600));
    expect(find.text('3 of 7 doses recorded'), findsOneWidget);
    final marks = find.byType(DosePhaseMark);
    final hidden = 7 - marks.evaluate().length;
    expect(hidden, greaterThan(0));

    // The row stands where the hidden doses belong.
    final row = find.text('View $hidden earlier doses');
    expect(
      tester.getTopLeft(row).dy,
      lessThan(tester.getTopLeft(marks.first).dy),
    );
    expect(find.text('View all 7 doses'), findsNothing);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(marks, findsNWidgets(7));

    // Large text keeps the room above the open doses.
    await tester.pumpWidget(const SizedBox());
    await pumpOnPhone(
      tester,
      const Scaffold(body: ManageScreen()),
      size: const Size(402, 6000),
      textScale: largestText,
    );
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(find.text('View all 7 doses'), findsOneWidget);
  });

  testWidgets('thousands of records build only what is on screen', (
    tester,
  ) async {
    final now = DateTime.now();
    addMedication('a', 'Levodopa', times: '00:00,00:10,00:20');
    for (var back = 1; back <= 1100; back++) {
      for (var i = 0; i < 3; i++) {
        final day = DateTime(now.year, now.month, now.day - back);
        addDose(
          'a',
          'Levodopa',
          day.add(Duration(minutes: 10 * i)),
          i == 1 ? 'skipped' : 'taken',
        );
        addSymptom(day.add(Duration(hours: 9 + i)), 'Tremor');
      }
    }
    final watch = Stopwatch()..start();
    await pumpHealth(tester, size: usualPhone);
    await show(tester, 'Symptoms');
    // The three doses are of one medication.
    expect(find.text('Levodopa'), findsOneWidget);
    expect(
      find.byType(SymptomMomentCard, skipOffstage: false).evaluate().length,
      inInclusiveRange(1, 5),
    );

    await pumpOnPhone(tester, const DoseHistoryScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Earlier month'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        RegExp(r'^(56|58|60|62) taken, (28|29|30|31) skip'),
      ),
      findsOne,
    );
    expect(
      find.byType(DoseHistoryRow, skipOffstage: false).evaluate().length,
      inInclusiveRange(1, 30),
    );
    await pumpOnPhone(tester, const LogScreen());
    await tester.pumpAndSettle();
    expect(find.text('3300 symptom entries'), findsOneWidget);
    expect(
      find.byType(SymptomMomentCard, skipOffstage: false).evaluate().length,
      inInclusiveRange(1, 30),
    );
    // Far more than it needs, and far less than a screen would take that reads
    // all records again for each row.
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
  });

  testWidgets('the list has every dose that its count names', (tester) async {
    final now = DateTime.now();
    addMedication('a', 'Levodopa', times: '00:00');
    addMedication('b', 'Rasagiline', times: '00:00');
    addMedication('c', 'Amantadine');
    addDose('b', 'Rasagiline', DateTime(now.year, now.month, now.day), 'taken');
    await pumpHealth(tester);
    expect(find.text('1 of 3 doses recorded'), findsOneWidget);
    Finder inList(Finder finder) =>
        find.descendant(of: find.byType(DoseList), matching: finder);
    for (final name in ['Levodopa', 'Rasagiline', 'Amantadine']) {
      expect(inList(find.text(name)), findsOneWidget);
    }
    // The card has the button for the dose that it asks for.
    expect(inList(find.text('Not recorded yet')), findsNWidgets(2));
    expect(inList(find.text('Mark as taken')), findsOneWidget);
    expect(find.text('Mark as taken'), findsNWidgets(2));
  });

  testWidgets('the name in the card opens its medication', (tester) async {
    addMedication('a', 'Levodopa', times: '00:00');
    await pumpHealth(tester);
    await tester.tap(find.text('Levodopa').first);
    await tester.pumpAndSettle();
    expect(find.byType(MedicationDetailScreen), findsOneWidget);
    expect(store.medicationEvents, isEmpty);
  });

  testWidgets('a dose as needed does not complete the day', (tester) async {
    final now = DateTime.now();
    store.schedule.add(['Rescue', '', MedicationRow.asNeeded]);
    store.scheduleIDs.add('r');
    addDose(
      'r',
      'Rescue',
      DateTime(now.year, now.month, now.day, 0, 0, 0, 1),
      'taken',
    );
    await pumpHealth(tester);
    expect(find.text('No doses scheduled today'), findsOneWidget);
    expect(find.textContaining('dose recorded'), findsNothing);
    expect(find.textContaining('are recorded'), findsNothing);
  });

  testWidgets('a day with times from before the medication is not complete', (
    tester,
  ) async {
    final now = DateTime.now();
    // Midnight is over at any time of a test run, and it was before the start.
    store.schedule.add(
      MedicationRow.of(
        name: 'Levodopa',
        details: '',
        days: 'Everyday',
        times: '00:00',
        startsAt: now,
      ),
    );
    store.scheduleIDs.add('a');
    addMedication('b', 'Rasagiline', times: '00:00');
    addDose('b', 'Rasagiline', DateTime(now.year, now.month, now.day), 'taken');
    await pumpHealth(tester);
    expect(find.text('Nothing more to record today'), findsOneWidget);
    expect(find.textContaining("today's doses are recorded"), findsNothing);
  });

  testWidgets('a dose recorded from Health is in view afterwards', (
    tester,
  ) async {
    addMedication('a', 'Levodopa', times: '00:00');
    await pumpHealth(tester);
    expect(find.text('0 of 1 dose recorded'), findsOneWidget);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Add a medication'), findsOneWidget);
    handle.dispose();

    await tapAndSettle(tester, find.text('Record a dose'));
    expect(find.text('Which dose is this?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Mark as taken').last);
    expect(store.medicationEvents.single['status'], 'taken');
    // The card confirms the answer before the list has it.
    await waitInRealTime(tester, DoseRecorder.defaultSettle);
    await tester.pumpAndSettle();
    expect(find.text('Taken at 12:00\u00A0AM').hitTestable(), findsOneWidget);
  });
}
