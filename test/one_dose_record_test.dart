import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/home/dose_question.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/services/medication_schedule.dart' show NewTimesStart;
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'stores.dart';

/// "Keep one record" says that a dose without a record is the one that is
/// recorded beside it. The app then stops asking, and it never hides a dose that
/// nobody spoke about.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton store;
  late DoseRecorder recorder;

  DateTime at(int hour, [int minute = 0, int day = 23]) =>
      DateTime(2026, 12, day, hour, minute);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = Singleton();
    store.schedule.clear();
    store.scheduleIDs.clear();
    store.medicationEvents.clear();
    recorder = DoseRecorder(settle: Duration.zero);
  });
  tearDown(() => recorder.dispose());

  void addMedication(String id, String times, {String name = 'Levodopa'}) {
    store.schedule.add([name, '', 'Everyday', if (times != '') times]);
    store.scheduleIDs.add(id);
  }

  void addTaken(
    String id,
    DateTime scheduled,
    DateTime taken, {
    String name = 'Levodopa',
  }) => store.medicationEvents.add({
    'id': 'e${store.medicationEvents.length}',
    'schedule_id': id,
    'medication_name': name,
    'scheduled_at': scheduled.toUtc().toIso8601String(),
    'taken_at': taken.toUtc().toIso8601String(),
    'status': 'taken',
  });

  List<PlannedDose> dosesAt(DateTime now) => MedicationDay.of(store, now).doses;

  /// The times that the app asks about at [now].
  List<DateTime?> open(DateTime now) => [
    for (final dose in dosesAt(now))
      if (dose.isOpen) dose.slot,
  ];

  /// Marks the open dose of [slot] as taken and answers "Keep one record".
  Future<(DoseReceipt?, List<PlannedDose>)> keepOne(
    DateTime slot,
    DateTime now,
  ) async {
    final dose = dosesAt(
      now,
    ).firstWhere((dose) => dose.isOpen && dose.slot == slot);
    final report = await recorder.save([dose], DoseMark.taken, now: now);
    expect(report!.question, isNotNull, reason: 'The app asks first.');
    return recorder.keepOne(report.question!);
  }

  test('a dose outside the schedule becomes the scheduled one', () async {
    addMedication('a', '08:00,14:00');
    addTaken('a', at(7, 50).add(const Duration(milliseconds: 1)), at(7, 50));
    expect(open(at(8, 5)), [at(8), at(14)]);

    final (kept, still) = await keepOne(at(8), at(8, 5));
    expect(kept!.doses.single.slot, at(8));
    expect(still, isEmpty);
    expect(open(at(8, 5)), [at(14)]);
    expect(
      dosesAt(at(8, 5)).where((dose) => dose.record?.taken ?? false),
      hasLength(1),
      reason: 'One dose was taken, so one is recorded.',
    );
    expect(open(at(9, 0, 24)), [at(8, 0, 24), at(14, 0, 24)]);

    expect((await undoDoses(kept)).$1.isComplete, isTrue);
    expect(open(at(8, 5)), [at(8), at(14)]);
  });

  test('new times do not ask again for the dose of the old ones', () async {
    addMedication('a', '08:00');
    addTaken('a', at(8), at(8, 5));
    await store.updateScheduleEntryById(
      'a',
      'Levodopa',
      '',
      'Everyday',
      doseTimes: '08:30',
      start: NewTimesStart.today,
      now: at(8, 40),
    );
    expect(open(at(8, 45)), [at(8, 30)]);

    final (kept, _) = await keepOne(at(8, 30), at(8, 45));
    expect(kept, isNotNull);
    expect(open(at(8, 45)), isEmpty);
    expect(open(at(20)), isEmpty);
  });

  test('a medication that was entered again takes over its dose', () async {
    addTaken('gone', at(8), at(8, 5), name: ' levodopa ');
    addMedication('b', '08:15');
    await keepOne(at(8, 15), at(8, 20));
    expect(open(at(8, 20)), isEmpty);
  });

  test('without a set time the day has its dose', () async {
    addTaken('gone', at(8), at(8, 5));
    addMedication('b', '');
    final dose = dosesAt(at(8, 10)).firstWhere((dose) => dose.isOpen);
    final report = await recorder.save([dose], DoseMark.taken, now: at(8, 10));
    await recorder.keepOne(report!.question!);
    expect(open(at(20)), isEmpty);
    expect(open(at(8, 0, 24)), [null]);
  });

  test('two doses of one schedule both stay', () async {
    addMedication('a', '08:00,12:00');
    // The morning dose was late, and the one at noon is still to be taken.
    addTaken('a', at(8), at(11, 40));
    final (kept, still) = await keepOne(at(12), at(12, 5));
    expect(kept, isNull);
    expect(still.single.slot, at(12));
    expect(open(at(12, 5)), [at(12)]);
  });

  test('a later dose is not the one that was just taken', () async {
    addMedication('b', '08:30,10:00');
    addTaken('gone', at(8), at(8, 5));
    // A tap on the later dose, long before its time.
    final (kept, _) = await keepOne(at(10), at(8, 45));
    expect(kept, isNull);
    expect(open(at(8, 45)), [at(8, 30), at(10)]);
  });

  test('one record stands for one dose', () async {
    addMedication('b', '08:00');
    addMedication('c', '08:00');
    addTaken('gone', at(8), at(8, 5));
    expect((await keepOne(at(8), at(8, 10))).$1, isNotNull);
    expect((await keepOne(at(8), at(8, 10))).$1, isNull);
    expect(open(at(8, 10)), [at(8)]);
  });

  test('the dose comes back when the other record changes', () async {
    addMedication('b', '08:15');
    addTaken('gone', at(8), at(8, 5));
    await keepOne(at(8, 15), at(8, 20));
    expect(open(at(8, 20)), isEmpty);

    await store.changeDose('e0', mark: DoseMark.skipped, now: at(8, 25));
    expect(open(at(8, 25)), [at(8, 15)]);
  });

  test('the dose can still be recorded on its own', () async {
    addMedication('b', '08:15');
    addTaken('gone', at(8), at(8, 5));
    await keepOne(at(8, 15), at(8, 20));
    final saved = await store.recordDose(
      'b',
      slot: at(8, 15),
      mark: DoseMark.taken,
      now: at(9),
      isConfirmed: true,
    );
    expect(saved.result, DoseResult.saved);
    expect(
      dosesAt(at(9)).where((dose) => dose.record?.taken ?? false),
      hasLength(2),
    );
  });

  testWidgets('Health moves on after "Keep one record"', (tester) async {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);
    addMedication('b', '00:00');
    addTaken('gone', midnight, now);
    await pumpOnPhone(tester, const Scaffold(body: ManageScreen()));
    await tester.pump(const Duration(seconds: 1));

    /// Taps and waits until a new dialog accepts touches.
    Future<void> tapAndRead(Finder finder) async {
      await tapLive(tester, finder);
      await tester.pump(kTouchSettle * 2);
    }

    final take = find.widgetWithText(ModernButton, 'Mark as taken');
    await tapAndRead(take);
    await tapAndRead(find.text('Keep one record'));
    expect(
      find.textContaining('is now linked to the scheduled'),
      findsOneWidget,
    );
    await waitInRealTime(tester, DoseRecorder.defaultSettle);
    await tester.pump(const Duration(seconds: 1));
    expect(take, findsNothing);
    expect(
      store.medicationEvents.where((event) => event['status'] == 'taken'),
      hasLength(1),
    );

    await tapAndRead(find.text('Undo'));
    expect(take, findsOneWidget);
    // The message closes on the clock that opened it.
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  });

  test('a late dose of yesterday completes no day without a dose', () {
    final now = at(0, 30, 24);
    store.schedule.add(['Levodopa', '', 'Every Wednesday', '23:00']);
    store.scheduleIDs.add('a');
    addTaken('a', at(23), at(0, 20, 24));
    final alone = MedicationDay.of(store, now);
    expect(alone.doses, hasLength(1));
    expect(alone.isRecorded, isTrue);
    expect(alone.isComplete, isFalse);
    expect((alone.takenCount, alone.recordedCount), (0, 1));

    // With a dose of its own, the day counts that one only.
    addMedication('b', '00:10', name: 'Rasagiline');
    addTaken('b', at(0, 10, 24), at(0, 10, 24), name: 'Rasagiline');
    final both = MedicationDay.of(store, now);
    expect(both.doses, hasLength(2));
    expect(both.isComplete, isTrue);
    expect((both.takenCount, both.recordedCount), (1, 2));
  });

  test('an undo from the message forgets the answer', () async {
    addMedication('a', '08:00');
    final report = await recorder.save(
      dosesAt(at(8, 5)),
      DoseMark.taken,
      now: at(8, 5),
    );
    expect(recorder.receipt, isNotNull);
    expect((await recorder.undo(report!.receipt!))!.isComplete, isTrue);
    expect(recorder.receipt, isNull);
  });

  group('one of two doses that are recorded together', () {
    final now = at(8, 10);

    List<String> names() => [
      for (final dose in dosesAt(now))
        if (dose.isOpen) dose.name,
    ];

    setUp(() {
      addMedication('b', '08:00');
      addMedication('c', '08:00', name: 'Rasagiline');
      addTaken('gone', at(8), at(8, 5));
      expect(names(), ['Levodopa', 'Rasagiline']);
    });

    List<PlannedDose> open() => [
      for (final dose in dosesAt(now))
        if (dose.isOpen) dose,
    ];

    test('opens again with the other one', () async {
      final report = await recorder.save(open(), DoseMark.taken, now: now);
      await recorder.keepOne(report!.question!);
      expect(names(), isEmpty);
      expect(
        [for (final dose in recorder.receipt!.doses) dose.name],
        ['Rasagiline'],
      );
      expect((await recorder.undo(recorder.receipt!))!.isComplete, isTrue);
      expect(names(), ['Levodopa', 'Rasagiline']);
      expect(recorder.receipt, isNull);
    });

    testWidgets('is part of the undo in the message', (tester) async {
      await pumpOnPhone(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final report = await saveDoses(
                  context,
                  recorder,
                  open(),
                  DoseMark.taken,
                  now: now,
                );
                final receipt = report!.receipt!;
                showUndoMessage(
                  messenger,
                  receipt.message(messenger.context),
                  receipt,
                );
              },
              child: const Text('Record both'),
            ),
          ),
        ),
      );
      await tapAndSettle(tester, find.text('Record both'));
      await tapAndSettle(tester, find.text('Keep one record'));
      expect(
        find.text('Rasagiline marked as taken at 8:10\u00A0AM'),
        findsOneWidget,
      );
      expect(names(), isEmpty);
      await tapAndSettle(tester, find.text('Undo'));
      expect(names(), ['Levodopa', 'Rasagiline']);
    });

    testWidgets('leaves nothing to undo after the undo of the message', (
      tester,
    ) async {
      DoseReport? report;
      await pumpOnPhone(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => report = await saveDoses(
                context,
                recorder,
                open(),
                DoseMark.taken,
                now: now,
              ),
              child: const Text('Record both'),
            ),
          ),
        ),
      );
      await tapAndSettle(tester, find.text('Record both'));
      await tapAndSettle(tester, find.text('Keep one record'));
      expect(recorder.receipt!.kept, isNotNull);
      await tester.runAsync(() => recorder.undo(report!.receipt!));
      expect(names(), ['Levodopa', 'Rasagiline']);
      expect(recorder.receipt, isNull);
    });
  });

  testWidgets('a failed undo of "Keep one record" says so', (tester) async {
    final now = DateTime.now();
    addMedication('b', '00:00');
    addTaken('gone', DateTime(now.year, now.month, now.day), now);
    await pumpOnPhone(tester, const Scaffold(body: ManageScreen()));
    await tester.pump(const Duration(seconds: 1));
    await tapLive(tester, find.widgetWithText(ModernButton, 'Mark as taken'));
    await tester.pump(kTouchSettle * 2);
    await tapLive(tester, find.text('Keep one record'));
    await tester.pump(kTouchSettle * 2);

    FullStore.install(refused: 'mutations');
    await tapAndSettle(tester, find.text('Undo'));
    expect(find.textContaining("Couldn't undo."), findsOneWidget);
    expect(
      store.medicationEvents.where((event) => event['status'] == 'taken'),
      hasLength(1),
    );
  });
}
