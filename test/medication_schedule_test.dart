import 'dart:convert';

import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/medication_schedule.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/today_plan.dart';

/// What a medication asks for on a day before, on, and after a change of its
/// schedule.
void main() {
  // Tuesday, December 29, 2026.
  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime(2026, 12, day, hour, minute);

  MedicationRow medication(
    String times, {
    String days = 'Everyday',
    DateTime? since,
  }) => MedicationRow.of(
    name: 'Levodopa',
    details: '1 tablet',
    days: days,
    times: times,
    startsAt: since,
  );

  MedicationRow change(
    MedicationRow row,
    String times, {
    required DateTime from,
    String? days,
  }) => changedMedication(
    row,
    name: row.name,
    details: row.details,
    days: days ?? row.days,
    times: times,
    from: from,
  );

  List<DateTime> slots(MedicationRow row, int day) =>
      MedicationSchedule.read(row).slotsOn(at(day, 0)).toList();

  group('a change of the times', () {
    final row = medication('08:00,20:00', since: at(1, 7));

    test('that starts tomorrow leaves today as it is', () {
      final changed = change(row, '09:00,21:00', from: at(30, 0));
      expect(slots(changed, 29), [at(29, 8), at(29, 20)]);
      expect(slots(changed, 30), [at(30, 9), at(30, 21)]);
      expect(changed.startsAt, at(1, 7));
    });

    test('that starts today asks for no dose before it', () {
      final changed = change(row, '08:30,21:00', from: at(29, 8, 31));
      expect(slots(changed, 28), [at(28, 8), at(28, 20)]);
      expect(slots(changed, 29), [at(29, 8), at(29, 21)]);
    });

    test('that is taken back leaves one schedule', () {
      final changed = change(row, '09:00', from: at(30, 0));
      expect(change(changed, '08:00,20:00', from: at(30, 0)), row);
    });

    test('twice before it starts keeps the last one', () {
      final first = change(row, '09:00', from: at(30, 0));
      final second = change(first, '10:00', from: at(30, 0));
      expect(second.earlier, hasLength(1));
      expect(slots(second, 29), [at(29, 8), at(29, 20)]);
      expect(slots(second, 30), [at(30, 10)]);
    });

    test('and the same times in another order are no change', () {
      final changed = change(row, '20:00, 08:00', from: at(30, 0));
      expect(changed.earlier, isEmpty);
    });

    test('of the days applies to its own days only', () {
      final changed = change(
        row,
        row.times,
        days: 'Every Wednesday',
        from: at(30, 0),
      );
      expect(slots(changed, 28), hasLength(2));
      expect(slots(changed, 30), hasLength(2));
      expect(slots(changed, 31), isEmpty);
    });

    test('from set times to none adds no second dose to the day', () {
      final changed = change(row, '', from: at(29, 8, 1));
      final schedule = MedicationSchedule.read(changed);
      expect(schedule.slotsOn(at(29, 0)), [at(29, 8)]);
      expect(schedule.hasAnytimeOn(at(28, 0)), isFalse);
      expect(schedule.hasAnytimeOn(at(30, 0)), isTrue);
    });

    test('of a medication without dates is known from then on', () {
      final old = medication('08:00');
      expect(MedicationSchedule.read(old).knownSince, isNull);
      final changed = change(old, '09:00', from: at(30, 0));
      expect(changed.startsAt, isNull);
      expect(MedicationSchedule.read(changed).knownSince, at(30, 0));
      expect(slots(changed, 29), [at(29, 8)]);
    });

    test('many times keeps the newest ones and forgets the start', () {
      var changed = row;
      for (var i = 0; i < 40; i++) {
        changed = change(
          changed,
          '08:${10 + i}',
          from: DateTime(2027, 1, 1 + i),
        );
      }
      expect(changed.earlier, hasLength(20));
      expect(changed.startsAt, isNull);
      final schedule = MedicationSchedule.read(changed);
      expect(schedule.knownSince, changed.earlier.first.until);
      expect(schedule.slotsOn(DateTime(2027, 2, 9)), [
        DateTime(2027, 2, 9, 8, 49),
      ]);
    });
  });

  test('a medication with many changes still fits in the account', () {
    String times(int minute) => [
      for (var hour = 10; hour < 34; hour++)
        '${(hour % 24).toString().padLeft(2, '0')}:$minute',
    ].join(',');
    const days = 'Every Monday, Tuesday, Wednesday, Thursday, Friday, Saturday';
    var row = MedicationRow.of(
      name: 'M' * 120,
      details: 'D' * 500,
      days: days,
      times: times(10),
    );
    for (var i = 1; i < 40; i++) {
      row = changedMedication(
        row,
        name: row.name,
        details: row.details,
        days: days,
        times: times(10 + i),
        from: DateTime(2027, 1, i, 8, 15, 0, 123, 456),
      );
    }
    expect(jsonEncode(row.toPayload()).length, lessThan(9000));
  });

  test('the same medication on two devices keeps the longer past', () {
    final old = medication('08:00');
    final first = medication('08:00', since: at(1, 7));
    final second = medication('08:00', since: at(20, 7));
    expect(reachesFurtherBack(first, second), isTrue);
    expect(reachesFurtherBack(second, first), isFalse);
    expect(reachesFurtherBack(first, first), isFalse);
    // A medication of an earlier version is older than its date can say.
    expect(reachesFurtherBack(second, old), isFalse);
    expect(reachesFurtherBack(old, second), isFalse);
    final changed = change(medication('07:00'), '08:00', from: at(29, 0));
    expect(reachesFurtherBack(changed, old), isTrue);
    expect(reachesFurtherBack(old, changed), isFalse);
  });

  group('a stopped medication', () {
    final row = medication('08:00,20:00', since: at(1, 7));
    final stopped = stoppedMedication(row, at(29, 12));

    test('keeps its past and asks for nothing more', () {
      expect(slots(stopped, 28), hasLength(2));
      expect(slots(stopped, 29), [at(29, 8)]);
      expect(slots(stopped, 30), isEmpty);
      expect(stopped.isStopped, isTrue);
    });

    test('keeps its end when it is stopped again', () {
      expect(stoppedMedication(stopped, at(31, 12)), stopped);
    });

    test('that starts again has no doses in between', () {
      final again = restartedMedication(stopped, at(31, 19, 30));
      expect(again.endsAt, isNull);
      expect(slots(again, 29), [at(29, 8)]);
      expect(slots(again, 30), isEmpty);
      expect(slots(again, 31), [at(31, 20)]);
      expect(MedicationSchedule.read(again).slotsOn(DateTime(2027, 1, 1)), [
        DateTime(2027, 1, 1, 8),
        DateTime(2027, 1, 1, 20),
      ]);
    });

    test('that starts again at once is what it was', () {
      expect(restartedMedication(stopped, at(29, 12, 5)), row);
      expect(restartedMedication(row, at(29, 12, 5)), row);
    });

    test('can be edited, and applies the change when it starts again', () {
      final edited = change(stopped, '09:00', from: at(30, 0));
      expect(edited.endsAt, stopped.endsAt);
      expect(slots(edited, 28), hasLength(2));
      expect(slots(edited, 31), isEmpty);
      final again = restartedMedication(edited, at(31, 7));
      expect(slots(again, 29), [at(29, 8)]);
      expect(slots(again, 31), [at(31, 9)]);
    });

    test('sets no reminders, and sets them after it starts again', () {
      int reminders(MedicationRow row) =>
          MedicationReminderService.planReminderSlots(
            [row],
            const TimeOfDay(hour: 9, minute: 0),
            at(29, 12),
          ).length;
      final past = stoppedMedication(row, DateTime(2020));
      expect(reminders(row), 14);
      expect(reminders(past), 0);
      // After a flight to the west, the local time of the stop is ahead.
      expect(reminders(stoppedMedication(row, DateTime(2100))), 0);
      expect(reminders(restartedMedication(past, at(31, 7))), 14);
    });

    test('is not asked for on Home and stays in the chart', () {
      TodayPlan planAt(DateTime now) => TodayPlan.build(
        schedule: [stopped],
        scheduleIds: const ['a'],
        doses: DoseLog.empty,
        symptoms: const [],
        recoverySessions: const [],
        movementGoal: 0,
        speechGoal: 0,
        now: now,
      );
      // At 9:00 AM the local time of the stop is still ahead, as it can be after
      // a flight to the west.
      for (final hour in [9, 13]) {
        final plan = planAt(at(29, hour));
        expect(plan.doses, isEmpty);
        expect(plan.medicationSlotAt(at(29, hour)), isA<NoMedications>());
      }
      final days = doseDays(
        schedule: [stopped],
        scheduleIds: const ['a'],
        doses: DoseLog.empty,
        first: at(27, 0),
        count: 5,
        now: at(31, 9),
      );
      expect([for (final day in days) day.doses.length], [2, 2, 1, 0, 0]);
    });

    test('has no dose to come after a flight to the west', () {
      // The stop at 10:00 AM tomorrow has already happened, in another time
      // zone.
      final now = at(29, 18);
      for (final times in ['08:00', '']) {
        final schedule = [
          stoppedMedication(medication(times, since: at(1, 7)), at(30, 10)),
          medication('20:00', since: at(1, 7)),
        ];
        final plan = TodayPlan.build(
          schedule: schedule,
          scheduleIds: const ['stopped', 'other'],
          doses: DoseLog.empty,
          symptoms: const [],
          recoverySessions: const [],
          movementGoal: 0,
          speechGoal: 0,
          now: now,
        );
        expect(plan.nextLaterDose!.at, at(30, 20));
        final late = [
          for (final day in plan.doseWeek)
            for (final dose in day.doses)
              if (dose.scheduleId == 'stopped') day.day.day,
        ];
        // The gaps of the past stay, and today has the one that was due.
        expect(late, times.isEmpty ? [28] : [28, 29]);
        expect(
          laterDose(
            schedule: schedule,
            scheduleIds: const ['stopped', 'other'],
            doses: DoseLog.empty,
            now: now,
            scheduleId: 'stopped',
          ),
          isNull,
        );
      }
    });
  });

  group('the start of a schedule', () {
    test('reaches an hour back for a dose that is due now', () {
      expect(scheduleStart(at(29, 15), times: '14:30'), at(29, 14));
      expect(scheduleStart(at(29, 0, 20), times: '23:30'), at(28, 23, 20));
    });

    test('without a set time stays on its day', () {
      expect(scheduleStart(at(29, 15), times: ''), at(29, 14));
      expect(scheduleStart(at(29, 0, 20), times: ''), at(29, 0));

      final stopped = stoppedMedication(
        medication('', since: at(1, 7)),
        at(20, 12),
      );
      final again = restartedMedication(stopped, at(29, 0, 20));
      bool isAskedOn(int day) =>
          MedicationSchedule.read(again).hasAnytimeOn(at(day, 0));
      expect(
        [
          for (final day in [19, 28, 29]) isAskedOn(day),
        ],
        [true, false, true],
      );
    });

    test('comes after a dose that is already recorded', () {
      expect(
        scheduleStart(at(29, 8, 40), times: '', lastRecorded: at(29, 8)),
        at(29, 8, 1),
      );
      expect(
        scheduleStart(at(29, 15), times: '', lastRecorded: at(29, 8)),
        at(29, 14),
      );
    });
  });

  test('a medication that is taken as needed has no planned dose', () {
    final row = medication('', days: MedicationRow.asNeeded, since: at(1, 7));
    expect(row.isAsNeeded, isTrue);
    expect(medication('').isAsNeeded, isFalse);
    // Times from before the change stay with the medication and mean nothing.
    for (final rescue in [row, medication('08:00', days: 'as needed')]) {
      expect(slots(rescue, 29), isEmpty);
      final schedule = [rescue];
      final plan = TodayPlan.build(
        schedule: schedule,
        scheduleIds: const ['r'],
        doses: DoseLog.empty,
        symptoms: const [],
        recoverySessions: const [],
        movementGoal: 0,
        speechGoal: 0,
        now: at(29, 9),
      );
      expect(plan.doses, isEmpty);
      expect(plan.nextLaterDose, isNull);
      expect(
        [for (final day in plan.doseWeek) ...day.doses],
        isEmpty,
        reason: 'A gap in the chart would look like a missed dose.',
      );
      expect(
        MedicationReminderService.planReminderSlots(
          schedule,
          const TimeOfDay(hour: 9, minute: 0),
          at(29, 12),
        ),
        isEmpty,
      );
    }
    // Its days are stored as they are, also by a version that does not know
    // them.
    final record = row.toRecord('r');
    expect(record['days'], 'As needed');
    expect(MedicationRow.fromRecord(record), row);
  });

  test('the time that counts as a repeat follows the times of the day', () {
    expect(repeatWindowOf(''), const Duration(hours: 1));
    expect(repeatWindowOf('08:00'), const Duration(hours: 1));
    expect(repeatWindowOf('08:00,08:30'), const Duration(minutes: 15));
    expect(repeatWindowOf('08:00,09:30,20:00'), const Duration(minutes: 45));
    // From late in the evening to early on the next day.
    expect(repeatWindowOf('00:10,12:00,23:50'), const Duration(minutes: 10));
  });
}
