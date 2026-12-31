import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/dose_changes.dart' show readMoment;
import 'package:parkiwell/services/medication_schedule.dart'
    show restartedMedication;
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/services/today_plan.dart';

import 'symptoms.dart';

void main() {
  // A Wednesday.
  DateTime at(int hour, [int minute = 0, int day = 23]) =>
      DateTime(2026, 12, day, hour, minute);

  const levodopa = ['Levodopa', '1 tablet', 'Everyday', '08:00,13:30'];

  Map<String, dynamic> event(
    String id,
    DateTime slot, {
    String status = 'taken',
    DateTime? takenAt,
    String stamp = '',
  }) => {
    'schedule_id': id,
    'medication_name': 'Levodopa',
    'scheduled_at': slot.toUtc().toIso8601String(),
    'taken_at': status == 'taken'
        ? (takenAt ?? slot).toUtc().toIso8601String()
        : null,
    'status': status,
    'client_updated_at': stamp,
  };

  Map<String, dynamic> session(DateTime when, String type) => {
    'type': type,
    'title': 'Session',
    'completed_at': when.toIso8601String(),
  };

  TodayPlan plan({
    List<List<String>> schedule = const [levodopa],
    List<String>? ids,
    List<Map<String, dynamic>> events = const [],
    List<List<String>> log = const [],
    List<Map<String, dynamic>> sessions = const [],
    Set<CareFocus> focus = const {CareFocus.medications},
    CareFocus? first,
    int movementGoal = 4,
    int speechGoal = 4,
    DateTime? now,
  }) => TodayPlan.build(
    schedule: schedule,
    scheduleIds: ids ?? [for (var i = 0; i < schedule.length; i++) 'm$i'],
    doses: DoseLog.read(events),
    symptoms: symptomsOf(log),
    recoverySessions: sessions,
    movementGoal: movementGoal,
    speechGoal: speechGoal,
    priorities: Priorities(chosen: focus, first: first),
    now: now ?? at(9),
  );

  /// The scheduled time of the dose that [day] asks about.
  DateTime? askedAt(TodayPlan day, DateTime now) =>
      (day.medicationSlotAt(now) as DosesWaiting).moment.slot;

  group('doses of the day', () {
    test('each dose time becomes one dose with its own phase', () {
      final today = plan(events: [event('m0', at(8), takenAt: at(8, 4))]);

      expect(today.doses.map((dose) => dose.slot), [at(8), at(13, 30)]);
      expect(today.doses.first.phaseAt(at(9)), DosePhase.taken);
      expect(today.doses.first.record!.takenAt, at(8, 4));
      expect(today.doses.last.phaseAt(at(9)), DosePhase.later);
      expect(today.doses.last.phaseAt(at(12, 30)), DosePhase.due);
      expect(today.doses.last.phaseAt(at(13, 45)), DosePhase.due);
      expect(today.doses.last.phaseAt(at(13, 46)), DosePhase.overdue);
    });

    test('a medication appears only on its weekdays', () {
      final schedule = [
        ['Monday pill', '', 'Every Monday, Friday', '08:00'],
        ['Wednesday pill', '', 'Every Wednesday', '08:00'],
      ];
      expect(plan(schedule: schedule).doses.map((dose) => dose.name), [
        'Wednesday pill',
      ]);
    });

    test('repeated and unreadable times do not add doses', () {
      final today = plan(
        schedule: [
          ['Levodopa', '', 'Everyday', '08:00, 08:00,25:00,soon'],
        ],
      );
      expect(today.doses.single.slot, at(8));
    });

    test('a skipped dose keeps its outcome', () {
      final today = plan(events: [event('m0', at(8), status: 'skipped')]);
      expect(today.doses.first.phaseAt(at(9)), DosePhase.skipped);
    });

    test('a cleared answer opens the dose again', () {
      final today = plan(events: [event('m0', at(8), status: 'scheduled')]);
      expect(today.doses.first.isOpen, isTrue);
    });

    test('the newest of two events for one dose counts', () {
      final events = [
        event('m0', at(8), status: 'skipped', stamp: '2026-12-23T09:00:00Z'),
        event('m0', at(8), stamp: '2026-12-23T08:00:00Z'),
      ];
      final today = plan(events: events);
      expect(today.doses, hasLength(2));
      expect(today.doses.first.phaseAt(at(9)), DosePhase.skipped);
    });

    test('events with a cloud time offset match their dose', () {
      final stored = event('m0', at(8));
      stored['scheduled_at'] = (stored['scheduled_at'] as String).replaceAll(
        'Z',
        '+00:00',
      );
      expect(plan(events: [stored]).doses.first.isOpen, isFalse);
    });

    test('a medication without times is open until one dose is recorded', () {
      final schedule = [
        ['Vitamin D', '', 'Everyday'],
      ];
      expect(
        plan(schedule: schedule).doses.single.phaseAt(at(9)),
        DosePhase.anytime,
      );
      final taken = plan(
        schedule: schedule,
        events: [event('m0', at(7, 12)), event('m0', at(11, 40))],
        now: at(12),
      );
      expect(taken.doses, hasLength(2));
      expect(taken.doses.every((dose) => !dose.isOpen), isTrue);
    });

    test('a dose of a deleted medication stays visible', () {
      final today = plan(events: [event('gone', at(8))]);
      final dose = today.doses.firstWhere((dose) => dose.scheduleId == 'gone');
      expect(dose.name, 'Levodopa');
      expect(dose.isDeleted, isTrue);
    });

    test('an evening dose carries over for a few hours after midnight', () {
      final schedule = [
        ['Levodopa', '', 'Every Tuesday', '23:00'],
      ];
      final night = plan(schedule: schedule, now: at(0, 30));
      expect(askedAt(night, at(0, 30)), at(23, 0, 22));
      expect(night.dosesAt(at(3, 1)), isEmpty);

      final recorded = plan(
        schedule: schedule,
        events: [event('m0', at(23, 0, 22), takenAt: at(0, 31))],
        now: at(0, 40),
      );
      expect(
        recorded.dosesAt(at(9)).single.phaseAt(at(9)),
        DosePhase.taken,
        reason: 'A dose taken today belongs to the story of today.',
      );
    });

    test('a dose shortly after midnight belongs to the new day', () {
      final schedule = [
        ['Levodopa', '', 'Everyday', '00:30'],
      ];
      final today = plan(schedule: schedule, now: at(0, 10));
      expect(askedAt(today, at(0, 10)), at(0, 30));
    });
  });

  group('the medications and the practice', () {
    test('the dose whose time passed last comes first', () {
      expect(askedAt(plan(), at(13, 30)), at(13, 30));
      expect(askedAt(plan(), at(13)), at(8));
    });

    test('all doses that wait are listed in the order of the questions', () {
      final today = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
          ['Rasagiline', '', 'Everyday', '08:00'],
        ],
      );
      List<String> names(DateTime now) => [
        for (final moment in today.waitingMomentsAt(now))
          moment.doses
              .map((dose) => '${dose.name} ${dose.slot?.hour}')
              .join('+'),
      ];
      expect(names(at(9)), ['Levodopa 8+Rasagiline 8', 'Vitamin D null']);
      expect(names(at(13, 30)), [
        'Levodopa 13',
        'Levodopa 8+Rasagiline 8',
        'Vitamin D null',
      ]);
      expect(
        today.waitingMomentsAt(at(9)).first.doses,
        today.doseMomentAt(at(9))!.doses,
      );
      expect(today.laterDosesAt(at(9)).single.slot, at(13, 30));
      expect(today.laterDosesAt(at(13)), isEmpty);
    });

    test('doses due at one time are taken together', () {
      final today = plan(
        schedule: [
          levodopa,
          ['Rasagiline', '', 'Everyday', '08:00'],
        ],
      );
      final slot = today.medicationSlotAt(at(7, 30)) as DosesWaiting;
      expect(slot.moment.doses.map((dose) => dose.name), [
        'Levodopa',
        'Rasagiline',
      ]);
    });

    test('after a record the slot names the next dose', () {
      final today = plan(events: [event('m0', at(8))]);
      final slot = today.medicationSlotAt(at(9)) as NextDoseToday;
      expect(slot.next.slot, at(13, 30));
      expect(askedAt(today, at(12, 45)), at(13, 30));
    });

    test('a dose without a time follows the timed doses', () {
      final today = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
        ],
      );
      expect(askedAt(today, at(9)), at(8));
      final later = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
        ],
        events: [event('m1', at(8))],
      );
      expect(askedAt(later, at(9)), isNull);
    });

    test('doses without a time are asked about one at a time', () {
      final today = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          ['Magnesium', '', 'Everyday'],
        ],
      );
      expect(
        today.doseMomentAt(at(9))!.doses.map((dose) => dose.name),
        ['Vitamin D'],
        reason: 'Nothing says that they are taken together.',
      );
    });

    test('the next dose can be several days away', () {
      final today = plan(
        schedule: [
          ['Vitamin B12', '', 'Every Friday', '08:00'],
        ],
      );
      // December 23 is a Wednesday.
      final slot = today.medicationSlotAt(at(9)) as NoDosesToday;
      expect(slot.next!.at, at(8, 0, 25));
    });

    test('a schedule that began after its time names its first dose', () {
      TodayPlan added(String days, String times) => plan(
        schedule: [
          MedicationRow.of(
            name: 'Vitamin B12',
            details: '',
            days: days,
            times: times,
            startsAt: at(16),
          ),
        ],
        now: at(17),
      );
      LaterDose next(TodayPlan plan) =>
          (plan.medicationSlotAt(at(17)) as NoDosesToday).next!;

      final first = next(added('Every Monday, Wednesday, Friday', '08:00'));
      expect((first.at, first.isFirst), (at(8, 0, 25), true));
      // Wednesday is no day of this one, so today has no dose.
      expect(next(added('Every Friday', '08:00')).isFirst, isFalse);
      // The evening dose is the first one.
      final evening = added('Everyday', '08:00,20:00');
      expect(evening.doses.single.slot, at(20));
      expect(evening.nextLaterDose!.isFirst, isFalse);
    });

    test('a medication that was used before has no first dose', () {
      final now = at(15);
      LaterDose next(MedicationRow row, [List<Map<String, dynamic>>? events]) =>
          laterDose(
            schedule: [row],
            scheduleIds: const ['m0'],
            doses: DoseLog.read(events ?? const []),
            now: now,
          )!;
      final added = MedicationRow.of(
        name: 'Levodopa',
        details: '',
        days: 'Everyday',
        times: '08:00',
        startsAt: at(14),
      );
      expect(next(added).isFirst, isTrue);
      // It was deleted and added again, so the record has another id.
      expect(next(added, [event('old', at(8, 0, 20))]).isFirst, isFalse);

      final resumed = restartedMedication(
        MedicationRow.of(
          name: 'Levodopa',
          details: '',
          days: 'Everyday',
          times: '08:00',
          startsAt: DateTime(2025, 12),
          endsAt: at(9, 0, 20),
        ),
        now,
      );
      expect(next(resumed).at, at(8, 0, 24));
      expect(next(resumed).isFirst, isFalse);
    });

    test('a day whose only dose is a record of yesterday is complete', () {
      final taken = at(23, 50, 22);
      final today = plan(
        schedule: [
          ['Levodopa', '', 'Everyday', '00:30'],
        ],
        events: [
          event('m0', at(23, 30, 22), takenAt: taken),
          // The person said that both are one dose.
          event('m0', at(0, 30), status: 'scheduled')
            ..['taken_at'] = taken.toUtc().toIso8601String(),
        ],
      );
      expect(today.doses, isEmpty);
      final slot = today.medicationSlotAt(at(9)) as DosesComplete;
      expect((slot.taken, slot.skipped), (0, 0));
      expect(slot.next!.at, at(0, 30, 24));
    });

    test('a day with set times names the first of them', () {
      final later = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
        ],
      ).nextLaterDose!;
      expect((later.at, later.hasTime), (at(8, 0, 24), true));

      final untimed = laterDose(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
        ],
        scheduleIds: ['m0', 'm1'],
        doses: DoseLog.empty,
        scheduleId: 'm0',
        now: at(9),
      )!;
      expect((untimed.at, untimed.hasTime), (at(0, 0, 24), false));
    });

    test('a day on which a schedule began late is never called complete', () {
      final evening = [
        MedicationRow.of(
          name: 'Levodopa',
          details: '',
          days: 'Everyday',
          times: '08:00,14:00,20:00',
          startsAt: at(19),
        ),
      ];
      final taken = event('m0', at(20), takenAt: at(20));
      final listed = plan(schedule: evening, events: [taken], now: at(21));
      expect([for (final dose in listed.doses) dose.slot], [at(20)]);
      expect(listed.unlisted, {'m0'});
      final slot = listed.medicationSlotAt(at(21)) as DosesComplete;
      expect(slot.isPartial, isTrue);

      // The person has recorded the two earlier ones as well.
      final whole = plan(
        schedule: evening,
        events: [
          taken,
          event('m0', at(8), takenAt: at(8)),
          event('m0', at(14), takenAt: at(16)),
        ],
        now: at(21),
      );
      expect(whole.unlisted, isEmpty);
      expect(
        (whole.medicationSlotAt(at(21)) as DosesComplete).isPartial,
        isFalse,
      );
      expect(plan(now: at(21)).unlisted, isEmpty);
    });

    test('a day without a scheduled dose is never called complete', () {
      final asNeeded = ['Rescue', '', MedicationRow.asNeeded];
      final friday = ['Vitamin D', '', 'Every Friday', '08:00'];
      final extra = at(8, 10).add(const Duration(milliseconds: 1));
      for (final (schedule, next) in [
        ([asNeeded], null),
        ([friday], at(8, 0, 25)),
        ([asNeeded, friday], at(8, 0, 25)),
      ]) {
        final today = plan(
          schedule: schedule,
          events: [event('m0', extra, takenAt: extra)],
        );
        expect(today.doses, hasLength(1));
        final slot = today.medicationSlotAt(at(9)) as NoDosesToday;
        expect(slot.isPartial, isFalse);
        expect(slot.next?.at, next);
      }

      // The one scheduled dose of the day decides, beside another one.
      final whole = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          asNeeded,
        ],
        events: [
          event('m0', extra, takenAt: extra),
          event('m1', extra, takenAt: extra),
        ],
      ).medicationSlotAt(at(9));
      expect((whole as DosesComplete).taken, 2);
    });

    test('an open dose of a medication that was stopped keeps the day '
        'open', () {
      List<String> stopped(DateTime endsAt) => MedicationRow.of(
        name: 'Amantadine',
        details: '',
        days: 'Everyday',
        times: '08:00',
        endsAt: endsAt,
      );
      final events = [event('m0', at(8)), event('m0', at(13, 30))];
      final late = plan(schedule: [levodopa, stopped(at(9))], events: events);
      expect(late.unlisted, {'m1'});
      expect(
        (late.medicationSlotAt(at(14)) as DosesComplete).isPartial,
        isTrue,
      );
      // It was stopped before the dose of today.
      final early = plan(schedule: [levodopa, stopped(at(7))], events: events);
      expect(
        (early.medicationSlotAt(at(14)) as DosesComplete).isPartial,
        isFalse,
      );
    });

    test('a session today asks for no other one of its kind', () {
      final today = plan(
        schedule: const [],
        focus: {CareFocus.symptoms, CareFocus.movement, CareFocus.speech},
        log: const [
          ['08:10, 23 December 2026', 'Tremor', 'Mild'],
        ],
        sessions: [session(at(8, 30), 'physical')],
      );
      expect(today.wantsPractice(isSpeech: false), isFalse);
      expect(today.wantsPractice(isSpeech: true), isTrue);
    });

    test('a reached weekly goal asks for no more practice', () {
      final today = plan(
        schedule: const [],
        focus: {CareFocus.movement},
        movementGoal: 1,
        sessions: [session(at(10, 0, 21), 'physical')],
      );
      expect(today.wantsPractice(isSpeech: false), isFalse);
      expect(today.wantsPractice(isSpeech: true), isTrue);
    });

    test('a finished day names the first dose of tomorrow', () {
      final today = plan(
        events: [
          event('m0', at(8)),
          event('m0', at(13, 30), status: 'skipped'),
        ],
      );
      final slot = today.medicationSlotAt(at(20)) as DosesComplete;
      expect((slot.taken, slot.skipped), (1, 1));
      expect(slot.next!.at, at(8, 0, 24));
      expect(slot.next!.hasTime, isTrue);
    });
  });

  test('the timeline runs in time order with open doses last', () {
    final today = plan(
      schedule: [
        ['Vitamin D', '', 'Everyday'],
        levodopa,
      ],
      log: const [
        ['10:10, 23 December 2026', 'Tremor', 'Mild'],
        ['10:10, 22 December 2026', 'Yesterday', 'Mild'],
        ['not a time', 'Broken', 'Mild'],
      ],
      sessions: [session(at(11), 'physical'), session(at(11, 0, 22), 'speech')],
    );
    final items = today.timelineAt(at(9));
    expect(items.map((item) => item.at), [
      at(8),
      at(10, 10),
      at(11),
      at(13, 30),
      null,
    ]);
  });

  test('the week counts sessions and doses from Monday', () {
    final today = plan(
      events: [
        event('m0', at(8, 0, 21)),
        event('m0', at(8, 0, 20)),
        event('m0', at(13, 30, 14)),
      ],
      sessions: [
        session(at(10, 0, 20), 'physical'),
        session(at(10, 0, 21), 'physical'),
      ],
    );
    expect(today.week.movementDone, 1);
    expect(today.doseWeek, hasLength(7));
    expect(today.doseWeek.first.statesAt(at(9)), [
      DoseState.taken,
      DoseState.notRecorded,
    ]);
    expect(today.doseWeek.last.statesAt(at(9)), [
      DoseState.scheduled,
      DoseState.scheduled,
    ]);
  });

  group('the chart of a week', () {
    List<DoseState> statesOn(int day, List<Map<String, dynamic>> events) =>
        plan(events: events).doseWeek[day - 21].statesAt(at(9));

    test('keeps skipped, unrecorded, and coming doses apart', () {
      final events = [
        event('m0', at(8, 0, 22)),
        event('m0', at(13, 30, 22), status: 'skipped'),
      ];
      expect(statesOn(22, events), [DoseState.taken, DoseState.skipped]);
      // 8:00 AM has passed, and 1:30 PM is still to come.
      expect(statesOn(23, events), [
        DoseState.notRecorded,
        DoseState.scheduled,
      ]);
    });

    group('after a change of the schedule', () {
      // The week before the present one, recorded at 8:00 AM every day.
      final events = [
        for (var day = 14; day <= 22; day++) event('m0', at(8, 0, day)),
      ];
      int unrecorded(
        String days,
        String times, {
        List<int> without = const [],
      }) =>
          doseDays(
                schedule: [
                  ['Levodopa', '', days, times],
                ],
                scheduleIds: const ['m0'],
                doses: DoseLog.read([
                  for (final item in events)
                    if (!without.any(
                      (day) =>
                          item['scheduled_at'] ==
                          at(8, 0, day).toUtc().toIso8601String(),
                    ))
                      item,
                ]),
                first: at(0, 0, 14),
                count: 9,
                now: at(7),
              )
              .expand((day) => day.statesAt(at(7)))
              .where((state) => state == DoseState.notRecorded)
              .length;

      test('a new time adds no unrecorded doses to earlier days', () {
        expect(unrecorded('Everyday', '08:00'), 0);
        expect(unrecorded('Everyday', '09:00'), 0);
        expect(unrecorded('Everyday', '08:00,14:00'), 0);
        expect(unrecorded('Everyday', ''), 0);
      });

      test('a new weekday adds none either', () {
        // Saturday and Sunday have no record, and were not on the schedule.
        expect(unrecorded('Everyday', '08:00', without: [19, 20]), 0);
      });

      test('a dose that was on the schedule still shows its gap', () {
        // December 21 is a Monday, and the Monday before has a record.
        expect(unrecorded('Everyday', '08:00', without: [21]), 1);
      });

      test('a time that was removed and came back stays silent', () {
        final both = [
          for (var day = 1; day <= 7; day++) event('m0', at(8, 0, day)),
          for (var day = 8; day <= 21; day++) event('m0', at(9, 0, day)),
        ];
        final states = plan(
          schedule: const [
            ['Levodopa', '', 'Everyday', '08:00'],
          ],
          events: both,
        ).doseWeek.first.statesAt(at(7));
        expect(states, [DoseState.taken]);
      });
    });

    test('the hour that the clocks skip keeps its dose', () {
      // In the United States, 2:30 AM on March 14 is stored as 3:30 AM. The
      // schedule has no 3:30 AM, and the record still belongs to it.
      final skipped = DateTime(2027, 3, 14, 2, 30);
      final days = doseDays(
        schedule: const [
          ['Levodopa', '', 'Everyday', '02:30'],
        ],
        scheduleIds: const ['m0'],
        doses: DoseLog.read([
          event('m0', DateTime(2027, 2, 28, 2, 30)),
          event('m0', skipped),
        ]),
        first: DateTime(2027, 2, 28),
        count: 15,
        now: DateTime(2027, 3, 15, 12),
      );
      expect(days.last.doses.single.slot, skipped);
      expect(
        [for (final day in days) ...day.statesAt(DateTime(2027, 3, 15, 12))],
        // The three Sundays. The one in between has no record.
        [DoseState.taken, DoseState.notRecorded, DoseState.taken],
        reason: 'The record of the changed hour is no change of the schedule.',
      );
    });

    test('shows no gaps before the first record of a medication', () {
      expect(statesOn(21, [event('m0', at(8, 0, 22))]), isEmpty);
      expect(statesOn(22, const []), isEmpty);
      expect(statesOn(23, const []), hasLength(2));
    });

    test('a medication without times is open until its day ends', () {
      final week = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
        ],
      ).doseWeek;
      expect(week[2].statesAt(at(23, 59)), [DoseState.scheduled]);
      expect(week[2].statesAt(at(0, 0, 24)), [DoseState.notRecorded]);
      expect(week[3].statesAt(at(9)), [DoseState.scheduled]);
    });
  });

  group('a trip to another time zone', () {
    // Doses recorded in Los Angeles and in Tokyo. The device that reads them
    // is in the zone of the test run, so at least one of them has moved.
    const trips = [
      ('2026-12-23T16:00:00Z', '2026-12-23T16:04:00Z', 8, 4),
      ('2026-12-22T23:00:00Z', '2026-12-22T23:04:00Z', 8, 4),
      ('2026-12-24T06:00:00Z', '2026-12-24T06:07:00Z', 22, 7),
      ('2026-12-23T13:00:00Z', '2026-12-23T13:07:00Z', 22, 7),
    ];
    for (final (scheduled, taken, hour, minutes) in trips) {
      test('$scheduled stays the dose of $hour:00', () {
        final clock = '$hour'.padLeft(2, '0');
        // On the next day, because a dose from far away can be another one than
        // the dose of today with this time.
        final dose = dosesOfMedication(
          schedule: [
            ['Levodopa', '', 'Everyday', '$clock:00'],
          ],
          scheduleIds: const ['m0'],
          doses: DoseLog.read([
            {
              'id': 'x',
              'schedule_id': 'm0',
              'medication_name': 'Levodopa',
              'scheduled_at': scheduled,
              'scheduled_local': '2026-12-23T$clock:00:00.000',
              'taken_at': taken,
              'status': 'taken',
            },
          ]),
          scheduleId: 'm0',
          day: at(0),
          now: at(9, 0, 24),
        ).single;
        expect(dose.slot, at(hour));
        expect(dose.record!.takenAt, at(hour, minutes));
      });
    }

    test('a damaged local time is ignored', () {
      final broken = event('m0', at(8))
        ..['scheduled_local'] = '1999-01-01T08:00:00';
      expect(plan(events: [broken]).doses.first.record!.scheduledAt, at(8));
    });
  });

  test('a date that is absent, empty, or damaged reads as none', () {
    for (final value in [null, '', 'soon', 8]) {
      expect(readMoment(value), isNull);
    }
    expect(readMoment('2026-12-23T08:00:00Z'), DateTime.utc(2026, 12, 23, 8));
  });

  test('versions are compared as times and not as text', () {
    final events = [
      event(
        'm0',
        at(8),
        status: 'skipped',
        stamp: '2026-12-23T08:00:00.123400+00:00',
      ),
      event('m0', at(8), stamp: '2026-12-23T08:00:00.123Z'),
    ];
    for (final order in [events, events.reversed.toList()]) {
      expect(DoseLog.read(order).all.single.record.taken, isFalse);
    }
  });

  test('a recorded dose has the name of its day and no current details', () {
    final today = plan(
      schedule: const [
        ['Levodopa XR', '2 tablets', 'Everyday', '08:00,13:30'],
      ],
      events: [event('m0', at(8))],
    );
    expect(today.doses.first.name, 'Levodopa');
    expect(today.doses.first.details, isEmpty);
    expect(today.doses.last.name, 'Levodopa XR');
    expect(today.doses.last.details, '2 tablets');
  });

  test('a record keeps the time of an earlier schedule', () {
    final today = plan(
      events: [event('m0', at(7), takenAt: at(7, 10))],
      schedule: [
        ['Levodopa', '', 'Everyday', '08:00'],
      ],
    );
    expect(today.doses.map((dose) => dose.slot), [at(7), at(8)]);
    expect(today.doses.first.record!.takenAt, at(7, 10));
    expect(today.doses.last.isOpen, isTrue);
  });

  test('every day of a year has each dose once, also when clocks change', () {
    const times = '01:30,02:30,03:30,23:00';
    final schedule = [
      ['Levodopa', '', 'Everyday', times],
    ];
    final events = <Map<String, dynamic>>[];
    for (var day = 0; day < 365; day++) {
      final date = DateTime(2026, 1, 1 + day);
      List<PlannedDose> doses() => dosesOfMedication(
        schedule: schedule,
        scheduleIds: const ['m0'],
        doses: DoseLog.read(events),
        scheduleId: 'm0',
        day: date,
        now: date,
      );
      final open = doses();
      final slots = [for (final dose in open) dose.slot!];
      expect(slots.toSet(), hasLength(slots.length), reason: '$date');
      expect(slots.every((slot) => slot.day == date.day), isTrue);
      // An hour that the clocks skip joins the next one, so two times can be one
      // moment. Which hour that is depends on the place. In Cairo and Santiago
      // it is the one after midnight, and all four times exist on every day.
      final moments = {
        for (final (hour, minute) in const [(1, 30), (2, 30), (3, 30), (23, 0)])
          DateTime(date.year, date.month, date.day, hour, minute),
      };
      expect(slots, moments.toList(), reason: '$date');

      events.add(event('m0', slots.last));
      expect(doses().where((dose) => !dose.isOpen).single.slot, slots.last);
    }
  });

  test('the phase key changes with a phase and not with the minute', () {
    final today = plan(events: [event('m0', at(8))]);
    expect(today.phaseKeyAt(at(9)), today.phaseKeyAt(at(9, 1)));
    expect(today.phaseKeyAt(at(12, 29)), isNot(today.phaseKeyAt(at(12, 30))));
  });

  test('the countdown reads as a person would say it', () {
    final due = at(12);
    String from(int hour, [int minute = 0]) =>
        countdownText(due, at(hour, minute));
    expect(from(11, 20), 'in 40 minutes');
    expect(from(11, 59), 'in 1 minute');
    expect(from(11), 'in 1 hour');
    expect(from(10, 39), 'in 1 hour 21 minutes');
    expect(from(6), 'in about 6 hours');
    expect(from(12), 'now');
    expect(from(12, 5), 'now');
  });
}
