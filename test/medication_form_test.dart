import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/services/dose_changes.dart' show DoseMark;
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/choice_tile.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/time_wheel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late Singleton store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MedicationReminderService().status.value = null;
    store = Singleton();
    store.schedule.clear();
    store.scheduleIDs.clear();
    store.medicationEvents.clear();
  });

  void add(
    String id,
    String name, {
    String details = '',
    String days = 'Everyday',
    String times = '08:00',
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

  /// Another device changed the medication while the form was open.
  void changeElsewhere(
    String id, {
    String name = 'Levodopa',
    String details = '',
    String days = 'Everyday',
    String times = '08:00',
  }) => store.schedule[store.scheduleIDs.indexOf(id)] = MedicationRow.of(
    name: name,
    details: details,
    days: days,
    times: times,
  );

  Future<void> open(
    WidgetTester tester,
    Widget form, {
    Size size = const Size(402, 1500),
  }) async {
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => form)),
            child: const Text('Start page'),
          ),
        ),
      ),
      size: size,
    );
    await tester.tap(find.text('Start page'));
    await tester.pumpAndSettle();
  }

  final name = find.byType(TextField).first;
  final details = find.byType(TextField).last;

  List<String> stored(String id) =>
      store.schedule[store.scheduleIDs.indexOf(id)].take(4).toList();

  group('a name that exists already', () {
    testWidgets('leads to the medication', (tester) async {
      add('a', 'Levodopa', details: '1 tablet');
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, ' levodopa');
      await tester.tap(find.text('Morning'));
      await tapAndSettle(tester, find.text('Save medication'));
      expect(
        find.text('You already have a medication named Levodopa'),
        findsOneWidget,
      );
      expect(
        find.text('1 tablet\nEvery day at 8:00\u00A0AM'),
        findsOneWidget,
        reason: 'It says which one that is.',
      );
      await tapAndSettle(tester, find.text('Open it'));
      expect(find.byType(MedicationDetailScreen), findsOneWidget);
      expect(find.byType(EditScheduleScreen), findsNothing);
      expect(store.schedule, hasLength(1));
    });

    testWidgets('can be added as a second one', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tester.tap(find.text('Morning'));
      await tapAndSettle(tester, find.text('Save medication'));
      await tapAndSettle(tester, find.text('Add anyway'));
      expect(store.schedule, hasLength(2));
      expect(repeatedNames(MedicationEntry.readAll(store)), ['Levodopa']);
    });

    testWidgets('keeps the form when nothing was decided', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tester.tap(find.text('Morning'));
      await tapAndSettle(tester, find.text('Save medication'));
      await tapAndSettle(tester, find.text('Keep editing'));
      expect(find.byType(EditScheduleScreen), findsOneWidget);
      expect(store.schedule, hasLength(1));
    });

    testWidgets('names an inactive one', (tester) async {
      add('a', 'Levodopa', endsAt: DateTime(2026, 11));
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tester.tap(find.text('Morning'));
      await tapAndSettle(tester, find.text('Save medication'));
      expect(find.textContaining('inactive medications'), findsOneWidget);
      // An inactive one does not count as a repeated name.
      await tapAndSettle(tester, find.text('Add anyway'));
      expect(repeatedNames(MedicationEntry.readAll(store)), isEmpty);
    });
  });

  testWidgets('chosen days and times survive a look at the others', (
    tester,
  ) async {
    add('a', 'Levodopa', days: 'Every Monday, Thursday', times: '08:00,15:20');
    await open(tester, const EditScheduleScreen(scheduleId: 'a'));
    expect(find.text('Monday and Thursday'), findsOneWidget);
    await tester.tap(find.text('Every day').first);
    await tester.pumpAndSettle();
    expect(find.text('Monday and Thursday'), findsNothing);
    await tester.tap(find.text('Specific days'));
    await tester.pumpAndSettle();
    expect(find.text('Monday and Thursday'), findsOneWidget);

    await tester.tap(find.text('As needed').first);
    await tester.pumpAndSettle();
    expect(find.text('Scheduled times'), findsNothing);
    await tester.tap(find.text('At set times'));
    await tester.pumpAndSettle();
    expect(
      find.text('8:00\u00A0AM, 3:20\u00A0PM'),
      findsOneWidget,
      reason: 'The review names both times again.',
    );
  });

  group('a schedule', () {
    testWidgets('starts at set times, and asks for the first one', (
      tester,
    ) async {
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      expect(find.text('None set'), findsOneWidget);
      await tapAndSettle(tester, find.text('Save medication'));
      expect(
        find.text('Add at least one time, or choose another schedule.'),
        findsOneWidget,
      );
      expect(store.schedule, isEmpty);
      await tester.tap(find.text('Evening'));
      await tapAndSettle(tester, find.text('Save medication'));
      expect(store.schedule.single.take(4), [
        'Levodopa',
        '',
        'Everyday',
        '18:00',
      ]);
    });

    testWidgets('can be once a day at any time', (tester) async {
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Rasagiline');
      await tester.tap(find.text('Once a day, at any time'));
      await tester.pumpAndSettle();
      expect(find.text('Scheduled times'), findsNothing);
      expect(find.text('Scheduled days'), findsOneWidget);
      expect(find.text('Any time'), findsOneWidget);
      await tapAndSettle(tester, find.text('Save medication'));
      expect(store.schedule.single.take(4), ['Rasagiline', '', 'Everyday', '']);
    });

    testWidgets('can be as needed, without days or times', (tester) async {
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Ibuprofen');
      await tester.tap(find.text('As needed'));
      await tester.pumpAndSettle();
      expect(find.text('Scheduled times'), findsNothing);
      expect(find.text('Scheduled days'), findsNothing);
      await tapAndSettle(tester, find.text('Save medication'));
      expect(MedicationEntry.readAll(store).single.isAsNeeded, isTrue);
    });

    testWidgets('lists an own time, which can be changed and removed', (
      tester,
    ) async {
      add('a', 'Levodopa', times: '08:00,11:30');
      await open(tester, const EditScheduleScreen(scheduleId: 'a'));
      final own = find.text('11:30\u00A0AM');
      expect(own, findsOneWidget);
      await tester.tap(own);
      await tester.pumpAndSettle();
      expect(find.text('Change the time'), findsOneWidget);
      await tester.tap(find.text('1 hour later'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set time'));
      await tester.pumpAndSettle();
      expect(own, findsNothing);
      expect(find.text('8:00\u00A0AM, 12:30\u00A0PM'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove 12:30\u00A0PM'));
      await tester.pumpAndSettle();
      expect(find.text('12:30\u00A0PM'), findsNothing);
      await tapAndSettle(tester, find.text('Save changes'));
      expect(stored('a').last, '08:00');
    });
  });

  testWidgets('three medications are added one after the other', (
    tester,
  ) async {
    await open(tester, const EditScheduleScreen());
    for (final (index, medication) in const [
      'Levodopa',
      'Rasagiline',
      'Amantadine',
    ].indexed) {
      await tester.enterText(name, medication);
      await tester.tap(find.text('Morning'));
      await tapAndSettle(tester, find.text('Save medication'));
      expect(find.byType(EditScheduleScreen), findsNothing);
      expect(find.byType(ScheduleScreen), findsOneWidget);
      expect(find.text('$medication added'), findsOneWidget);
      expect(find.text(medication), findsOneWidget);
      expect(store.schedule, hasLength(index + 1));
      if (index < 2) {
        await tapAndSettle(tester, find.text('Add another medication'));
      }
    }
    await tapAndSettle(tester, find.text('Undo'));
    expect(
      [for (final row in store.schedule) row.first],
      ['Levodopa', 'Rasagiline'],
    );
    // One step back is the page that the first form was opened from.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Start page'), findsOneWidget);
  });

  test('the control for one more time opens near the likely time', () {
    TimeOfDay time(int hour, [int minute = 0]) =>
        TimeOfDay(hour: hour, minute: minute);
    for (final (chosen, opensAt) in [
      (<TimeOfDay>{}, time(7)),
      ({time(18), time(22)}, time(7)),
      ({time(7)}, time(11)),
      ({time(7), time(11, 30)}, time(15, 30)),
      ({time(8), time(19)}, time(22)),
      ({time(8), time(18)}, time(22)),
      // A time that is already there is left out.
      ({time(8), time(12), time(18), time(22)}, time(21)),
      ({time(8), time(21), time(22), time(23, 30)}, time(20)),
    ]) {
      expect(suggestedDoseTime(chosen), opensAt, reason: '$chosen');
    }
  });

  testWidgets('one more time opens in the morning', (tester) async {
    await open(tester, const EditScheduleScreen());
    await tester.tap(find.text('Add a time'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TimeWheel>(find.byType(TimeWheel)).value,
      const TimeOfDay(hour: 7, minute: 0),
    );
    await tester.tap(find.text('Add time'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove 7:00\u00A0AM'), findsOneWidget);

    // The next one opens at 11:00 AM, and one turn of the wheel is noon.
    await tester.tap(find.text('Add a time'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.drag(
      find.byType(CupertinoPicker).first,
      const Offset(0, -44),
      touchSlopY: 0,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add time'));
    await tester.pumpAndSettle();
    bool isChosen(String time) => tester
        .widget<ChoiceTile>(find.widgetWithText(ChoiceTile, time))
        .selected;
    expect(isChosen('12:00\u00A0PM'), isTrue);
  });

  testWidgets('a new medication with a record offers no undo', (tester) async {
    await open(tester, const EditScheduleScreen());
    await tester.enterText(name, 'Levodopa');
    await tester.tap(find.text('Morning'));
    await tapAndSettle(tester, find.text('Save medication'));
    expect(find.text('Undo'), findsOneWidget);
    await tester.runAsync(
      () => store.recordDose(
        store.scheduleIDs.single,
        mark: DoseMark.taken,
        now: DateTime.now(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    expect(store.schedule, hasLength(1));
  });

  group('a change on another device', () {
    testWidgets('to another field brings no question', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tester.enterText(details, 'with food');
      changeElsewhere('a', times: '08:00,12:00');
      await tapAndSettle(tester, find.text('Save changes'));
      expect(find.byType(EditScheduleScreen), findsNothing);
      expect(stored('a'), ['Levodopa', 'with food', 'Everyday', '08:00,12:00']);
    });

    testWidgets('to the same field asks, and can be kept', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tester.enterText(details, 'with food');
      await tester.tap(find.text('Noon'));
      changeElsewhere('a', times: '08:00,18:00');
      await tapAndSettle(tester, find.text('Save changes'));
      expect(
        find.text('This medication was changed on another device'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Scheduled times\n'
          'On the other device: 8:00\u00A0AM and 6:00\u00A0PM\n'
          'On this device: 8:00\u00A0AM and 12:00\u00A0PM',
        ),
        findsOneWidget,
      );
      await tapAndSettle(tester, find.text('Use the other version'));
      expect(
        stored('a'),
        ['Levodopa', 'with food', 'Everyday', '08:00,18:00'],
        reason: 'Only the field that both changed takes the other version.',
      );
    });

    testWidgets('gives way when the person says so', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tester.tap(find.text('Noon'));
      changeElsewhere('a', times: '');
      await tapAndSettle(tester, find.text('Save changes'));
      expect(find.textContaining('On the other device: None'), findsOneWidget);
      await tapAndSettle(tester, find.text('Keep my changes'));
      expect(stored('a').last, '08:00,12:00');
    });

    testWidgets('that deleted it leaves a way to save', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen(scheduleId: 'a'));
      await tester.enterText(details, 'with food');
      store.schedule.clear();
      store.scheduleIDs.clear();
      await tapAndSettle(tester, find.text('Save changes'));
      expect(
        find.text('This medication was deleted on another device'),
        findsOneWidget,
      );
      await tapAndSettle(tester, find.text('Save as a new medication'));
      expect(store.schedule.single.take(2), ['Levodopa', 'with food']);
      expect(store.scheduleIDs.single, isNot('a'));
      expect(find.text('Levodopa added'), findsOneWidget);
    });
  });

  group('the reminders', () {
    testWidgets('are named with their real state', (tester) async {
      final service = MedicationReminderService();
      await open(tester, const EditScheduleScreen());
      expect(find.text('Off'), findsOneWidget);

      await service.setRemindersEnabled(true);
      service.status.value = const ReminderStatus(planned: 1);
      await tester.pumpAndSettle();
      expect(find.text('On'), findsOneWidget);
      await tester.tap(find.text('Once a day, at any time'));
      await tester.pumpAndSettle();
      expect(find.textContaining('On, at '), findsOneWidget);
      await tester.tap(find.text('As needed'));
      await tester.pumpAndSettle();
      expect(find.text('None'), findsOneWidget);
      await tester.tap(find.text('At set times'));

      service.status.value = const ReminderStatus(planned: 1, isBlocked: true);
      await tester.pumpAndSettle();
      expect(find.text('Notifications off'), findsOneWidget);

      service.status.value = const ReminderStatus(
        planned: 1,
        notSet: [
          (
            names: ['Levodopa'],
            weekday: null,
            time: TimeOfDay(hour: 8, minute: 0),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.text('Some missing'), findsOneWidget);
    });

    testWidgets('open their page, and the form stays', (tester) async {
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tester.tap(find.text('Reminder settings'));
      await tester.pumpAndSettle();
      expect(find.byType(RemindersPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Levodopa'), findsWidgets);
    });
  });

  testWidgets('groups are headings and controls have a role and a label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    add('a', 'Levodopa', times: '08:00,15:20');
    await open(tester, const EditScheduleScreen(scheduleId: 'a'));
    for (final group in [
      'Schedule',
      'Scheduled times',
      'Scheduled days',
      'Review',
    ]) {
      expect(
        tester.getSemantics(find.text(group)),
        isSemantics(isHeader: true),
        reason: group,
      );
    }
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    expect(find.widgetWithText(ModernButton, 'Save changes'), findsOneWidget);
    handle.dispose();
  });
}
