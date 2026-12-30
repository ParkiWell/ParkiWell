/// Works out what a person has to do today and which item comes first.
///
/// Everything here is pure: the caller passes the records and the time, and
/// gets values back. A [TodayPlan] is built once for each change of the
/// records and each new day. Questions that depend on the minute, such as
/// [TodayPlan.nextStep], are cheap enough to ask on every tick of a clock.
library;

import 'dart:math' as math;

import 'care_focus.dart';
import 'dose_changes.dart' show readMoment;
import 'dose_log.dart';
import 'home_layout.dart';
import 'medication_reminder_service.dart';
import 'practice_week.dart';
import 'record_rows.dart';
import '../utils/log_timestamp.dart';

export 'dose_log.dart';
export 'practice_week.dart' show PracticeWeek;

/// Where a dose stands at a given minute.
enum DosePhase { taken, skipped, overdue, due, later, anytime }

/// One dose of one medication on one day.
class PlannedDose {
  final String scheduleId;
  final String name;
  final String details;

  /// The local time the dose is scheduled for. A recorded dose keeps the time
  /// it was recorded with, also after the schedule changed. Null for a
  /// medication without set times and for a dose outside the schedule.
  final DateTime? slot;
  final DoseRecord? record;

  /// False when the medication was deleted after the dose was recorded. The
  /// record stays readable, and it can no longer be changed.
  final bool canChange;

  const PlannedDose({
    required this.scheduleId,
    required this.name,
    this.details = '',
    this.slot,
    this.record,
    this.canChange = true,
  });

  bool get isOpen => record == null;

  /// Identifies the dose across two plans.
  String get key =>
      '$scheduleId@${slot ?? record?.scheduledAt.toIso8601String() ?? 'any'}';

  /// How long before its time a dose counts as due.
  static const Duration leadTime = Duration(hours: 1);

  /// How long after its time a dose still counts as on time.
  static const Duration grace = Duration(minutes: 15);

  DosePhase phaseAt(DateTime now) {
    final outcome = record;
    if (outcome != null) {
      return outcome.taken ? DosePhase.taken : DosePhase.skipped;
    }
    final due = slot;
    if (due == null) return DosePhase.anytime;
    if (now.isAfter(due.add(grace))) return DosePhase.overdue;
    if (now.isBefore(due.subtract(leadTime))) return DosePhase.later;
    return DosePhase.due;
  }

  /// Where the dose belongs in the order of the day.
  DateTime? get at => slot ?? record?.takenAt ?? record?.scheduledAt;
}

/// A symptom logged today.
class SymptomMoment {
  final DateTime at;
  final String symptom;
  final String severity;

  const SymptomMoment(this.at, this.symptom, this.severity);
}

/// A practice session finished today.
class PracticeMoment {
  final DateTime at;
  final String title;
  final bool isSpeech;

  const PracticeMoment(this.at, this.title, {required this.isSpeech});
}

/// One line of the day: a dose, a symptom, or a practice session.
class TimelineItem {
  final DateTime? at;
  final PlannedDose? dose;
  final SymptomMoment? symptom;
  final PracticeMoment? practice;

  TimelineItem.dose(PlannedDose this.dose)
    : at = dose.at,
      symptom = null,
      practice = null;
  TimelineItem.symptom(SymptomMoment this.symptom)
    : at = symptom.at,
      dose = null,
      practice = null;
  TimelineItem.practice(PracticeMoment this.practice)
    : at = practice.at,
      dose = null,
      symptom = null;
}

/// The doses to act on now, or to expect next. They share one scheduled time,
/// or it is a single dose without a set time.
class DoseMoment {
  final DosePhase phase;
  final List<PlannedDose> doses;

  const DoseMoment(this.phase, this.doses);

  DateTime? get slot => doses.first.slot;

  /// Whether the app asks for a record now.
  bool get isWaiting => phase != DosePhase.later;
}

/// The one answer to which of [doses] comes first at [now], or null when all of
/// them have a record.
///
/// The order is: scheduled doses that are due or overdue, a dose without a set
/// time, then the next scheduled one. Among the scheduled doses, the one whose
/// time passed last comes first, because a dose that is due now must not wait
/// behind one from this morning. The earlier dose stays open and comes next.
///
/// Doses without a set time are asked about one at a time. Nothing says that
/// they are taken together.
DoseMoment? doseMomentOf(Iterable<PlannedDose> doses, DateTime now) {
  final open = doses.where((dose) => dose.isOpen);
  final timed = open.where((dose) => dose.slot != null).toList()
    ..sort((a, b) => a.slot!.compareTo(b.slot!));
  final anytime = open.where((dose) => dose.slot == null).firstOrNull;

  final first = timed.isEmpty
      ? null
      : timed.lastWhere(
          (dose) => !dose.slot!.isAfter(now),
          orElse: () => timed.first,
        );
  final phase = first?.phaseAt(now);
  if (anytime != null && (phase == null || phase == DosePhase.later)) {
    return DoseMoment(DosePhase.anytime, [anytime]);
  }
  if (first == null || phase == null) return null;
  return DoseMoment(phase, [
    for (final dose in timed)
      if (dose.slot == first.slot) dose,
  ]);
}

/// The first dose on a day after today.
class LaterDose {
  /// Midnight of the day when [hasTime] is false.
  final DateTime at;

  /// False when none of the doses of that day has a set time.
  final bool hasTime;

  const LaterDose(this.at, {required this.hasTime});
}

/// The first dose that is planned for a day after [now], or null when the next
/// week has none. With [scheduleId], only that medication counts.
LaterDose? laterDose({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DateTime now,
  String? scheduleId,
}) => _DoseBook(
  schedule: schedule,
  scheduleIds: scheduleIds,
  log: DoseLog.empty,
  from: now,
  to: now,
  only: scheduleId,
).firstAfter(now);

/// What the charts tell apart, in the order in which they stack it.
enum DoseState { taken, skipped, notRecorded, scheduled }

/// The doses of one day in a chart.
class DoseDay {
  final DateTime day;
  final List<PlannedDose> doses;

  const DoseDay({required this.day, required this.doses});

  /// The state of one of [doses] at [now]. The words agree with the lists of
  /// doses: a dose without a record is "Scheduled" until it is overdue.
  DoseState stateOf(PlannedDose dose, DateTime now) =>
      switch (dose.phaseAt(now)) {
        DosePhase.taken => DoseState.taken,
        DosePhase.skipped => DoseState.skipped,
        DosePhase.overdue => DoseState.notRecorded,
        DosePhase.due || DosePhase.later => DoseState.scheduled,
        DosePhase.anytime =>
          day.isAfter(now) ? DoseState.scheduled : DoseState.notRecorded,
      };

  /// The states of all [doses], in the order in which a chart stacks them.
  List<DoseState> statesAt(DateTime now) =>
      [for (final dose in doses) stateOf(dose, now)]
        ..sort((a, b) => a.index.compareTo(b.index));
}

/// The doses of [count] days from [first], for a chart. With [scheduleId],
/// only those of one medication.
List<DoseDay> doseDays({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DoseLog doses,
  required DateTime first,
  required int count,
  required DateTime now,
  String? scheduleId,
}) => _DoseBook(
  schedule: schedule,
  scheduleIds: scheduleIds,
  log: doses,
  from: first,
  to: _addDays(first, count),
  only: scheduleId,
).chart(first, count, now);

/// What the place for medications at the top of Home says. It is the same place
/// for everyone, whatever the priorities are.
sealed class MedicationSlot {
  const MedicationSlot();
}

/// Doses need a record now.
class DosesWaiting extends MedicationSlot {
  final DoseMoment moment;

  const DosesWaiting(this.moment);
}

/// No dose needs a record now, and [next] comes later today.
class NextDoseToday extends MedicationSlot {
  final DoseMoment next;

  /// How many of the [total] doses of today have a record.
  final int recorded;
  final int total;

  const NextDoseToday(this.next, {required this.recorded, required this.total});
}

/// Every dose of today has a record.
class DosesComplete extends MedicationSlot {
  final int taken;
  final int skipped;
  final LaterDose? next;

  const DosesComplete({
    required this.taken,
    required this.skipped,
    required this.next,
  });
}

/// The person has medications, and none of them is scheduled for today.
class NoDosesToday extends MedicationSlot {
  final LaterDose? next;

  const NoDosesToday(this.next);
}

class NoMedications extends MedicationSlot {
  /// True for a card, and false for one row. The card is for a person who has
  /// recorded nothing yet, unless another area comes first for them.
  final bool isCard;

  const NoMedications({required this.isCard});
}

/// The one thing Home leads with.
sealed class NextStep {
  const NextStep();

  /// Two steps with the same key show the same content.
  String get key;
}

/// Record the doses in [doses]. They share one time, or it is a single dose
/// without a set time.
class TakeDoseStep extends NextStep {
  final List<PlannedDose> doses;

  const TakeDoseStep(this.doses);

  DateTime? get slot => doses.first.slot;

  @override
  String get key => 'dose:${doses.map((dose) => dose.key).join('|')}';
}

class AddMedicationStep extends NextStep {
  const AddMedicationStep();

  @override
  String get key => 'add-medication';
}

class PracticeStep extends NextStep {
  final bool isSpeech;
  final PracticeWeek week;

  const PracticeStep({required this.isSpeech, required this.week});

  @override
  String get key => isSpeech
      ? 'practice:speech:${week.speechDone}/${week.speechGoal}'
      : 'practice:movement:${week.movementDone}/${week.movementGoal}';
}

/// Nothing is due now, and [next] comes later today.
class WaitStep extends NextStep {
  final List<PlannedDose> next;

  const WaitStep(this.next);

  @override
  String get key => 'wait:${next.map((dose) => dose.key).join('|')}';
}

/// Everything for today is finished.
class AllDoneStep extends NextStep {
  final int dosesTaken;
  final int dosesSkipped;

  /// The first dose of the days after today.
  final LaterDose? next;

  const AllDoneStep({this.dosesTaken = 0, this.dosesSkipped = 0, this.next});

  @override
  String get key => 'done:$dosesTaken:$dosesSkipped:${next?.at}';
}

/// The records of one day, joined with the medication schedule.
class TodayPlan {
  /// Local midnight at the start of the day.
  final DateTime day;

  /// Doses of [day]. Doses with a time come first, in time order.
  final List<PlannedDose> doses;

  /// Doses of the previous evening. They matter only shortly after
  /// midnight: a dose due at 11 PM can still be recorded at 12:30 AM.
  final List<PlannedDose> lateYesterday;
  final List<SymptomMoment> symptoms;
  final List<PracticeMoment> practice;
  final PracticeWeek week;

  /// Monday to Sunday of the current week.
  final List<DoseDay> doseWeek;

  /// The first dose of the days after [day].
  final LaterDose? nextLaterDose;
  final bool hasMedications;

  /// False for a person who has recorded nothing so far.
  final bool hasHistory;
  final Priorities priorities;

  const TodayPlan({
    required this.day,
    required this.doses,
    required this.lateYesterday,
    required this.symptoms,
    required this.practice,
    required this.week,
    required this.doseWeek,
    required this.nextLaterDose,
    required this.hasMedications,
    required this.hasHistory,
    required this.priorities,
  });

  /// How long after midnight an unrecorded evening dose stays on Home.
  static const Duration carryOver = Duration(hours: 4);

  /// Joins the stored records into the plan for the day of [now].
  ///
  /// [schedule] holds `[name, details, days, times]` rows and [scheduleIds]
  /// holds the id of each row, as the singleton stores them.
  factory TodayPlan.build({
    required List<List<String>> schedule,
    required List<String> scheduleIds,
    required DoseLog doses,
    required List<List<String>> log,
    required List<Map<String, dynamic>> recoverySessions,
    required int movementGoal,
    required int speechGoal,
    required DateTime now,
    Priorities priorities = Priorities.none,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final monday = PracticeWeek.startOf(today);
    final book = _DoseBook(
      schedule: schedule,
      scheduleIds: scheduleIds,
      log: doses,
      from: _addDays(monday, -1),
      to: _addDays(monday, 8),
    );

    final symptoms = <SymptomMoment>[];
    for (final entry in log) {
      if (entry.length < 2) continue;
      final row = SymptomRow(entry);
      final at = parseLogTimestamp(row.time);
      if (at == null || !_sameDay(at, today)) continue;
      symptoms.add(SymptomMoment(at, row.symptom, row.severity));
    }

    final practice = <PracticeMoment>[];
    for (final session in recoverySessions) {
      final at = readMoment(session['completed_at'])?.toLocal();
      if (at == null || !_sameDay(at, today)) continue;
      practice.add(
        PracticeMoment(
          at,
          session['title']?.toString() ?? '',
          isSpeech: session['type'] == 'speech',
        ),
      );
    }

    final yesterday = _addDays(today, -1);
    return TodayPlan(
      day: today,
      doses: book.dosesOn(today),
      lateYesterday: [
        for (final dose in book.dosesOn(yesterday))
          if (dose.slot != null && today.difference(dose.slot!) <= carryOver)
            dose,
      ],
      symptoms: symptoms,
      practice: practice,
      week: PracticeWeek.of(
        recoverySessions,
        movementGoal: movementGoal,
        speechGoal: speechGoal,
        now: now,
      ),
      doseWeek: book.chart(monday, 7, now),
      nextLaterDose: book.firstAfter(today),
      hasMedications: schedule.any((entry) => entry.isNotEmpty),
      hasHistory:
          log.isNotEmpty || recoverySessions.isNotEmpty || doses.all.isNotEmpty,
      priorities: priorities,
    );
  }

  /// The doses on Home at [now], with last evening's while they count.
  Iterable<PlannedDose> dosesAt(DateTime now) sync* {
    for (final dose in lateYesterday) {
      final takenAt = dose.record?.takenAt;
      final recordedToday = takenAt != null && !takenAt.isBefore(day);
      final stillOpen = dose.isOpen && now.difference(dose.slot!) <= carryOver;
      if (recordedToday || stillOpen) yield dose;
    }
    yield* doses;
  }

  /// Every line of the day in time order. Open doses without a set time
  /// come last.
  List<TimelineItem> timelineAt(DateTime now) {
    final items = [
      for (final dose in dosesAt(now)) TimelineItem.dose(dose),
      for (final symptom in symptoms) TimelineItem.symptom(symptom),
      for (final session in practice) TimelineItem.practice(session),
    ];
    // The index keeps the order of two lines with the same time.
    final order = List<int>.generate(items.length, (index) => index)
      ..sort((a, b) {
        final first = items[a].at;
        final second = items[b].at;
        if (first == null || second == null) {
          if (first == second) return a.compareTo(b);
          return first == null ? 1 : -1;
        }
        final byTime = first.compareTo(second);
        return byTime != 0 ? byTime : a.compareTo(b);
      });
    return [for (final index in order) items[index]];
  }

  /// Changes when anything on Home that depends on the minute changes,
  /// except the countdown text.
  String phaseKeyAt(DateTime now) => [
    nextStepAt(now).key,
    for (final dose in dosesAt(now)) dose.phaseAt(now).index,
  ].join(',');

  /// The dose to ask about at [now], or the next one of today. Home and Health
  /// both show this answer.
  DoseMoment? doseMomentAt(DateTime now) => doseMomentOf(dosesAt(now), now);

  /// The next scheduled dose of today that needs no record yet at [now]. It
  /// stays the next one while the app confirms the dose before it.
  DoseMoment? nextDoseAt(DateTime now) {
    final waiting = doseMomentAt(now);
    final coming = doses.where(
      (dose) =>
          (dose.slot?.isAfter(now) ?? false) &&
          !(waiting != null &&
              waiting.isWaiting &&
              waiting.doses.contains(dose)),
    );
    return doseMomentOf(coming, now);
  }

  MedicationSlot medicationSlotAt(DateTime now) {
    final moment = doseMomentAt(now);
    final recorded = doses.where((dose) => !dose.isOpen);
    if (moment != null) {
      return moment.isWaiting
          ? DosesWaiting(moment)
          : NextDoseToday(
              moment,
              recorded: recorded.length,
              total: doses.length,
            );
    }
    if (!hasMedications) {
      final first = priorities.first;
      return NoMedications(
        isCard:
            !hasHistory && (first == null || first == CareFocus.medications),
      );
    }
    if (recorded.isEmpty) return NoDosesToday(nextLaterDose);
    final taken = recorded.where((dose) => dose.record!.taken).length;
    return DosesComplete(
      taken: taken,
      skipped: recorded.length - taken,
      next: nextLaterDose,
    );
  }

  /// Picks the one thing to lead with: the medications while they need
  /// something, then a practice session, then the state of the medications.
  NextStep nextStepAt(DateTime now) {
    final slot = medicationSlotAt(now);
    if (slot is DosesWaiting) return TakeDoseStep(slot.moment.doses);
    if (slot is NoMedications && slot.isCard) return const AddMedicationStep();

    final layout = HomeLayout.of(priorities);
    for (final kind in layout.practiceKinds) {
      final isSpeech = kind == CareFocus.speech;
      final leads =
          layout.lead == (isSpeech ? HomeLead.speech : HomeLead.movement);
      if (!leads && !priorities.includes(kind)) continue;
      if (_practiceStep(isSpeech: isSpeech) case final step?) return step;
    }
    return switch (slot) {
      NextDoseToday(:final next) => WaitStep(next.doses),
      DosesComplete(:final taken, :final skipped, :final next) => AllDoneStep(
        dosesTaken: taken,
        dosesSkipped: skipped,
        next: next,
      ),
      _ => AllDoneStep(next: nextLaterDose),
    };
  }

  /// One session a day is enough, and a reached weekly goal asks for no more.
  /// A person without a goal can still practice, so its absence stops nothing.
  PracticeStep? _practiceStep({required bool isSpeech}) {
    final doneToday = practice.any((session) => session.isSpeech == isSpeech);
    final reached = isSpeech ? week.reachedSpeech : week.reachedMovement;
    if (doneToday || reached) return null;
    return PracticeStep(isSpeech: isSpeech, week: week);
  }
}

/// The doses of one medication on [day], recorded or not.
List<PlannedDose> dosesOfMedication({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DoseLog doses,
  required String scheduleId,
  required DateTime day,
}) => _DoseBook(
  schedule: schedule,
  scheduleIds: scheduleIds,
  log: doses,
  from: day,
  to: _addDays(day, 1),
  only: scheduleId,
).dosesOn(day);

/// Reads doses for any day out of the schedule and the recorded events.
class _DoseBook {
  final Map<String, List<DoseRecord>> _records = {};
  final Map<String, String> _recordedNames = {};

  /// The day of the first record for each weekday and scheduled time of a
  /// medication. The time is null for a medication without set times.
  final Map<(String, int, (int, int)?), int> _firstRecorded = {};

  /// The last day with a record at a time that the current schedule of the
  /// medication does not have. The schedule is newer than that day.
  final Map<String, int> _lastOnOldSchedule = {};
  final Map<String, _Medication> _medications = {};

  /// Keeps the records between [from] and [to], and with [only] those of one
  /// medication.
  _DoseBook({
    required List<List<String>> schedule,
    required List<String> scheduleIds,
    required DoseLog log,
    required DateTime from,
    required DateTime to,
    String? only,
  }) {
    for (var i = 0; i < math.min(schedule.length, scheduleIds.length); i++) {
      final entry = schedule[i];
      if (entry.isEmpty || (only != null && scheduleIds[i] != only)) continue;
      final row = MedicationRow(entry);
      _medications[scheduleIds[i]] = _Medication(
        id: scheduleIds[i],
        name: row.name.trim().isEmpty ? 'Medication' : row.name.trim(),
        details: row.details.trim(),
        weekdays: MedicationReminderService.weekdaysFromScheduleText(
          entry.length > 2 ? row.days : 'Everyday',
        ),
        times: {
          for (final time in MedicationReminderService.doseTimesFromText(
            row.times,
          ))
            time.hour * 60 + time.minute,
        }.toList()..sort(),
      );
    }

    for (final item in log.all) {
      if (only != null && item.scheduleId != only) continue;
      final at = item.record.scheduledAt;
      _noteSchedule(item.scheduleId, item.record);
      if (at.isBefore(from) || !at.isBefore(to)) continue;
      _records.putIfAbsent(item.scheduleId, () => []).add(item.record);
      _recordedNames[item.scheduleId] = item.name;
    }
  }

  /// Learns from [record] since when the current schedule applies. The app does
  /// not store the date of a change.
  void _noteSchedule(String id, DoseRecord record) {
    final medication = _medications[id];
    if (medication == null) return;
    final at = record.scheduledAt;
    final day = _dayNumber(at);
    final slot = record.slot;
    // Making a local date is slow on iOS, so the dates of a day are made only
    // for a time that the schedule does not have. It can be one that the clocks
    // skipped, which is stored as the hour after it.
    final isPlanned = slot == null
        ? medication.times.isEmpty
        : medication.weekdays.contains(slot.weekday) &&
              (medication.times.contains(slot.hour * 60 + slot.minute) ||
                  medication
                      .slotsOn(DateTime(at.year, at.month, at.day))
                      .contains(slot));
    if (isPlanned) {
      final key = (id, at.weekday, _clock(slot));
      final known = _firstRecorded[key];
      if (known == null || day < known) _firstRecorded[key] = day;
    } else if (slot != null) {
      final known = _lastOnOldSchedule[id];
      if (known == null || day > known) _lastOnOldSchedule[id] = day;
    }
  }

  /// A calendar day as an ordered number, such as 20261228.
  static int _dayNumber(DateTime at) =>
      at.year * 10000 + at.month * 100 + at.day;

  static (int, int)? _clock(DateTime? slot) =>
      slot == null ? null : (slot.hour, slot.minute);

  /// The doses planned on [day], then doses recorded on it outside the
  /// current plan, such as a dose of a medication deleted since.
  List<PlannedDose> dosesOn(DateTime day, {bool includeUnplanned = true}) {
    final timed = <PlannedDose>[];
    final untimed = <PlannedDose>[];
    final matched = <DoseRecord>{};

    for (final medication in _medications.values) {
      final records = _records[medication.id] ?? const <DoseRecord>[];
      if (!medication.weekdays.contains(day.weekday)) continue;
      for (final slot in medication.slotsOn(day)) {
        DoseRecord? record;
        for (final candidate in records) {
          if (candidate.scheduledAt.isAtSameMomentAs(slot)) record = candidate;
        }
        if (record != null) matched.add(record);
        timed.add(medication.dose(slot: slot, record: record));
      }
      if (medication.times.isEmpty &&
          !records.any((record) => _sameDay(record.scheduledAt, day))) {
        untimed.add(medication.dose());
      }
    }

    if (includeUnplanned) {
      for (final MapEntry(key: id, value: records) in _records.entries) {
        final medication = _medications[id];
        for (final record in records) {
          if (matched.contains(record) || !_sameDay(record.scheduledAt, day)) {
            continue;
          }
          final slot = record.slot;
          final dose = medication != null
              ? medication.dose(slot: slot, record: record)
              : PlannedDose(
                  scheduleId: id,
                  name: _recordedNames[id] ?? 'Medication',
                  slot: slot,
                  record: record,
                  canChange: false,
                );
          (slot == null ? untimed : timed).add(dose);
        }
      }
    }
    timed.sort((a, b) => a.slot!.compareTo(b.slot!));
    return [...timed, ...untimed];
  }

  /// The first planned dose on one of the seven days after [now].
  LaterDose? firstAfter(DateTime now) {
    for (var offset = 1; offset <= 7; offset++) {
      final day = _addDays(now, offset);
      final doses = dosesOn(day, includeUnplanned: false);
      if (doses.isEmpty) continue;
      // Doses with a time come first.
      final slot = doses.first.slot;
      return LaterDose(slot ?? day, hasTime: slot != null);
    }
    return null;
  }

  /// The days of a chart.
  ///
  /// A day before today shows a dose without a record only when an earlier
  /// record proves that the dose was on the schedule by then. The person may
  /// have added the medication, the time, or the weekday since.
  List<DoseDay> chart(DateTime first, int count, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    bool counts(PlannedDose dose, DateTime day) {
      if (!dose.isOpen || !day.isBefore(today)) return true;
      final since =
          _firstRecorded[(dose.scheduleId, day.weekday, _clock(dose.slot))];
      final old = _lastOnOldSchedule[dose.scheduleId];
      final number = _dayNumber(day);
      return since != null && number >= since && (old == null || number > old);
    }

    return [
      for (var i = 0; i < count; i++)
        if (_addDays(first, i) case final day)
          DoseDay(
            day: day,
            doses: [
              for (final dose in dosesOn(day))
                if (counts(dose, day)) dose,
            ],
          ),
    ];
  }
}

class _Medication {
  final String id;
  final String name;
  final String details;
  final Set<int> weekdays;

  /// Minutes after midnight, in order and without repeats.
  final List<int> times;

  const _Medication({
    required this.id,
    required this.name,
    required this.details,
    required this.weekdays,
    required this.times,
  });

  /// The scheduled times on [day], or none on a day off. When the clocks go
  /// forward, 2:30 AM and 3:30 AM are one moment, and one record cannot belong
  /// to two doses, so the set holds it once.
  Set<DateTime> slotsOn(DateTime day) => !weekdays.contains(day.weekday)
      ? const {}
      : {
          for (final minute in times)
            DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60),
        };

  /// A dose of this medication. A recorded one has the name it was recorded
  /// with and no details, because they may have changed since.
  PlannedDose dose({DateTime? slot, DoseRecord? record}) => PlannedDose(
    scheduleId: id,
    name: record?.name ?? name,
    details: record == null ? details : '',
    slot: slot,
    record: record,
  );
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Moves by calendar days, so a daylight saving change cannot land the
/// result on the wrong day.
DateTime _addDays(DateTime day, int count) =>
    DateTime(day.year, day.month, day.day + count);

/// The time from [now] until [due] in words: "in 40 minutes", "in 1 hour 20
/// minutes", "in about 6 hours". Returns "now" from the due minute onwards.
String countdownText(DateTime due, DateTime now) {
  final minutes = (due.difference(now).inSeconds / 60).ceil();
  if (minutes <= 0) return 'now';
  if (minutes < 60) return 'in $minutes ${minutes == 1 ? 'minute' : 'minutes'}';
  if (minutes >= 120) return 'in about ${(minutes / 60).round()} hours';
  final rest = minutes - 60;
  if (rest == 0) return 'in 1 hour';
  return 'in 1 hour $rest ${rest == 1 ? 'minute' : 'minutes'}';
}
