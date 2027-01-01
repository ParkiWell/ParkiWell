import 'dart:math';

import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/record_dose_sheet.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/medication_schedule.dart' show NewTimesStart;
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stores.dart';

/// The rules for recording, correcting, clearing, and undoing a dose.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton store;
  late DoseRecorder recorder;

  // A Wednesday.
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

  void addMedication(String id, [String times = '', String name = '']) {
    store.schedule.add([
      name.isEmpty ? id : name,
      '',
      'Everyday',
      if (times.isNotEmpty) times,
    ]);
    store.scheduleIDs.add(id);
  }

  List<PlannedDose> dosesAt(DateTime now) => MedicationDay.of(store, now).doses;

  DateTime? time(Map<String, dynamic> event, String field) =>
      DateTime.tryParse('${event[field]}')?.toLocal();

  /// Status, scheduled time, and time taken of each event.
  List<(Object?, DateTime?, DateTime?)> stored() => [
    for (final event in store.medicationEvents)
      (event['status'], time(event, 'scheduled_at'), time(event, 'taken_at')),
  ];

  group('recording', () {
    test('a scheduled dose keeps its time and gets the time taken', () async {
      addMedication('Levodopa', '08:00');
      final report = await recorder.save(
        dosesAt(at(9)),
        DoseMark.taken,
        now: at(9, 15),
      );
      expect(report!.isComplete, isTrue);
      expect(stored(), [('taken', at(8), at(9, 15))]);
      expect(
        store.medicationEvents.single.keys.toSet(),
        {
          'id',
          'schedule_id',
          'medication_name',
          'scheduled_at',
          'taken_at',
          'status',
          'scheduled_local',
          'client_updated_at',
        },
        reason: 'The account stores these fields and ignores others.',
      );
    });

    test('a second answer to the same open dose adds nothing', () async {
      addMedication('Levodopa', '08:00');
      final open = dosesAt(at(9));
      await recorder.save(open, DoseMark.taken, now: at(9));
      final again = await recorder.save(open, DoseMark.skipped, now: at(9, 30));
      expect(again!.refused.keys, [DoseResult.alreadyRecorded]);
      expect(again.receipt, isNull);
      expect(stored(), [('taken', at(8), at(9))]);
    });

    test('two taps at once make one record, from any screen', () async {
      addMedication('Vitamin D');
      final open = dosesAt(at(9));
      final other = DoseRecorder();
      addTearDown(other.dispose);
      final reports = await Future.wait([
        recorder.save(open, DoseMark.taken, now: at(9)),
        recorder.save(open, DoseMark.taken, now: at(9)),
        other.save(open, DoseMark.taken, now: at(9)),
      ]);
      expect(store.medicationEvents, hasLength(1));
      expect(reports[1], isNull);
      expect(reports[2]!.refused, isNotEmpty);
    });

    test('an answer keeps the recorder closed until it has settled', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '09:00');
      final slow = DoseRecorder(settle: const Duration(milliseconds: 60));
      addTearDown(slow.dispose);
      final [first, second] = dosesAt(at(9));

      await slow.save([first], DoseMark.taken, now: at(9));
      expect(slow.isSettling, isTrue);
      expect(await slow.save([second], DoseMark.taken, now: at(9)), isNull);
      expect(store.medicationEvents, hasLength(1));

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(slow.isSettling, isFalse);
      expect(await slow.save([second], DoseMark.taken, now: at(9)), isNotNull);
      expect(store.medicationEvents, hasLength(2));
    });

    test('Undo and a refused answer open the recorder at once', () async {
      addMedication('Levodopa', '08:00');
      final slow = DoseRecorder();
      addTearDown(slow.dispose);
      await slow.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      expect((await slow.undo(slow.receipt!))!.isComplete, isTrue);
      expect(slow.isSettling, isFalse);

      final refused = await slow.save(
        dosesAt(at(9)),
        DoseMark.taken,
        now: at(9),
        takenAt: at(10),
      );
      expect(refused!.refused.keys, [DoseResult.futureTime]);
      expect(slow.isSettling, isFalse);
    });

    test('one more dose outside the schedule is a separate record', () async {
      addMedication('Vitamin D');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      const another = PlannedDose(scheduleId: 'Vitamin D', name: 'Vitamin D');

      final tooSoon = await recorder.save(
        [another],
        DoseMark.taken,
        now: at(9, 5),
      );
      expect(tooSoon!.receipt, isNull);
      expect(tooSoon.question!.takenNearby, {
        another: (at: at(9), details: ''),
      });
      final skipped = await recorder.save(
        [another],
        DoseMark.skipped,
        now: at(9, 5),
      );
      expect(skipped!.isComplete, isTrue);
      final again = await recorder.save(
        [another],
        DoseMark.skipped,
        now: at(9, 9),
      );
      expect(again!.refused.keys, [DoseResult.recordedNearby]);
      expect(again.refusal, contains('within 10 minutes'));
      await recorder.undo(recorder.receipt!);
      expect(store.medicationEvents, hasLength(2));

      final later = await recorder.save(
        [another],
        DoseMark.taken,
        now: at(14),
        takenAt: at(13),
      );
      expect(later!.isComplete, isTrue);
      expect(
        [
          for (final (status, _, taken) in stored())
            if (status == 'taken') taken,
        ],
        [at(9), at(13)],
      );
      expect(dosesAt(at(14)), hasLength(2));
    });

    test('an unscheduled dose does not answer a scheduled one', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(
        const [PlannedDose(scheduleId: 'Levodopa', name: 'Levodopa')],
        DoseMark.taken,
        now: at(9),
        takenAt: at(8),
      );
      final doses = dosesAt(at(9));
      expect(doses, hasLength(2));
      expect(doses.where((dose) => dose.isOpen).single.slot, at(8));
      expect(doses.singleWhere((dose) => !dose.isOpen).slot, isNull);
    });

    test('a time in the future is refused', () async {
      addMedication('Levodopa', '08:00');
      final report = await recorder.save(
        dosesAt(at(7)),
        DoseMark.taken,
        now: at(7),
        takenAt: at(7, 1),
      );
      expect(report!.refused.keys, [DoseResult.futureTime]);
      expect(store.medicationEvents, isEmpty);
    });

    test('a group names what was and what was not saved', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '08:00');
      final both = dosesAt(at(9));
      store.schedule.removeLast();
      store.scheduleIDs.removeLast();

      final report = await recorder.save(both, DoseMark.taken, now: at(9));
      expect(report!.isComplete, isFalse);
      expect(report.receipt!.names, 'Levodopa');
      expect(
        report.refusal,
        "The record for Rasagiline is no longer available, so it wasn't "
        'changed.',
      );
      expect(store.medicationEvents, hasLength(1));
    });
  });

  group('a dose without a set time', () {
    PlannedDose openOn(int day, DateTime now) => doseDays(
      schedule: store.schedule,
      scheduleIds: store.scheduleIDs,
      doses: store.doses,
      first: at(0, 0, day),
      count: 1,
      now: now,
    ).single.doses.singleWhere((dose) => dose.isOpen);

    setUp(() {
      store.schedule.add(
        MedicationRow.of(
          name: 'Vitamin D',
          details: '',
          days: 'Everyday',
          times: '',
          startsAt: at(0, 0, 18),
        ),
      );
      store.scheduleIDs.add('v');
    });

    test('has another key on each day', () {
      final [first, second] = [openOn(20, at(9)), openOn(21, at(9))];
      expect(first.day, at(0, 0, 20));
      expect(first.key, isNot(second.key));
      expect(openOn(20, at(10)).key, first.key);
    });

    test('is skipped on its own day', () async {
      final open = openOn(20, at(17, 6));
      await recorder.save([open], DoseMark.skipped, now: at(17, 6));
      final record = store.doses.all.single.record;
      expect(record.scheduledAt.day, 20);
      // A time that is no whole minute is outside the schedule for every
      // version of the app.
      expect(record.slot, isNull);
      expect(dosesAt(at(17, 6)).single.isOpen, isTrue);

      final again = await recorder.save([open], DoseMark.skipped, now: at(18));
      expect(again!.refused.keys, [DoseResult.alreadyRecorded]);
    });

    test('is taken on its own day, also shortly after midnight', () async {
      await recorder.save(
        [openOn(20, at(17))],
        DoseMark.taken,
        now: at(17),
        takenAt: at(9, 0, 20),
      );
      await recorder.save([openOn(22, at(0))], DoseMark.taken, now: at(0));
      expect(
        [
          for (final dose in store.doses.all)
            (dose.record.scheduledAt.day, dose.record.takenAt),
        ],
        [(20, at(9, 0, 20)), (22, at(0))],
      );
      expect(dosesAt(at(1)).single.isOpen, isTrue);
    });
  });

  group('an unscheduled dose', () {
    List<(DateTime?, bool)> dayOf(String id) => [
      for (final dose in dosesOfMedication(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        scheduleId: id,
        day: at(0),
        now: at(21),
      ))
        if (!dose.isOpen) (dose.at, dose.isUnscheduled),
    ];
    Future<DoseWrite> take(
      String id,
      DateTime taken, {
      DateTime? slot,
      bool isConfirmed = true,
    }) => store.recordDose(
      id,
      mark: DoseMark.taken,
      now: at(21),
      takenAt: taken,
      slot: slot,
      isConfirmed: isConfirmed,
    );

    test('is one beside the scheduled doses of its day', () async {
      addMedication('Levodopa', '08:00,17:00');
      await take('Levodopa', at(17, 5), slot: at(17));
      await take('Levodopa', at(11));
      expect(dayOf('Levodopa'), [(at(11), true), (at(17), false)]);
    });

    test('is the second one of a day without set times', () async {
      addMedication('Vitamin D');
      await take('Vitamin D', at(17));
      await take('Vitamin D', at(8));
      expect(dayOf('Vitamin D'), [(at(8), false), (at(17), true)]);
    });

    test('is none of a medication that is taken as needed', () async {
      store.schedule.add(['Rescue', '', MedicationRow.asNeeded]);
      store.scheduleIDs.add('r');
      await take('r', at(8));
      await take('r', at(17));
      expect(dayOf('r'), [(at(8), false), (at(17), false)]);
    });

    test('is not one that stands for a scheduled dose', () async {
      addMedication('Levodopa', '08:00,17:00');
      await take('Levodopa', at(7, 50));
      final open = dosesAt(at(8, 5)).firstWhere((dose) => dose.slot == at(8));
      final report = await recorder.save([open], DoseMark.taken, now: at(8, 5));
      await recorder.keepOne(report!.question!);
      expect(dayOf('Levodopa'), [(at(7, 50), false)]);
    });

    test('is asked about within the time of a scheduled one', () async {
      addMedication('Levodopa', '08:00,14:00');
      await take('Levodopa', at(8, 5), slot: at(8));
      final near = await take('Levodopa', at(8, 20), isConfirmed: false);
      expect(near.result, DoseResult.needsConfirmation);
      expect(near.takenNearby!.at, at(8, 5));
      final later = await take('Levodopa', at(9, 6), isConfirmed: false);
      expect(later.result, DoseResult.saved);

      // Without set times nobody knows how far apart the doses are.
      addMedication('Vitamin D');
      await take('Vitamin D', at(8, 5));
      final second = await take('Vitamin D', at(8, 20), isConfirmed: false);
      expect(second.result, DoseResult.saved);
    });

    test('that was a mistake leaves nothing open', () async {
      addMedication('Levodopa', '08:00,14:00');
      await take('Levodopa', at(8, 5), slot: at(8));
      final report = await recorder.save(
        const [PlannedDose(scheduleId: 'Levodopa', name: 'Levodopa')],
        DoseMark.taken,
        now: at(8, 20),
      );
      final (kept, open) = await recorder.keepOne(report!.question!);
      expect(kept, isNull);
      expect(open, isEmpty, reason: 'Nobody planned a second dose.');
      expect(store.medicationEvents, hasLength(1));
    });
  });

  group('a second record of a medication', () {
    /// The doses of the day that have no record.
    List<PlannedDose> openAt(DateTime now) => [
      for (final dose in dosesAt(now))
        if (dose.isOpen) dose,
    ];

    test('close to the first one needs an answer, and is then saved', () async {
      addMedication('Levodopa', '08:00,08:40,20:00');
      await recorder.save(
        openAt(at(8, 30)).take(1).toList(),
        DoseMark.taken,
        now: at(8, 30),
      );
      final next = openAt(at(8, 35)).first;
      final report = await recorder.save(
        [next],
        DoseMark.taken,
        now: at(8, 35),
      );
      expect(report!.question!.takenNearby, {
        next: (at: at(8, 30), details: ''),
      });
      expect(report.isComplete, isFalse);
      expect(recorder.isSettling, isFalse);
      expect(store.medicationEvents, hasLength(1));

      final saved = await recorder.confirm(report.question!);
      expect(saved.isComplete, isTrue);
      expect(stored().last, ('taken', at(8, 40), at(8, 35)));
    });

    test('further from the first one is saved at once', () async {
      addMedication('Levodopa', '08:00,12:00');
      await recorder.save(
        openAt(at(9)).take(1).toList(),
        DoseMark.taken,
        now: at(9),
      );
      final report = await recorder.save(
        openAt(at(12)),
        DoseMark.taken,
        now: at(12),
      );
      expect(report!.isComplete, isTrue);
      expect(store.medicationEvents, hasLength(2));
    });

    test('is found by the name after a medication was entered again', () async {
      addMedication('old', '08:00', 'Levodopa');
      await recorder.save(dosesAt(at(8)), DoseMark.taken, now: at(8, 5));
      store.schedule.clear();
      store.scheduleIDs.clear();
      addMedication('new', '08:00', ' levodopa');
      final report = await recorder.save(
        openAt(at(8, 40)),
        DoseMark.taken,
        now: at(8, 40),
      );
      expect(report!.question!.takenNearby.values.single.at, at(8, 5));
    });

    test('names the dose of the first one when two medications share a '
        'name', () async {
      addMedication('regular', '08:00', 'Levodopa');
      addMedication('extended', '08:30', 'Levodopa');
      store.schedule.first[1] = '100 mg';
      store.schedule.last[1] = '25 mg, extended release';
      await recorder.save(
        openAt(at(8, 5)).take(1).toList(),
        DoseMark.taken,
        now: at(8, 5),
      );
      Future<String> details(PlannedDose dose) async {
        final report = await recorder.save(
          [dose],
          DoseMark.taken,
          now: at(8, 12),
        );
        return report!.question!.takenNearby.values.single.details;
      }

      expect(await details(openAt(at(8, 12)).single), '100 mg');
      const more = PlannedDose(scheduleId: 'regular', name: 'Levodopa');
      expect(
        (await store.recordDose(
          'regular',
          mark: DoseMark.taken,
          now: at(8, 12),
        )).takenNearby?.details,
        '100 mg',
      );
      expect(await details(more), '100 mg');

      // One name says enough when only one medication has it.
      store.schedule.removeLast();
      store.scheduleIDs.removeLast();
      expect(await details(more), isEmpty);
    });

    test('is no question for a skipped dose', () async {
      addMedication('Levodopa', '08:00,08:30');
      await recorder.save(
        openAt(at(8, 5)).take(1).toList(),
        DoseMark.taken,
        now: at(8, 5),
      );
      final report = await recorder.save(
        openAt(at(8, 10)),
        DoseMark.skipped,
        now: at(8, 10),
      );
      expect(report!.isComplete, isTrue);
    });

    test('also counts when a skipped dose becomes taken', () async {
      addMedication('Levodopa', '08:00,08:30');
      final [first, second] = dosesAt(at(8, 5));
      await recorder.save([first], DoseMark.taken, now: at(8, 5));
      await recorder.save([second], DoseMark.skipped, now: at(8, 10));
      final skipped = dosesAt(at(8, 12)).last;
      final report = await recorder.save(
        [skipped],
        DoseMark.taken,
        now: at(8, 12),
      );
      expect(report!.question!.takenNearby.values.single.at, at(8, 5));
      expect((await recorder.confirm(report.question!)).isComplete, isTrue);
      expect([for (final item in stored()) item.$1], ['taken', 'taken']);
    });

    test('does not stop the time of a record from being corrected', () async {
      addMedication('Levodopa', '08:00,08:30');
      final [first, second] = dosesAt(at(8, 5));
      await recorder.save([first], DoseMark.taken, now: at(8, 5));
      final asked = await recorder.save(
        [second],
        DoseMark.taken,
        now: at(8, 30),
      );
      expect(asked!.isComplete, isTrue);
      final report = await recorder.save(
        [dosesAt(at(8, 40)).last],
        DoseMark.taken,
        now: at(8, 40),
        takenAt: at(8, 10),
      );
      expect(report!.isComplete, isTrue);
    });

    test('taken together with others is no repeat of them', () async {
      addMedication('tablet', '08:00', 'Levodopa');
      addMedication('capsule', '08:00', 'Levodopa');
      final report = await recorder.save(
        dosesAt(at(8, 5)),
        DoseMark.taken,
        now: at(8, 5),
      );
      expect(report!.isComplete, isTrue);
      expect(store.medicationEvents, hasLength(2));
    });

    test('joins the answer it belongs to, so Undo takes back both', () async {
      addMedication('old', '08:00', 'Levodopa');
      await recorder.save(dosesAt(at(8)), DoseMark.taken, now: at(8));
      addMedication('new', '08:30', 'Levodopa');
      addMedication('other', '08:30', 'Rasagiline');
      final report = await recorder.save(
        openAt(at(8, 30)),
        DoseMark.taken,
        now: at(8, 30),
      );
      expect(report!.receipt!.names, 'Rasagiline');
      expect(report.question!.takenNearby.keys.single.name, 'Levodopa');
      await recorder.confirm(report.question!);
      expect(recorder.receipt!.doses, hasLength(2));
      expect(store.medicationEvents, hasLength(3));
      await recorder.undo(recorder.receipt!);
      expect(
        [for (final item in stored()) item.$1],
        ['taken', 'scheduled', 'scheduled'],
      );
    });

    for (final hours in [3, -3]) {
      test('is compared by its real moment, $hours hours away', () async {
        addMedication('Levodopa', '08:00,20:00');
        final moment = at(12).toUtc();
        store.medicationEvents.add({
          'id': 'x',
          'schedule_id': 'Levodopa',
          'medication_name': 'Levodopa',
          'scheduled_at': moment.toIso8601String(),
          'scheduled_local': at(12 + hours).toIso8601String(),
          'taken_at': moment.toIso8601String(),
          'status': 'taken',
          'client_updated_at': '2026-12-23T00:00:00.000Z',
        });
        Future<DoseResult> takenAt(DateTime time) async =>
            (await store.recordDose(
              'Levodopa',
              mark: DoseMark.taken,
              now: at(18),
              takenAt: time,
            )).result;
        expect(await takenAt(at(12, 5)), DoseResult.needsConfirmation);
        expect(await takenAt(at(12 + hours, 5)), DoseResult.saved);
      });
    }
  });

  group('a medication that changes', () {
    Future<String> add(String times, DateTime now) async {
      expect(
        await store.saveSchedule(
          'Levodopa',
          '',
          'Everyday',
          doseTimes: times,
          now: now,
        ),
        isNotNull,
      );
      return store.scheduleIDs.last;
    }

    Future<bool> change(
      String id,
      String times,
      DateTime now, [
      NewTimesStart start = NewTimesStart.tomorrow,
    ]) => store.updateScheduleEntryById(
      id,
      'Levodopa',
      '',
      'Everyday',
      doseTimes: times,
      start: start,
      now: now,
    );

    List<DateTime?> openSlots(DateTime now) => [
      for (final dose in dosesAt(now))
        if (dose.isOpen) dose.slot,
    ];

    test('never changes a day before today', () async {
      const times = ['08:00', '08:00,14:00', '00:30,12:00', '09:00,23:00', ''];
      const days = ['Everyday', 'Every Monday, Wednesday, Friday'];
      for (var seed = 0; seed < 30; seed++) {
        final random = Random(seed);
        store.schedule.clear();
        store.scheduleIDs.clear();
        store.medicationEvents.clear();
        String any(List<String> values) =>
            values[random.nextInt(values.length)];
        var now = DateTime(2026, 10, 20, random.nextInt(24));
        final id = (await store.saveSchedule(
          'Levodopa',
          '',
          any(days),
          doseTimes: any(times),
          now: now,
        ))!;
        Map<DateTime, String> past() => {
          for (final day in doseDays(
            schedule: store.schedule,
            scheduleIds: store.scheduleIDs,
            doses: store.doses,
            first: DateTime(now.year, now.month, now.day - 30),
            count: 30,
            now: now,
          ))
            day.day: [
              for (final dose in day.doses)
                '${dose.slot} ${day.stateOf(dose, now).name}',
            ].join(', '),
        };

        for (var step = 0; step < 20; step++) {
          now = now.add(Duration(minutes: random.nextInt(30 * 60)));
          final before = past();
          switch (random.nextInt(5)) {
            case 0:
              await store.updateScheduleEntryById(
                id,
                'Levodopa',
                '',
                any(days),
                doseTimes: any(times),
                start: NewTimesStart.values[random.nextInt(2)],
                now: now,
              );
            case 1:
              await store.stopMedication(id, now: now);
            case 2:
              await store.restartMedication(id, now: now);
            default:
              // Home also has the late dose of the evening before.
              final open = dosesAt(now).where((dose) {
                final slot = dose.slot;
                return dose.isOpen &&
                    (slot == null ||
                        (slot.day == now.day && !slot.isAfter(now)));
              });
              if (open.firstOrNull case final dose?) {
                await store.recordDose(
                  id,
                  mark: DoseMark.taken,
                  now: now,
                  slot: dose.slot,
                  isConfirmed: true,
                );
              }
          }
          expect(past(), before, reason: 'Seed $seed, step $step, $now');
        }
      }
    });

    test('by one more time does not ask for it in the past', () async {
      final id = await add('20:00', at(7, 0, 20));
      expect(
        store.asksWhenTimesStart(
          id,
          days: 'Everyday',
          doseTimes: '08:00,20:00',
          now: at(15),
        ),
        isFalse,
      );
      await change(id, '08:00,14:30,20:00', at(15));
      expect(openSlots(at(15)), [at(14, 30), at(20)]);
      expect(openSlots(at(9, 0, 24)), hasLength(3));
      // The morning was never planned, so a later time for it is not asked for
      // either.
      await change(id, '08:15,14:30,20:00', at(15, 5));
      expect(openSlots(at(15, 5)), [at(14, 30), at(20)]);
    });

    test('by one more day does not ask for a time that has passed', () async {
      final id = (await store.saveSchedule(
        'Levodopa',
        '',
        'Every Monday',
        doseTimes: '08:00',
        now: at(7, 0, 20),
      ))!;
      // December 23 is a Wednesday.
      await store.updateScheduleEntryById(
        id,
        'Levodopa',
        '',
        'Every Monday, Wednesday',
        doseTimes: '08:00',
        now: at(15),
      );
      expect(openSlots(at(15)), isEmpty);
    });

    test('shortly after midnight leaves the day before as it was', () async {
      final id = await add('08:00', at(7, 0, 20));
      await change(id, '08:00,23:30', at(0, 20));
      expect(openSlots(at(0, 20)), [at(8), at(23, 30)]);
    });

    test('by a time that moved leaves one open dose', () async {
      final id = await add('08:00', at(7, 0, 20));
      await change(id, '08:15', at(9, 5));
      expect(openSlots(at(9, 5)), [at(8, 15)]);
    });

    test('to more doses asks for none that has passed', () async {
      // At 3 PM the dose of 8:00 AM moves to 9:00 AM, and three more are added.
      final id = await add('08:00', at(7, 0, 20));
      await change(id, '09:00,11:00,13:00,20:00', at(15));
      expect(openSlots(at(15)), [at(8), at(20)]);
      expect(openSlots(at(9, 0, 24)), hasLength(4));
    });

    test('from any time to set times asks for no time that passed', () async {
      final id = await add('', at(7, 0, 20));
      await change(id, '08:00,12:00,18:00', at(15));
      expect(openSlots(at(15)), [at(18)]);

      store.schedule.clear();
      store.scheduleIDs.clear();
      final other = await add('', at(7, 0, 20));
      // One dose stays one dose.
      await change(other, '08:00', at(15));
      expect(openSlots(at(15)), [at(8)]);
    });

    test('in the afternoon has no dose of this morning', () async {
      await add('08:00,12:00,14:30,18:00', at(15));
      expect(openSlots(at(15)), [at(14, 30), at(18)]);
      expect(openSlots(at(9, 0, 24)), hasLength(4));
    });

    test('its times does not ask again for a recorded dose', () async {
      for (final start in NewTimesStart.values) {
        store.schedule.clear();
        store.scheduleIDs.clear();
        store.medicationEvents.clear();
        final id = await add('08:00', at(7));
        await recorder.save(dosesAt(at(8, 5)), DoseMark.taken, now: at(8, 5));
        expect(
          store.asksWhenTimesStart(
            id,
            days: 'Everyday',
            doseTimes: '08:30',
            now: at(8, 10),
          ),
          isTrue,
        );
        await change(id, '08:30', at(8, 10), start);
        // Today can start with a later dose, and that one is asked for.
        expect(
          openSlots(at(8, 40)),
          start == NewTimesStart.today ? [at(8, 30)] : isEmpty,
          reason: start.name,
        );
        expect(openSlots(at(9, 0, 24)), [at(8, 30, 24)]);
      }
    });

    test('on another device is no change of the person here', () async {
      final id = await add('08:00', at(7));
      await recorder.save(dosesAt(at(8, 5)), DoseMark.taken, now: at(8, 5));
      // The form was opened before the other device moved the dose.
      const opened = ['Levodopa', '', 'Everyday', '07:00'];
      bool asks(String times) => store.asksWhenTimesStart(
        id,
        days: 'Everyday',
        doseTimes: times,
        opened: opened,
        now: at(8, 10),
      );
      expect(asks('07:00'), isFalse);
      expect(asks('09:00'), isTrue);
    });

    test('before any record of today applies to the whole day', () async {
      final id = await add('08:00', at(7, 0, 20));
      expect(
        store.asksWhenTimesStart(
          id,
          days: 'Everyday',
          doseTimes: '10:00',
          now: at(9),
        ),
        isFalse,
      );
      await change(id, '10:00', at(9));
      expect(openSlots(at(9)), [at(10)]);
      // Yesterday was still planned with the earlier time.
      final yesterday = doseDays(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        first: at(0, 0, 22),
        count: 1,
        now: at(9),
      ).single;
      expect(yesterday.doses.single.slot, at(8, 0, 22));
    });

    test(
      'and is added again after a deletion asks for no dose twice',
      () async {
        final id = await add('08:00,20:00', at(7));
        await recorder.save(
          [dosesAt(at(8, 5)).first],
          DoseMark.taken,
          now: at(8, 5),
        );
        await store.deleteScheduleEntryById(id);
        await add('08:00,20:00', at(8, 40));
        expect(openSlots(at(8, 40)), [at(20)]);
      },
    );

    test('only its instructions keeps the schedule and its dates', () async {
      final id = await add('08:00', at(7));
      final since = MedicationRow(store.schedule.single).startsAt;
      expect(since, at(6));
      expect(
        await store.updateScheduleEntryById(
          id,
          'Levodopa',
          '2 tablets',
          'Everyday',
          doseTimes: '08:00',
          now: at(12),
        ),
        isTrue,
      );
      final row = MedicationRow(store.schedule.single);
      expect((row.details, row.startsAt), ('2 tablets', since));
      expect(row.earlier, isEmpty);
    });

    test('can be stopped and started again', () async {
      final id = await add('08:00,20:00', at(7, 0, 20));
      expect(await store.stopMedication(id, now: at(12)), isTrue);
      final row = MedicationRow(store.schedule.single);
      expect(row.endsAt, at(12));
      expect(MedicationEntry(id, row).isStopped, isTrue);
      expect(openSlots(at(21)), isEmpty);
      expect(openSlots(at(9, 0, 24)), isEmpty);

      expect(await store.restartMedication(id, now: at(7, 30, 26)), isTrue);
      expect(openSlots(at(9, 0, 26)), [at(8, 0, 26), at(20, 0, 26)]);
      expect(MedicationRow(store.schedule.single).endsAt, isNull);
      expect(await store.stopMedication('unknown'), isFalse);
      expect(store.schedule, hasLength(1));
    });

    for (final (name, end) in <(String, Future<bool> Function(String))>[
      (
        'stopped',
        (id) => Singleton().stopMedication(id, now: DateTime(2026, 12, 23, 9)),
      ),
      ('deleted', (id) => Singleton().deleteScheduleEntryById(id)),
    ]) {
      test('to $name keeps its records open to corrections', () async {
        final id = await add('08:00', at(7));
        await recorder.save(dosesAt(at(8, 5)), DoseMark.taken, now: at(8, 5));
        expect(await end(id), isTrue);
        final dose = doseDays(
          schedule: store.schedule,
          scheduleIds: store.scheduleIDs,
          doses: store.doses,
          first: at(0),
          count: 1,
          now: at(10),
        ).single.doses.single;
        expect(dose.isDeleted, name == 'deleted');

        await recorder.save([dose], DoseMark.skipped, now: at(10));
        expect(stored(), [('skipped', at(8), null)]);
        expect((await recorder.undo(recorder.receipt!))!.isComplete, isTrue);
        expect(stored(), [('taken', at(8), at(8, 5))]);
      });
    }
  });

  group('storage that fails', () {
    test('keeps every record and schedule as it was', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '08:00');
      final open = dosesAt(at(9));
      await recorder.save([open.first], DoseMark.taken, now: at(9));
      final before = stored();
      final receipt = recorder.receipt!;
      final pending = store.pendingMutationCount;

      FullStore.install(refused: 'mutations');
      final changed = await recorder.save(
        [dosesAt(at(10)).first],
        DoseMark.skipped,
        now: at(10),
      );
      final added = await recorder.save(
        [open.last],
        DoseMark.taken,
        now: at(10),
      );
      final (undone, retry) = await undoDoses(receipt);
      for (final report in [changed!, added!, undone]) {
        expect(report.refused.keys, [DoseResult.notSaved]);
      }
      expect(added.refusal, contains('Rasagiline'));
      expect(
        undone.refusal,
        "Couldn't undo. Levodopa is still recorded as taken.",
      );
      expect(retry, isNotNull);
      expect(stored(), before);
      expect(dosesAt(at(10)).last.isOpen, isTrue);

      expect(await store.deleteScheduleEntryById('Levodopa'), isFalse);
      expect(
        await store.updateScheduleEntryById(
          'Rasagiline',
          'New',
          '',
          'Everyday',
        ),
        isFalse,
      );
      expect(await store.saveSchedule('Another', '', 'Everyday'), isNull);
      expect(
        [for (final row in store.schedule) row.first],
        ['Levodopa', 'Rasagiline'],
      );
      expect(store.pendingMutationCount, pending);

      // The same answer is accepted once there is room again.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect((await undoDoses(retry!)).$1.isComplete, isTrue);
      expect(dosesAt(at(10)).first.isOpen, isTrue);
    });

    test('a failed cache leaves the change in the queue and says so', () async {
      addMedication('Levodopa', '08:00');
      final pending = store.pendingMutationCount;
      FullStore.install(refused: 'local_cache');
      final report = await recorder.save(
        dosesAt(at(9)),
        DoseMark.taken,
        now: at(9),
      );
      expect(report!.isComplete, isTrue);
      expect(stored(), [('taken', at(8), at(9))]);
      expect(store.pendingMutationCount, pending + 1);
      expect(store.localPersistenceFailed, isTrue);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      await recorder.undo(recorder.receipt!);
      expect(store.localPersistenceFailed, isFalse);
    });
  });

  group('after a trip', () {
    /// A dose of 8:00 AM that was recorded [hours] to the west of here.
    void addFromAfar(int hours) {
      addMedication('Levodopa', '08:00');
      final moment = at(8).add(Duration(hours: hours)).toUtc();
      store.medicationEvents.add({
        'id': 'x',
        'schedule_id': 'Levodopa',
        'medication_name': 'Levodopa',
        'scheduled_at': moment.toIso8601String(),
        'scheduled_local': '2026-12-23T08:00:00.000',
        'taken_at': moment.add(const Duration(minutes: 4)).toIso8601String(),
        'status': 'taken',
        'client_updated_at': '2026-12-23T00:00:00.000Z',
      });
    }

    for (final hours in [3, -3]) {
      test('$hours hours, a recorded dose is not asked for again', () async {
        addFromAfar(hours);
        final dose = dosesAt(at(12)).single;
        expect(dose.isTaken, isTrue);
        expect(dose.record!.takenAt, at(8, 4));
        final again = await store.recordDose(
          'Levodopa',
          mark: DoseMark.taken,
          now: at(12),
          slot: at(8),
        );
        expect(again.result, DoseResult.alreadyRecorded);
        expect(store.medicationEvents, hasLength(1));
      });

      test('$hours hours, a corrected time reads as it was given', () async {
        addFromAfar(hours);
        await recorder.save(
          dosesAt(at(12)),
          DoseMark.taken,
          now: at(12),
          takenAt: at(8, 20),
        );
        final dose = dosesAt(at(12)).single;
        expect(dose.slot, at(8));
        expect(dose.record!.takenAt, at(8, 20));
        await recorder.undo(recorder.receipt!);
        expect(dosesAt(at(12)).single.record!.takenAt, at(8, 4));
      });
    }

    test('12 hours are still one dose, and 13 hours are two', () {
      addFromAfar(-12);
      expect(dosesAt(at(9)).single.isTaken, isTrue);
      store.medicationEvents.clear();
      store.schedule.clear();
      store.scheduleIDs.clear();
      addFromAfar(-13);
      expect(dosesAt(at(9)), hasLength(2));
    });

    // Tokyo is 17 hours ahead of Los Angeles.
    test('from far away, the dose of here is asked for and recorded', () async {
      addFromAfar(-17);
      var [here, afar] = dosesAt(at(9));
      expect((here.slot, here.isOpen), (at(8), true));
      expect((afar.slot, afar.record!.takenAt), (null, at(8, 4)));
      expect(
        afar.isUnscheduled,
        isFalse,
        reason: 'It was scheduled, in another time zone.',
      );

      final report = await recorder.save([here], DoseMark.taken, now: at(9));
      expect(report!.isComplete, isTrue);
      expect(store.medicationEvents, hasLength(2));
      [here, afar] = dosesAt(at(9));
      expect((here.slot, here.record!.takenAt), (at(8), at(9)));
      expect(afar.record!.id, 'x');

      // The next day still shows both.
      final past = dosesOfMedication(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        scheduleId: 'Levodopa',
        day: at(0),
        now: at(9, 0, 24),
      );
      expect(
        [for (final dose in past) (dose.slot, dose.record!.takenAt)],
        [(at(8), at(9)), (null, at(8, 4))],
      );
    });

    test('from far away, a past day keeps its answer', () async {
      addFromAfar(-17);
      final past = dosesOfMedication(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        scheduleId: 'Levodopa',
        day: at(0),
        now: at(9, 0, 24),
      );
      expect((past.single.slot, past.single.record!.id), (at(8), 'x'));
      final again = await store.recordDose(
        'Levodopa',
        mark: DoseMark.taken,
        now: at(9, 0, 24),
        slot: at(8),
      );
      expect(again.result, DoseResult.alreadyRecorded);
    });

    test('from far away, a corrected time does not answer for here', () async {
      addFromAfar(-17);
      final moment = store.medicationEvents.single['scheduled_at'];
      await recorder.save(
        [dosesAt(at(9)).last],
        DoseMark.taken,
        now: at(9),
        takenAt: at(8, 20),
      );
      final [here, afar] = dosesAt(at(9));
      expect(here.isOpen, isTrue);
      expect(afar.record!.takenAt, at(8, 20));
      final event = store.medicationEvents.single;
      expect(event['scheduled_at'], moment);
      expect(time(event, 'taken_at'), at(15, 20, 22));
    });

    test('from far away, a dose skipped there and taken here is the one of '
        'here', () async {
      addFromAfar(-17);
      store.medicationEvents.single
        ..['status'] = 'skipped'
        ..['taken_at'] = null;
      final [here, afar] = dosesAt(at(9));
      await recorder.save([afar], DoseMark.taken, now: at(9));
      expect(dosesAt(at(9)).single.record!.takenAt, at(9));
      await recorder.undo(recorder.receipt!);

      // It cannot take the place of a dose that is recorded here.
      await recorder.save([here], DoseMark.taken, now: at(9));
      final report = await recorder.save([afar], DoseMark.taken, now: at(9, 1));
      expect(report!.refused.keys, [DoseResult.recordedNearby]);
      expect(dosesAt(at(9)), hasLength(2));
    });

    test(
      'from far away, a second dose near the real time needs an answer',
      () async {
        addFromAfar(-17);
        final near = await store.recordDose(
          'Levodopa',
          mark: DoseMark.taken,
          now: at(9),
          takenAt: at(15, 6, 22),
        );
        expect(near.result, DoseResult.needsConfirmation);
        // The same medication beside itself, a quarter of an hour later.
        addMedication('other', '08:15', 'Levodopa');
        final here = await store.recordDose(
          'other',
          mark: DoseMark.taken,
          now: at(9),
          slot: at(8, 15),
        );
        expect(here.result, DoseResult.saved);
      },
    );

    test('the plan and a new record agree on every dose', () async {
      for (var seed = 0; seed < 40; seed++) {
        final random = Random(seed);
        store.schedule.clear();
        store.scheduleIDs.clear();
        store.medicationEvents.clear();
        addMedication('Levodopa', '08:00,12:00,20:00');
        final now = at(random.nextInt(24), random.nextInt(60));
        for (var i = 0; i < 6; i++) {
          final local = at(
            const [8, 12, 20][random.nextInt(3)],
            0,
            20 + random.nextInt(4),
          );
          final moment = local.add(Duration(hours: random.nextInt(41) - 20));
          final status = const [
            'taken',
            'taken',
            'skipped',
            'scheduled',
          ][random.nextInt(4)];
          store.medicationEvents.add({
            'id': 'e$i',
            'schedule_id': 'Levodopa',
            'medication_name': 'Levodopa',
            'scheduled_at': moment.toUtc().toIso8601String(),
            'scheduled_local': local.toIso8601String(),
            'taken_at': status == 'taken'
                ? moment.toUtc().toIso8601String()
                : null,
            'status': status,
            'client_updated_at': '2026-12-23T00:00:0${random.nextInt(10)}Z',
          });
        }
        final doses = [
          for (var day = 20; day < 24; day++)
            ...dosesOfMedication(
              schedule: store.schedule,
              scheduleIds: store.scheduleIDs,
              doses: store.doses,
              scheduleId: 'Levodopa',
              day: at(0, 0, day),
              now: now,
            ),
        ];
        expect(
          [for (final dose in doses) ?dose.record?.id],
          unorderedEquals([for (final dose in store.doses.all) dose.record.id]),
          reason: 'Seed $seed: each record is shown once.',
        );
        for (final dose in doses) {
          if (dose.slot?.isAfter(now) ?? true) continue;
          final count = store.doses.all.length;
          final write = await store.recordDose(
            'Levodopa',
            mark: DoseMark.taken,
            now: now,
            slot: dose.slot,
            isConfirmed: true,
          );
          expect(
            write.result,
            dose.isOpen ? DoseResult.saved : DoseResult.alreadyRecorded,
            reason: 'Seed $seed: ${dose.slot}',
          );
          if (write.change case final change?) {
            expect(store.doses.all, hasLength(count + 1));
            await store.undoDose(change);
            expect(store.doses.all, hasLength(count));
          }
        }
      }
    });

    test('a row without the local time gets the one of this device', () {
      addFromAfar(3);
      final held = store.medicationEvents.single;
      final row = {...held}..remove('scheduled_local');
      row['scheduled_at'] = '${held['scheduled_at']}'.replaceAll('Z', '+00:00');
      expect(
        keepLocalDoseTimes([row], [held]).single['scheduled_local'],
        held['scheduled_local'],
      );
      // The dose was changed on another device.
      row['scheduled_at'] = at(5).toUtc().toIso8601String();
      expect(
        keepLocalDoseTimes([row], [held]).single['scheduled_local'],
        isNull,
      );
      expect(keepLocalDoseTimes([row], const []).single, row);
    });
  });

  group('changing', () {
    test('the time of a taken dose can be corrected', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      await recorder.save(
        dosesAt(at(10)),
        DoseMark.taken,
        now: at(10),
        takenAt: at(8, 20),
      );
      expect(stored(), [('taken', at(8), at(8, 20))]);
    });

    test(
      'a corrected dose outside the schedule moves to its new day',
      () async {
        addMedication('Vitamin D');
        await recorder.save(dosesAt(at(0, 30)), DoseMark.taken, now: at(0, 30));
        await recorder.save(
          dosesAt(at(1)),
          DoseMark.taken,
          now: at(1),
          takenAt: at(23, 0, 22),
        );
        expect(dosesAt(at(1)).single.isOpen, isTrue);
        final record = doseHistory(store, 'Vitamin D').single;
        expect(record.takenAt, at(23, 0, 22));
        expect(record.scheduledAt.day, 22);
        expect(record.slot, isNull);
      },
    );

    test('a dose taken after its day stays on it with another time', () async {
      addMedication('Vitamin D');
      store.schedule[0] = MedicationRow.of(
        name: 'Vitamin D',
        details: '',
        days: 'Everyday',
        times: '',
        startsAt: at(0, 0, 18),
      );
      List<bool> isOpen() => [
        for (final day in doseDays(
          schedule: store.schedule,
          scheduleIds: store.scheduleIDs,
          doses: store.doses,
          first: at(0, 0, 22),
          count: 2,
          now: at(9),
        ))
          day.doses.single.isOpen,
      ];
      final saved = await store.recordDose(
        'Vitamin D',
        mark: DoseMark.taken,
        now: at(0, 1),
        day: at(0, 0, 22),
      );
      final id = saved.change!.eventId;
      Future<DoseResult> change(DoseMark mark, [DateTime? takenAt]) async =>
          (await store.changeDose(
            id,
            mark: mark,
            now: at(9),
            takenAt: takenAt,
          )).result;

      expect(await change(DoseMark.taken, at(0, 5)), DoseResult.saved);
      expect(isOpen(), [false, true]);
      expect(await change(DoseMark.skipped), DoseResult.saved);
      expect(await change(DoseMark.taken), DoseResult.saved);
      expect(isOpen(), [false, true]);
      expect(stored().single.$3, at(9));
      expect(await change(DoseMark.taken, at(21, 30, 22)), DoseResult.saved);
      expect(isOpen(), [false, true]);
    });

    test('a record keeps its scheduled time after the plan changes', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      store.schedule.single[3] = '10:00';

      final doses = dosesAt(at(9, 30));
      expect([for (final dose in doses) dose.slot], [at(8), at(10)]);
      await recorder.save(
        [doses.first],
        DoseMark.taken,
        now: at(9, 30),
        takenAt: at(8, 5),
      );
      expect(stored(), [('taken', at(8), at(8, 5))]);

      store.schedule.single.removeLast();
      expect(dosesAt(at(9, 30)).single.slot, at(8));
    });

    test('a record that was cleared elsewhere cannot be changed', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      final recorded = dosesAt(at(9));
      await recorder.save(recorded, DoseMark.open, now: at(9));
      final late = await recorder.save(recorded, DoseMark.skipped, now: at(9));
      expect(late!.refused.keys, [DoseResult.gone]);
      expect(stored().single.$1, 'scheduled');
    });

    test('the newest of two records for one dose is the one to edit', () async {
      addMedication('Levodopa', '08:00');
      for (final (id, stamp) in [('old', '01'), ('new', '02')]) {
        store.medicationEvents.add({
          'id': id,
          'schedule_id': 'Levodopa',
          'medication_name': 'Levodopa',
          'scheduled_at': at(8).toUtc().toIso8601String(),
          'taken_at': at(8).toUtc().toIso8601String(),
          'status': 'taken',
          'client_updated_at': '2026-12-23T00:00:$stamp.000Z',
        });
      }
      await recorder.save(dosesAt(at(9)), DoseMark.skipped, now: at(9));
      expect(dosesAt(at(9)).single.isSkipped, isTrue);
    });
  });

  group('undo', () {
    /// Saves [first], then [second], undoes it, and expects the state after
    /// [first] again.
    Future<void> check(
      (DoseMark, DateTime?) first,
      (DoseMark, DateTime?) second,
    ) async {
      addMedication('Levodopa', '08:00');
      await recorder.save(
        dosesAt(at(9)),
        first.$1,
        now: at(9),
        takenAt: first.$2,
      );
      final before = stored();
      await recorder.save(
        dosesAt(at(10)),
        second.$1,
        now: at(10),
        takenAt: second.$2,
      );
      expect(stored(), isNot(before));
      expect((await recorder.undo(recorder.receipt!))!.isComplete, isTrue);
      expect(stored(), before);
      expect(recorder.receipt, isNull);
    }

    test('restores a skip that was changed to taken', () async {
      await check((DoseMark.skipped, null), (DoseMark.taken, null));
    });
    test('restores a taken dose with its time after a skip', () async {
      await check((DoseMark.taken, at(8, 7)), (DoseMark.skipped, null));
    });
    test('restores the earlier time after a correction', () async {
      await check((DoseMark.taken, at(8, 7)), (DoseMark.taken, at(8, 40)));
    });
    test('restores a cleared record', () async {
      await check((DoseMark.taken, at(8, 7)), (DoseMark.open, null));
    });

    test('a new record is cleared, and the dose can be recorded', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      await recorder.undo(recorder.receipt!);
      expect(dosesAt(at(9)).single.isOpen, isTrue);
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      expect(stored(), [('taken', at(8), at(9))]);
    });

    test('a newer change is kept, also inside a group', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      final receipt = recorder.receipt!;

      final elsewhere = DoseRecorder();
      addTearDown(elsewhere.dispose);
      await elsewhere.save(
        [dosesAt(at(9)).first],
        DoseMark.skipped,
        now: at(9, 1),
      );
      final (report, retry) = await undoDoses(receipt);
      expect(report.refused.keys, [DoseResult.changedSince]);
      expect(report.refusal, contains('Levodopa'));
      expect(retry, isNull);
      final doses = dosesAt(at(9));
      expect(doses.first.isSkipped, isTrue);
      expect(doses.last.isOpen, isTrue);
    });

    test('an answer changed elsewhere no longer offers Undo', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      expect(recorder.receipt, isNotNull);
      await store.changeDose(
        store.medicationEvents.single['id'] as String,
        mark: DoseMark.skipped,
        now: at(9, 1),
      );
      // The store tells its listeners after the next frame.
      store.notifyListeners();
      expect(recorder.receipt, isNull);
    });

    test('works on records that came back from the account', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      final receipt = recorder.receipt!;
      final event = store.medicationEvents.single;
      store.medicationEvents
        ..clear()
        ..add({
          ...event,
          for (final field in ['scheduled_at', 'taken_at', 'client_updated_at'])
            field: '${event[field]}'.replaceAll('Z', '+00:00'),
        });
      final (report, _) = await undoDoses(receipt);
      expect(report.isComplete, isTrue);
      expect(dosesAt(at(9)).single.isOpen, isTrue);
    });
  });

  group('an earlier dose', () {
    List<DateTime?> choices(DateTime taken, {DateTime? now}) => [
      for (final dose in readDosesOfDay(
        store,
        'Levodopa',
        taken,
        now: now ?? at(12),
      ).open)
        dose.slot,
    ];

    test('can be any unrecorded dose of its day that has come up', () async {
      addMedication('Levodopa', '08:00,11:00,20:00');
      expect(choices(at(9, 15)), [at(8), at(11)]);
      await recorder.save(
        [dosesAt(at(12)).first],
        DoseMark.taken,
        now: at(12),
        takenAt: at(9, 15),
      );
      expect(choices(at(9, 15)), [at(11)]);
      expect(choices(at(9, 0, 20)), [
        at(8, 0, 20),
        at(11, 0, 20),
        at(20, 0, 20),
      ]);
    });

    test('can be from before the medication was added', () async {
      await store.saveSchedule(
        'Levodopa',
        '',
        'Everyday',
        doseTimes: '07:00,17:00',
        now: at(17, 10),
      );
      final id = store.scheduleIDs.single;
      List<DateTime?> open(DateTime taken) => [
        for (final dose in readDosesOfDay(
          store,
          id,
          taken,
          now: at(17, 10),
        ).open)
          dose.slot,
      ];
      expect(open(at(7, 30)), [at(7), at(17)]);
      expect(open(at(17, 0, 22)), [at(7, 0, 22), at(17, 0, 22)]);
      // The app itself asks for none of them.
      expect([for (final dose in dosesAt(at(17, 10))) dose.slot], [at(17)]);

      await store.recordDose(
        id,
        mark: DoseMark.skipped,
        slot: at(17, 0, 22),
        now: at(17, 10),
      );
      expect(open(at(17, 0, 22)), [at(7, 0, 22)]);
      final yesterday = doseDays(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        first: at(0, 0, 22),
        count: 1,
        now: at(17, 10),
      ).single;
      expect(yesterday.doses.single.slot, at(17, 0, 22));
      expect(yesterday.doses.single.isUnscheduled, isFalse);
    });

    test('stands beside the ones that have a record', () async {
      addMedication('Levodopa', '08:00,11:00');
      await recorder.save(
        [dosesAt(at(12)).first],
        DoseMark.skipped,
        now: at(12),
      );
      final day = readDosesOfDay(store, 'Levodopa', at(12), now: at(12));
      expect([for (final dose in day.open) dose.slot], [at(11)]);
      expect(day.recorded.single.slot, at(8));
      expect(day.recorded.single.isSkipped, isTrue);
    });

    test('of the evening can be taken after midnight', () {
      const late = TimeOfDay(hour: 0, minute: 30);
      final evening = at(23, 0, 22);
      expect(takenMoment(at(0, 0, 22), late, slot: evening), at(0, 30));
      expect(
        takenMoment(
          at(0, 0, 22),
          const TimeOfDay(hour: 22, minute: 40),
          slot: evening,
        ),
        at(22, 40, 22),
      );
      expect(takenMoment(at(0, 0, 22), late), at(0, 30, 22));
      // The nearer day counts, also many hours after the dose.
      expect(takenMoment(at(0, 0, 22), late, slot: at(17, 0, 22)), at(0, 30));
      expect(
        takenMoment(at(0, 0, 22), late, slot: at(8, 0, 22)),
        at(0, 30, 22),
      );
    });

    test('of midnight can be taken on the evening before', () {
      final midnight = at(0, 0, 22);
      DateTime taken(int hour, int minute) => takenMoment(
        midnight,
        TimeOfDay(hour: hour, minute: minute),
        slot: midnight,
      );
      expect(taken(23, 50), at(23, 50, 21));
      expect(taken(0, 0), midnight);
      expect(taken(0, 40), at(0, 40, 22));
      expect(taken(9, 0), at(9, 0, 22));
      expect(taken(13, 0), at(13, 0, 22));
    });

    test('of the morning stays on its day when it was taken at night', () {
      expect(
        takenMoment(
          at(0, 0, 22),
          const TimeOfDay(hour: 21, minute: 0),
          slot: at(8, 0, 22),
        ),
        at(21, 0, 22),
      );
    });
  });
}
