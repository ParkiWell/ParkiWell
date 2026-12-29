import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/today_plan.dart';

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
    int movementGoal = 4,
    int speechGoal = 4,
    DateTime? now,
  }) => TodayPlan.build(
    schedule: schedule,
    scheduleIds: ids ?? [for (var i = 0; i < schedule.length; i++) 'm$i'],
    medicationEvents: events,
    log: log,
    recoverySessions: sessions,
    movementGoal: movementGoal,
    speechGoal: speechGoal,
    focus: focus,
    now: now ?? at(9),
  );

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

    test('a dose of a deleted medication stays visible and fixed', () {
      final today = plan(events: [event('gone', at(8))]);
      final dose = today.doses.firstWhere((dose) => dose.scheduleId == 'gone');
      expect(dose.name, 'Levodopa');
      expect(dose.canChange, isFalse);
    });

    test('an evening dose carries over for a few hours after midnight', () {
      final schedule = [
        ['Levodopa', '', 'Every Tuesday', '23:00'],
      ];
      final night = plan(schedule: schedule, now: at(0, 30));
      final step = night.nextStepAt(at(0, 30)) as TakeDoseStep;
      expect(step.slot, at(23, 0, 22));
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
      final step = today.nextStepAt(at(0, 10)) as TakeDoseStep;
      expect(step.slot, at(0, 30));
    });
  });

  group('next step', () {
    test('the dose whose time passed last comes first', () {
      final now = plan().nextStepAt(at(13, 30)) as TakeDoseStep;
      expect(now.slot, at(13, 30));
      final before = plan().nextStepAt(at(13)) as TakeDoseStep;
      expect(before.slot, at(8));
    });

    test('doses due at one time are taken together', () {
      final today = plan(
        schedule: [
          levodopa,
          ['Rasagiline', '', 'Everyday', '08:00'],
        ],
      );
      final step = today.nextStepAt(at(7, 30)) as TakeDoseStep;
      expect(step.doses.map((dose) => dose.name), ['Levodopa', 'Rasagiline']);
    });

    test('a far dose leaves the lead to the focus', () {
      final today = plan(
        events: [event('m0', at(8))],
        focus: {CareFocus.medications, CareFocus.movement},
      );
      expect(today.nextStepAt(at(9)), isA<PracticeStep>());
      expect(today.nextStepAt(at(12, 45)), isA<TakeDoseStep>());
    });

    test('with the focus finished Home waits for the next dose', () {
      final today = plan(events: [event('m0', at(8))]);
      final step = today.nextStepAt(at(9)) as WaitStep;
      expect(step.next.single.slot, at(13, 30));
    });

    test('a dose without a time follows the timed doses', () {
      final today = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
        ],
      );
      expect((today.nextStepAt(at(9)) as TakeDoseStep).slot, at(8));
      final later = plan(
        schedule: [
          ['Vitamin D', '', 'Everyday'],
          levodopa,
        ],
        events: [event('m1', at(8))],
      );
      expect((later.nextStepAt(at(9)) as TakeDoseStep).slot, isNull);
    });

    test('a new person is asked for a first medication', () {
      final today = plan(schedule: const [], focus: const {});
      expect(today.nextStepAt(at(9)), isA<AddMedicationStep>());
    });

    test('someone who tracks only symptoms is not asked for one', () {
      final today = plan(schedule: const [], focus: {CareFocus.symptoms});
      expect(today.nextStepAt(at(9)), isA<LogSymptomStep>());
    });

    test('a logged symptom and a session finish those focuses', () {
      final today = plan(
        schedule: const [],
        focus: {CareFocus.symptoms, CareFocus.movement, CareFocus.speech},
        log: const [
          ['08:10, 23 December 2026', 'Tremor', 'Mild'],
        ],
        sessions: [session(at(8, 30), 'physical')],
      );
      final step = today.nextStepAt(at(9)) as PracticeStep;
      expect(step.isSpeech, isTrue);
    });

    test('a reached weekly goal asks for no more practice', () {
      final today = plan(
        schedule: const [],
        focus: {CareFocus.movement},
        movementGoal: 1,
        sessions: [session(at(10, 0, 21), 'physical')],
      );
      expect(today.nextStepAt(at(9)), isA<AllDoneStep>());
    });

    test('a finished day names the first dose of tomorrow', () {
      final today = plan(
        events: [
          event('m0', at(8)),
          event('m0', at(13, 30), status: 'skipped'),
        ],
      );
      final step = today.nextStepAt(at(20)) as AllDoneStep;
      expect(step.dosesTaken, 1);
      expect(step.dosesSkipped, 1);
      expect(step.firstTomorrow, at(8, 0, 24));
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
      events: [event('m0', at(8, 0, 21)), event('m0', at(8, 0, 20))],
      sessions: [
        session(at(10, 0, 20), 'physical'),
        session(at(10, 0, 21), 'physical'),
      ],
    );
    expect(today.movement.done, 1);
    expect(today.doseWeek, hasLength(7));
    expect(today.doseWeek.first.taken, 1);
    expect(today.doseWeek.first.planned, 2);
    expect(today.doseWeek.last.taken, 0);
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
