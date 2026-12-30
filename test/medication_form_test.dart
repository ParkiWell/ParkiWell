import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/medication_detail_screen.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/modern_button.dart';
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
      await tapAndSettle(tester, find.text('Save medication'));
      await tapAndSettle(tester, find.text('Add anyway'));
      expect(store.schedule, hasLength(2));
      expect(repeatedNames(MedicationEntry.readAll(store)), ['Levodopa']);
    });

    testWidgets('keeps the form when nothing was decided', (tester) async {
      add('a', 'Levodopa');
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tapAndSettle(tester, find.text('Save medication'));
      await tapAndSettle(tester, find.text('Keep editing'));
      expect(find.byType(EditScheduleScreen), findsOneWidget);
      expect(store.schedule, hasLength(1));
    });

    testWidgets('names one that was stopped', (tester) async {
      add('a', 'Levodopa', endsAt: DateTime(2026, 11));
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tapAndSettle(tester, find.text('Save medication'));
      expect(find.textContaining('stopped medications'), findsOneWidget);
      // One that was stopped does not count as a repeated name.
      await tapAndSettle(tester, find.text('Add anyway'));
      expect(repeatedNames(MedicationEntry.readAll(store)), isEmpty);
    });
  });

  testWidgets('chosen days and times survive a look at the others', (
    tester,
  ) async {
    add('a', 'Levodopa', days: 'Every Monday, Thursday', times: '08:00,15:20');
    await open(tester, const EditScheduleScreen(scheduleId: 'a'));
    await tester.tap(find.text('Every day').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Every day at'), findsOneWidget);
    await tester.tap(find.text('Specific days'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Monday and Thursday at'), findsOneWidget);

    await tester.tap(find.text('3:20\u00A0PM'));
    await tester.pumpAndSettle();
    expect(find.text('Monday and Thursday at 8:00\u00A0AM'), findsOneWidget);
    await tester.tap(find.text('3:20\u00A0PM'));
    await tester.pumpAndSettle();
    expect(
      find.text('Monday and Thursday at 8:00\u00A0AM and 3:20\u00A0PM'),
      findsOneWidget,
    );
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
          'Dose times\n'
          'On the other device: 8:00\u00A0AM and 6:00\u00A0PM\n'
          'Here: 8:00\u00A0AM and 12:00\u00A0PM',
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
      await tapAndSettle(tester, find.text('Save as new'));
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
      expect(find.textContaining('the default reminder time'), findsOneWidget);
      await tester.tap(find.text('Morning'));
      await tester.pumpAndSettle();
      expect(find.text("You'll get one at each dose time."), findsOneWidget);

      service.status.value = const ReminderStatus(planned: 1, isBlocked: true);
      await tester.pumpAndSettle();
      expect(find.text('Blocked'), findsOneWidget);
      expect(
        find.textContaining('allow notifications for ParkiWell'),
        findsOneWidget,
      );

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
      expect(find.text('Incomplete'), findsOneWidget);
      expect(find.textContaining("couldn't be set"), findsOneWidget);
    });

    testWidgets('open their page, and the form stays', (tester) async {
      await open(tester, const EditScheduleScreen());
      await tester.enterText(name, 'Levodopa');
      await tester.tap(find.text('Medication reminders'));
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
    for (final group in ['Dose times', 'Repeat', 'Review']) {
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
