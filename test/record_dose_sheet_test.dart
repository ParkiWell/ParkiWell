import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/dose_days_chart.dart';
import 'package:parkiwell/Manage/dose_history_screen.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/record_dose_sheet.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/services/today_plan.dart' show DoseDay;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart' show AppSpace;
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/widgets/segmented_tabs.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:parkiwell/widgets/time_wheel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late Singleton store;
  final now = DateTime.now();

  DateTime ago(int days, [int hour = 0, int minute = 0]) =>
      DateTime(now.year, now.month, now.day - days, hour, minute);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = Singleton();
    store.schedule.clear();
    store.scheduleIDs.clear();
    store.medicationEvents.clear();
  });

  void addMedication(
    String id,
    String name, {
    String details = '',
    String days = 'Everyday',
    String times = '00:00',
    DateTime? endsAt,
  }) {
    store.schedule.add(
      MedicationRow.of(
        name: name,
        details: details,
        days: days,
        times: times,
        endsAt: endsAt,
      ),
    );
    store.scheduleIDs.add(id);
  }

  void addRecord(String id, String name, DateTime slot, {bool taken = true}) =>
      store.medicationEvents.add({
        'id': 'e${store.medicationEvents.length}',
        'schedule_id': id,
        'medication_name': name,
        'scheduled_at': slot.toUtc().toIso8601String(),
        'taken_at': taken ? slot.toUtc().toIso8601String() : null,
        'status': taken ? 'taken' : 'skipped',
      });

  DateTime moment(Map<String, dynamic> event, String field) =>
      DateTime.parse('${event[field]}').toLocal();

  Future<void> pump(WidgetTester tester, Widget page) async {
    await pumpOnPhone(tester, page, size: const Size(402, 1600));
    await tester.pumpAndSettle();
  }

  Future<void> openSheet(WidgetTester tester) =>
      tapAndSettle(tester, find.text('Record a dose'));

  /// The button at the bottom of the sheet, which has the same words as the ones
  /// on the page below it.
  Future<void> save(WidgetTester tester, String text) async {
    await tapAndSettle(tester, find.text(text).last);
    await waitInRealTime(tester, DoseRecorder.defaultSettle);
    await tester.pumpAndSettle();
  }

  /// An answer in one of the pills, or a dose of the day.
  Finder choice(String label) => find.descendant(
    of: find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          (widget.properties.inMutuallyExclusiveGroup ?? false),
    ),
    matching: find.text(label),
  );
  bool isChosen(WidgetTester tester, String label) => tester
      .widgetList<Semantics>(
        find.ancestor(of: choice(label), matching: find.byType(Semantics)),
      )
      .firstWhere(
        (widget) => widget.properties.inMutuallyExclusiveGroup ?? false,
      )
      .properties
      .checked!;

  testWidgets('the dose whose time passed last is suggested at its time', (
    tester,
  ) async {
    addMedication('a', 'Levodopa');
    await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
    await openSheet(tester);
    expect(isChosen(tester, 'Taken'), isTrue);
    expect(isChosen(tester, 'Today'), isTrue);
    await save(tester, 'Mark as taken');
    final event = store.medicationEvents.single;
    expect(moment(event, 'scheduled_at'), ago(0));
    expect(moment(event, 'taken_at'), ago(0));
  });

  testWidgets('a dose of yesterday can be recorded as skipped', (tester) async {
    addMedication('a', 'Levodopa');
    await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
    await openSheet(tester);
    await tester.tap(choice('Yesterday'));
    await tester.pumpAndSettle();
    await tester.tap(choice('Skipped'));
    await tester.pumpAndSettle();
    expect(find.text('Time taken'), findsNothing);
    expect(find.text('Unscheduled dose'), findsNothing);
    await save(tester, 'Mark as skipped');
    final event = store.medicationEvents.single;
    expect(event['status'], 'skipped');
    expect(moment(event, 'scheduled_at'), ago(1));
  });

  testWidgets(
    'the records of the day are in view, and no choice repeats them',
    (tester) async {
      addMedication('a', 'Levodopa', times: '00:00,00:10');
      addRecord('a', 'Levodopa', ago(0));
      addRecord('a', 'Levodopa', ago(1), taken: false);
      addRecord('a', 'Levodopa', ago(1, 0, 10));
      await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
      await openSheet(tester);
      // The list of today behind the sheet says the same.
      expect(find.text('Taken at 12:00\u00A0AM'), findsNWidgets(2));
      expect(choice('12:00\u00A0AM'), findsNothing);
      expect(choice('12:10\u00A0AM'), findsWidgets);

      await tester.tap(choice('Yesterday'));
      await tester.pumpAndSettle();
      // Midnight was skipped, and ten minutes later one was taken.
      expect(choice('12:00\u00A0AM'), findsNothing);
      expect(find.text('12:00\u00A0AM'), findsWidgets);
      expect(find.textContaining('adds a separate record'), findsOneWidget);
      await tester.tap(choice('Skipped'));
      await tester.pumpAndSettle();
      const reason =
          "You've already recorded all scheduled doses for this day.";
      expect(find.text(reason), findsOneWidget);
      await save(tester, 'Mark as skipped');
      expect(find.text(reason), findsOneWidget);
      expect(store.medicationEvents, hasLength(3));
    },
  );

  group('at 10 AM on a Wednesday', () {
    late DateTime clock;

    DateTime at(int day, int hour, [int minute = 0]) =>
        DateTime(2026, 12, day, hour, minute);

    setUp(() => clock = at(23, 10));

    /// Opens the sheet at [clock] and marks the dose as [mark].
    Future<void> openAt(
      WidgetTester tester, {
      DateTime? day,
      String mark = 'Taken',
    }) async {
      final recorder = DoseRecorder(settle: Duration.zero);
      addTearDown(recorder.dispose);
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => recordAnyDose(
                context,
                recorder,
                day: day,
                readClock: () => clock,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tapAndSettle(tester, find.text('Open'));
      await tester.tap(choice(mark));
      await tester.pumpAndSettle();
    }

    Future<void> setTime(WidgetTester tester, TimeOfDay time) async {
      await tester.tap(choice('Another time'));
      await tester.pumpAndSettle();
      tester.widget<TimeWheel>(find.byType(TimeWheel)).onChanged(time);
      await tester.pumpAndSettle();
    }

    const noneNow = "There's no dose to mark as skipped right now.";

    for (final (name, earlier) in [
      ('nothing is recorded', false),
      ('an earlier one is recorded', true),
    ]) {
      testWidgets('a dose of the evening is named when $name', (tester) async {
        addMedication(
          'a',
          'Levodopa',
          times: earlier ? '08:00,20:00' : '20:00',
        );
        if (earlier) addRecord('a', 'Levodopa', at(23, 8));
        await openAt(tester, mark: 'Skipped');
        expect(
          find.text('$noneNow The next one is scheduled for 8:00\u00A0PM.'),
          findsOneWidget,
        );
        await save(tester, 'Mark as skipped');
        expect(store.medicationEvents, hasLength(earlier ? 1 : 0));
      });
    }

    for (final (times, next) in [
      ('08:00', 'on Friday at 8:00\u00A0AM'),
      ('', 'on Friday'),
    ]) {
      testWidgets('a dose of another day is named, times "$times"', (
        tester,
      ) async {
        addMedication('a', 'Vitamin D', days: 'Every Friday', times: times);
        await openAt(tester, mark: 'Skipped');
        expect(
          find.text('No dose is scheduled today. The next one is $next.'),
          findsOneWidget,
        );
        await tester.tap(choice('Yesterday'));
        await tester.pumpAndSettle();
        expect(find.text('No dose was scheduled on this day.'), findsOneWidget);
      });
    }

    testWidgets('a dose at any time today can be skipped once', (tester) async {
      addMedication('a', 'Vitamin D', times: '');
      await openAt(tester, mark: 'Skipped');
      expect(isChosen(tester, 'Any time today'), isTrue);
      await save(tester, 'Mark as skipped');
      expect(store.medicationEvents.single['status'], 'skipped');

      await openAt(tester, mark: 'Skipped');
      expect(
        find.text("You've already recorded all scheduled doses for this day."),
        findsOneWidget,
      );
    });

    for (final (times, day, dose) in [
      ('08:00', 23, 'today at 8:00\u00A0AM'),
      ('17:00', 22, 'yesterday at 5:00\u00A0PM'),
      ('17:00', 20, 'Sunday, December 20 at 5:00\u00A0PM'),
      ('', 22, 'yesterday'),
    ]) {
      testWidgets('the message names the skipped dose for $dose', (
        tester,
      ) async {
        addMedication('a', 'Levodopa', times: times);
        await openAt(tester, day: at(day, 0), mark: 'Skipped');
        await save(tester, 'Mark as skipped');
        expect(
          find.text('Levodopa marked as skipped for $dose'),
          findsOneWidget,
        );
      });
    }

    testWidgets('a record as needed is no scheduled dose', (tester) async {
      addMedication('a', 'Rescue', days: MedicationRow.asNeeded, times: '');
      addRecord('a', 'Rescue', at(23, 9).add(const Duration(milliseconds: 1)));
      await openAt(tester, mark: 'Skipped');
      expect(find.text('No dose is scheduled today.'), findsOneWidget);
    });

    testWidgets('a time after midnight is on the day after the dose', (
      tester,
    ) async {
      addMedication('a', 'Levodopa', times: '20:00');
      await openAt(tester, day: at(20, 0));
      await setTime(tester, const TimeOfDay(hour: 0, minute: 30));
      expect(find.text('Monday, December 21 at 12:30\u00A0AM'), findsOneWidget);
      await save(tester, 'Mark as taken');
      final event = store.medicationEvents.single;
      expect(moment(event, 'scheduled_at'), at(20, 20));
      expect(moment(event, 'taken_at'), at(21, 0, 30));
    });

    testWidgets('a dose of midnight can be taken on the evening before', (
      tester,
    ) async {
      addMedication('a', 'Levodopa');
      await openAt(tester);
      await tester.tap(choice('Another time'));
      await tester.pumpAndSettle();
      await tester.pump(kTouchSettle);
      await tapAndSettle(tester, find.text('5 minutes earlier'));
      await tapAndSettle(tester, find.text('5 minutes earlier'));
      expect(find.text('Yesterday at 11:50\u00A0PM'), findsOneWidget);
      await save(tester, 'Mark as taken');
      final event = store.medicationEvents.single;
      expect(moment(event, 'scheduled_at'), at(23, 0));
      expect(moment(event, 'taken_at'), at(22, 23, 50));
    });

    testWidgets('one turn of the wheel from 11 AM is noon', (tester) async {
      clock = at(23, 13);
      addMedication('a', 'Levodopa', times: '11:00');
      await openAt(tester);
      await tester.tap(choice('Another time'));
      await tester.pumpAndSettle();
      await tester.pump(kTouchSettle);
      await tester.drag(
        find.byType(CupertinoPicker).first,
        const Offset(0, -44),
        touchSlopY: 0,
      );
      await tester.pumpAndSettle();
      expect(find.text('Today at 12:00\u00A0PM'), findsOneWidget);
      await save(tester, 'Mark as taken');
      expect(moment(store.medicationEvents.single, 'taken_at'), at(23, 12));
    });

    testWidgets('a time that is still to come names its day', (tester) async {
      clock = at(23, 21);
      addMedication('a', 'Levodopa', times: '20:00');
      await openAt(tester);
      await setTime(tester, const TimeOfDay(hour: 0, minute: 30));
      expect(
        find.text(
          'Thursday, December 24 at 12:30\u00A0AM is in the future. Choose an '
          'earlier time.',
        ),
        findsOneWidget,
      );
      await save(tester, 'Mark as taken');
      expect(store.medicationEvents, isEmpty);
    });

    for (final (size, scale) in [
      (usualPhone, 1.0),
      (smallPhone, 1.0),
      (smallPhone, largestText),
    ]) {
      testWidgets('no choice moves the ones above it, $size at $scale', (
        tester,
      ) async {
        addMedication('a', 'Levodopa', times: '02:00,05:00,08:00');
        addRecord('a', 'Levodopa', at(23, 8));
        final recorder = DoseRecorder(settle: Duration.zero);
        addTearDown(recorder.dispose);
        await pumpOnPhone(
          tester,
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    recordAnyDose(context, recorder, readClock: () => clock),
                child: const Text('Open'),
              ),
            ),
          ),
          size: size,
          textScale: scale,
        );
        await tapAndSettle(tester, find.text('Open'));
        await tester.ensureVisible(choice('Yesterday'));
        await tester.pumpAndSettle();
        const above = ['Today', 'Yesterday', 'Taken', 'Skipped'];
        List<double> places() => [
          for (final label in above) tester.getTopLeft(choice(label)).dy,
        ];
        final before = places();
        for (final label in ['Skipped', 'Yesterday', 'Today', 'Taken']) {
          final pill = tester
              .widgetList<SegmentedTabs>(find.byType(SegmentedTabs))
              .firstWhere((pill) => pill.labels.contains(label));
          pill.onChanged(pill.labels.indexOf(label));
          await tester.pumpAndSettle();
          expect(places(), before, reason: 'after "$label"');
        }
      });
    }

    testWidgets('"Now" is the time of saving', (tester) async {
      addMedication('a', 'Vitamin D', times: '');
      await openAt(tester);
      expect(isChosen(tester, 'Now'), isTrue);
      clock = at(23, 10, 25);
      await save(tester, 'Mark as taken');
      expect(moment(store.medicationEvents.single, 'taken_at'), at(23, 10, 25));
    });
  });

  testWidgets('one more dose near a recorded one is asked about', (
    tester,
  ) async {
    addMedication('a', 'Levodopa');
    addRecord('a', 'Levodopa', ago(0));
    store.medicationEvents.single['taken_at'] = now
        .subtract(const Duration(minutes: 30))
        .toUtc()
        .toIso8601String();
    await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
    await openSheet(tester);
    expect(isChosen(tester, 'Today'), isTrue);
    expect(find.textContaining('adds a separate record'), findsOneWidget);
    await tapAndSettle(tester, find.text('Mark as taken').last);
    expect(find.text('Is this a separate dose?'), findsOneWidget);
    expect(store.medicationEvents, hasLength(1));
    await save(tester, 'Record a separate dose');
    expect(store.medicationEvents, hasLength(2));
  });

  testWidgets('an inactive medication comes last and says so', (tester) async {
    addMedication('old', 'Amantadine', endsAt: ago(3));
    addMedication('a', 'Levodopa', details: '1 tablet');
    addRecord('a', 'Levodopa', ago(2));
    await pump(tester, const DoseHistoryScreen());
    await openSheet(tester);
    expect(find.text('1 tablet'), findsOneWidget);
    await tester.tap(find.text('Medication').last);
    await tester.pumpAndSettle();
    expect(find.text('Inactive'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Levodopa').last).dy,
      lessThan(tester.getTopLeft(find.text('Amantadine')).dy),
    );
    await tester.tap(find.text('Amantadine'));
    await tester.pumpAndSettle();
    await tester.tap(choice('Skipped'));
    await tester.pumpAndSettle();
    expect(find.text('No dose is scheduled today.'), findsOneWidget);
  });

  testWidgets('a medication as needed is recorded in one tap', (tester) async {
    addMedication('r', 'Rescue', days: MedicationRow.asNeeded, times: '');
    await pump(tester, const MedicationDetailScreen(scheduleId: 'r'));
    expect(find.text('No doses recorded yet'), findsOneWidget);
    await save(tester, 'Mark as taken now');
    expect(store.medicationEvents.single['status'], 'taken');
    expect(find.textContaining('Last taken today at'), findsOneWidget);
  });

  testWidgets('a day of the week chart opens in the dose history', (
    tester,
  ) async {
    addMedication('a', 'Levodopa');
    addRecord('a', 'Levodopa', ago(3));
    addRecord('a', 'Levodopa', ago(2));
    addRecord('a', 'Levodopa', ago(1), taken: false);
    await pump(tester, const MedicationDetailScreen(scheduleId: 'a'));
    final day = find.text(weekdayNames[ago(2).weekday - 1].substring(0, 3));
    expect(
      tester
          .getSize(find.ancestor(of: day, matching: find.byType(InkWell)).first)
          .height,
      greaterThanOrEqualTo(48),
    );
    await tapAndSettle(tester, day);
    expect(find.byType(DoseHistoryScreen), findsOneWidget);
    expect(find.byType(DoseHistoryRow), findsOneWidget);
    expect(find.text('Taken at 12:00\u00A0AM'), findsOneWidget);
    await tester.tap(find.byTooltip('Later day'));
    await tester.pumpAndSettle();
    expect(find.text('Scheduled for 12:00\u00A0AM'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);
    await tester.tap(find.byTooltip('Earlier day'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Earlier day'));
    await tester.pumpAndSettle();
    expect(
      find.byTooltip('Earlier day'),
      findsOneWidget,
      reason: 'The first record is on this day, so the button rests.',
    );
    await tester.tap(
      find.textContaining('View all of ${logMonthNames[ago(3).month - 1]}'),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Earlier month'), findsOneWidget);
    expect(find.textContaining('Your dose records begin on'), findsOneWidget);
  });

  for (final (width, opensDay) in [
    (320.0, false),
    (360.0, false),
    (402.0, true),
  ]) {
    testWidgets('the week chart fits a finger at $width', (tester) async {
      final handle = tester.ensureSemantics();
      final opened = <DateTime?>[];
      final monday = DateTime(2026, 12, 21);
      final days = [
        for (var i = 0; i < 7; i++)
          DateTime(monday.year, monday.month, monday.day + i),
      ];
      await pumpOnPhone(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.gutter),
            child: DoseDaysChart(
              days: [
                for (final day in days) DoseDay(day: day, doses: const []),
              ],
              now: DateTime(2026, 12, 23, 10),
              onOpenDay: opened.add,
              onOpenDays: () => opened.add(null),
            ),
          ),
        ),
        size: Size(width, 800),
      );
      final targets = find.byWidgetPredicate(
        (widget) => widget is InkWell && widget.onTap != null,
      );
      expect(targets, findsNWidgets(opensDay ? 3 : 1));
      for (final target in targets.evaluate()) {
        expect(target.size!.width, greaterThanOrEqualTo(48));
        expect(target.size!.height, greaterThanOrEqualTo(48));
      }
      await tester.tap(find.text('Tue'));
      expect(opened, [opensDay ? days[1] : null]);

      // A screen reader finds each day and opens the ones that have begun.
      opened.clear();
      for (final label in ['Monday', 'Tuesday', 'Today']) {
        tester.semantics.tap(find.semantics.byLabel('$label: no doses.'));
      }
      expect(opened, days.take(3));
      expect(find.semantics.byLabel('Sunday: no doses.'), findsOne);
      handle.dispose();
    });
  }

  testWidgets('a screen reader hears the strength right after the name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    addMedication('a', 'Carbidopa', details: '1 capsule');
    List<String> read() => [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        node.label.isEmpty ? node.tooltip : node.label,
    ];
    for (final scale in [1.0, largestText]) {
      await pumpOnPhone(
        tester,
        const MedicationDetailScreen(scheduleId: 'a'),
        size: smallPhone,
        textScale: scale,
      );
      await tester.pumpAndSettle();
      final page = read();
      expect(
        page[page.indexOf('Carbidopa') + 1],
        '1 capsule',
        reason: 'the page at $scale: $page',
      );
      final options = find.text('Other options');
      await tester.ensureVisible(options);
      await tester.pumpAndSettle();
      await tapAndSettle(tester, options);
      final sheet = read();
      expect(
        sheet[sheet.indexOf('Carbidopa') + 1],
        '1 capsule',
        reason: 'the sheet at $scale: $sheet',
      );
      await tester.pumpWidget(const SizedBox());
    }
    handle.dispose();
  });

  testWidgets('large text tells when the recorded doses were taken', (
    tester,
  ) async {
    addMedication('a', 'Carbidopa', times: '08:00,12:00,16:00,20:00');
    addRecord('a', 'Carbidopa', ago(1, 8));
    addRecord('a', 'Carbidopa', ago(1, 12));
    store.medicationEvents.last['taken_at'] = ago(
      1,
      14,
      40,
    ).toUtc().toIso8601String();
    addRecord('a', 'Carbidopa', ago(1, 16), taken: false);
    await pumpOnPhone(
      tester,
      const MedicationDetailScreen(scheduleId: 'a'),
      size: const Size(402, 2400),
      textScale: 2,
    );
    await tester.pumpAndSettle();
    await openSheet(tester);
    await tapAndSettle(tester, choice('Yesterday'));
    // The clock has a space of its own before AM and PM.
    Finder sentence(String words) => find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data?.replaceAll(RegExp(r'\s'), ' ') == words,
    );
    expect(sentence('Already taken at 8:00 AM and 2:40 PM'), findsOneWidget);
    expect(sentence('Already skipped: 4:00 PM'), findsOneWidget);
    expect(find.text('Not recorded'), findsOneWidget);
  });

  testWidgets('the name and the way out stay in view with the largest text', (
    tester,
  ) async {
    addMedication('a', 'Carbidopa', details: '1 capsule');
    await pumpOnPhone(
      tester,
      const MedicationDetailScreen(scheduleId: 'a'),
      size: smallPhone,
      textScale: largestText,
    );
    await tester.pumpAndSettle();
    final options = find.text('Other options');
    await tester.ensureVisible(options);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, options);
    await tester.ensureVisible(find.text('Mark as skipped'));
    await tester.pumpAndSettle();
    expect(find.text('Mark as skipped').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
    expect(find.text('1 capsule').hitTestable(), findsOneWidget);
  });

  for (final scale in [1.0, largestText]) {
    testWidgets(
      'on a small phone the button follows every choice, text $scale',
      (tester) async {
        addMedication('a', 'Levodopa');
        addRecord('a', 'Levodopa', ago(2));
        await pumpOnPhone(
          tester,
          const DoseHistoryScreen(),
          size: smallPhone,
          textScale: scale,
        );
        await tester.pumpAndSettle();
        await tapAndSettle(tester, find.text('Record a dose'));
        final button = find.text('Mark as taken');
        expect(button.hitTestable(), findsNothing);
        expect(
          tester.getTopLeft(button).dy,
          greaterThan(tester.getBottomLeft(find.text('Another time')).dy),
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await save(tester, 'Mark as taken');
        expect(store.medicationEvents, hasLength(2));
      },
    );
  }

  testWidgets('no word breaks in the choices of a dose', (tester) async {
    for (final (index, times) in [
      '00:00',
      '00:00,00:10',
      '00:00,00:10,00:20',
      '00:00,00:10,00:20,00:30',
    ].indexed) {
      for (final (size, scale) in const [
        (usualPhone, 1.0),
        (Size(375, 667), 1.0),
        (Size(375, 667), 1.35),
        (smallPhone, 1.0),
        (smallPhone, largestText),
      ]) {
        store.schedule.clear();
        store.scheduleIDs.clear();
        addMedication('a', 'Levodopa', times: times);
        await pumpOnPhone(
          tester,
          const MedicationDetailScreen(scheduleId: 'a'),
          size: size,
          textScale: scale,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Record a dose'));
        await tester.pumpAndSettle();
        await tapAndSettle(tester, find.text('Record a dose'));
        expect(splitWords(tester), isEmpty, reason: '$index $size $scale');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
