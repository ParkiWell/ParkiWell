/// Works out what a person has to do today and which item comes first.
///
/// Everything here is pure: the caller passes the records and the time, and
/// gets values back. A [TodayPlan] is built once for each change of the
/// records and each new day. Questions that depend on the minute, such as
/// [TodayPlan.nextStep], are cheap enough to ask on every tick of a clock.
library;

import 'dart:math' as math;

import 'care_focus.dart';
import 'medication_reminder_service.dart';
import '../utils/log_timestamp.dart';

/// The recorded outcome of one dose.
class DoseRecord {
  final bool taken;

  /// The time the dose was recorded against. It identifies the record.
  final DateTime scheduledAt;

  /// Null for a skipped dose.
  final DateTime? takenAt;

  const DoseRecord({
    required this.taken,
    required this.scheduledAt,
    this.takenAt,
  });
}

/// Where a dose stands at a given minute.
enum DosePhase { taken, skipped, overdue, due, later, anytime }

/// One dose of one medication on one day.
class PlannedDose {
  final String scheduleId;
  final String name;
  final String details;

  /// The local time the dose is due. Null when the medication has no set
  /// times and can be taken at any time of the day.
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

/// Finished sessions of one kind this week, against the weekly goal.
class WeekPractice {
  final int goal;

  /// When each session of this week finished, oldest first.
  final List<DateTime> finished;

  const WeekPractice({required this.goal, this.finished = const []});

  int get done => finished.length;
  bool get reached => goal > 0 && done >= goal;
}

/// Planned and taken doses on one day of this week.
class DoseDay {
  final DateTime day;
  final int planned;
  final int taken;

  const DoseDay({
    required this.day,
    required this.planned,
    required this.taken,
  });
}

/// The one thing Home leads with.
sealed class NextStep {
  const NextStep();

  /// Two steps with the same key show the same content.
  String get key;
}

/// Take the doses in [doses]. They share one time, or it is a single dose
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

class LogSymptomStep extends NextStep {
  const LogSymptomStep();

  @override
  String get key => 'log-symptom';
}

class PracticeStep extends NextStep {
  final bool isSpeech;
  final WeekPractice week;

  const PracticeStep({required this.isSpeech, required this.week});

  @override
  String get key =>
      'practice:${isSpeech ? 'speech' : 'movement'}:${week.done}/${week.goal}';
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

  /// The first dose of tomorrow, when there is one with a set time.
  final DateTime? firstTomorrow;

  const AllDoneStep({
    this.dosesTaken = 0,
    this.dosesSkipped = 0,
    this.firstTomorrow,
  });

  @override
  String get key => 'done:$dosesTaken:$dosesSkipped:$firstTomorrow';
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
  final WeekPractice movement;
  final WeekPractice speech;

  /// Monday to Sunday of the current week.
  final List<DoseDay> doseWeek;
  final DateTime? firstTomorrow;
  final bool hasMedications;

  /// False for a person who has recorded nothing so far.
  final bool hasHistory;
  final Set<CareFocus> focus;

  const TodayPlan({
    required this.day,
    required this.doses,
    required this.lateYesterday,
    required this.symptoms,
    required this.practice,
    required this.movement,
    required this.speech,
    required this.doseWeek,
    required this.firstTomorrow,
    required this.hasMedications,
    required this.hasHistory,
    required this.focus,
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
    required List<Map<String, dynamic>> medicationEvents,
    required List<List<String>> log,
    required List<Map<String, dynamic>> recoverySessions,
    required int movementGoal,
    required int speechGoal,
    required DateTime now,
    Set<CareFocus> focus = const {},
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final monday = _addDays(today, DateTime.monday - today.weekday);
    final book = _DoseBook(
      schedule: schedule,
      scheduleIds: scheduleIds,
      events: medicationEvents,
      from: _addDays(monday, -1),
      to: _addDays(monday, 8),
    );

    final symptoms = <SymptomMoment>[];
    for (final entry in log) {
      if (entry.length < 2) continue;
      final at = parseLogTimestamp(entry[0]);
      if (at == null || !_sameDay(at, today)) continue;
      symptoms.add(
        SymptomMoment(at, entry[1], entry.length > 2 ? entry[2] : ''),
      );
    }

    final practice = <PracticeMoment>[];
    final movementDone = <DateTime>[];
    final speechDone = <DateTime>[];
    for (final session in recoverySessions) {
      final at = DateTime.tryParse(
        session['completed_at']?.toString() ?? '',
      )?.toLocal();
      if (at == null || at.isBefore(monday)) continue;
      final isSpeech = session['type'] == 'speech';
      (isSpeech ? speechDone : movementDone).add(at);
      if (_sameDay(at, today)) {
        practice.add(
          PracticeMoment(
            at,
            session['title']?.toString() ?? '',
            isSpeech: isSpeech,
          ),
        );
      }
    }
    movementDone.sort();
    speechDone.sort();

    final yesterday = _addDays(today, -1);
    final tomorrowTimes = book
        .dosesOn(_addDays(today, 1), includeUnplanned: false)
        .map((dose) => dose.slot)
        .nonNulls;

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
      movement: WeekPractice(goal: movementGoal, finished: movementDone),
      speech: WeekPractice(goal: speechGoal, finished: speechDone),
      doseWeek: [
        for (var i = 0; i < 7; i++) book.summaryOf(_addDays(monday, i)),
      ],
      firstTomorrow: tomorrowTimes.isEmpty ? null : tomorrowTimes.first,
      hasMedications: schedule.any((entry) => entry.isNotEmpty),
      hasHistory:
          log.isNotEmpty ||
          recoverySessions.isNotEmpty ||
          medicationEvents.isNotEmpty,
      focus: focus,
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

  /// Picks what Home leads with.
  ///
  /// The order is: an open dose that is due or overdue, a dose without a set
  /// time, the person's focus, then a wait for the next dose. Among open
  /// doses the one whose time passed last comes first, because a dose that is
  /// due now must not wait behind one from this morning. The earlier dose
  /// stays open in the timeline and comes next.
  NextStep nextStepAt(DateTime now) {
    final open = [
      for (final dose in dosesAt(now))
        if (dose.isOpen) dose,
    ];
    final timed = open.where((dose) => dose.slot != null).toList()
      ..sort((a, b) => a.slot!.compareTo(b.slot!));

    if (timed.isNotEmpty) {
      final first = leadingDose(timed, now);
      if (first.phaseAt(now) != DosePhase.later) {
        return TakeDoseStep(_atSameTime(timed, first));
      }
    }
    for (final dose in open) {
      if (dose.slot == null) return TakeDoseStep([dose]);
    }

    final step = _focusStep();
    if (step != null) return step;
    if (timed.isNotEmpty) return WaitStep(_atSameTime(timed, timed.first));

    final recorded = doses.map((dose) => dose.record).nonNulls;
    return AllDoneStep(
      dosesTaken: recorded.where((record) => record.taken).length,
      dosesSkipped: recorded.where((record) => !record.taken).length,
      firstTomorrow: firstTomorrow,
    );
  }

  /// The dose to ask about first out of [timed], which are open doses in
  /// time order: the last one whose time has passed, or else the next one.
  static PlannedDose leadingDose(List<PlannedDose> timed, DateTime now) => timed
      .lastWhere((dose) => !dose.slot!.isAfter(now), orElse: () => timed.first);

  static List<PlannedDose> _atSameTime(
    List<PlannedDose> doses,
    PlannedDose first,
  ) => [
    for (final dose in doses)
      if (dose.slot == first.slot) dose,
  ];

  /// The first focus that still has something to do today, or null.
  NextStep? _focusStep() {
    // Without a choice Home covers the basics and asks for one practice
    // session a day at most.
    final chosen = focus.isEmpty
        ? {
            if (!hasHistory) CareFocus.medications,
            CareFocus.symptoms,
            if (practice.isEmpty) CareFocus.movement,
          }
        : focus;

    for (final item in CareFocus.values) {
      if (!chosen.contains(item)) continue;
      final step = switch (item) {
        CareFocus.medications =>
          hasMedications ? null : const AddMedicationStep(),
        CareFocus.symptoms => symptoms.isEmpty ? const LogSymptomStep() : null,
        CareFocus.movement => _practiceStep(movement, isSpeech: false),
        CareFocus.speech => _practiceStep(speech, isSpeech: true),
      };
      if (step != null) return step;
    }
    return null;
  }

  /// One session a day is enough, and a reached weekly goal asks for no
  /// more.
  PracticeStep? _practiceStep(WeekPractice week, {required bool isSpeech}) {
    final doneToday = practice.any((session) => session.isSpeech == isSpeech);
    if (doneToday || week.goal == 0 || week.reached) return null;
    return PracticeStep(isSpeech: isSpeech, week: week);
  }
}

/// Reads doses for any day out of the schedule and the recorded events.
class _DoseBook {
  final Map<String, List<DoseRecord>> _records = {};
  final Map<String, String> _recordedNames = {};
  final List<_Medication> _medications = [];

  /// Only events between [from] and [to] are read, so a long history costs
  /// one date parse for each event and nothing more.
  _DoseBook({
    required List<List<String>> schedule,
    required List<String> scheduleIds,
    required List<Map<String, dynamic>> events,
    required DateTime from,
    required DateTime to,
  }) {
    for (var i = 0; i < math.min(schedule.length, scheduleIds.length); i++) {
      final entry = schedule[i];
      if (entry.isEmpty) continue;
      _medications.add(
        _Medication(
          id: scheduleIds[i],
          name: entry[0].trim().isEmpty ? 'Medication' : entry[0].trim(),
          details: entry.length > 1 ? entry[1].trim() : '',
          weekdays: MedicationReminderService.weekdaysFromScheduleText(
            entry.length > 2 ? entry[2] : 'Everyday',
          ),
          times: {
            for (final time in MedicationReminderService.doseTimesFromText(
              entry.length > 3 ? entry[3] : '',
            ))
              time.hour * 60 + time.minute,
          }.toList()..sort(),
        ),
      );
    }

    // Two events can exist for one dose, for example after a change on two
    // devices. The newest one is the answer.
    final newest = <String, ({String stamp, DoseRecord? record})>{};
    for (final event in events) {
      final id = event['schedule_id']?.toString();
      final scheduledAt = DateTime.tryParse(
        event['scheduled_at']?.toString() ?? '',
      )?.toLocal();
      if (id == null || scheduledAt == null) continue;
      if (scheduledAt.isBefore(from) || !scheduledAt.isBefore(to)) continue;
      final status = event['status'];
      final key = '$id@${scheduledAt.toIso8601String()}';
      final stamp = event['client_updated_at']?.toString() ?? '';
      final known = newest[key];
      if (known != null && known.stamp.compareTo(stamp) > 0) continue;
      newest[key] = (
        stamp: stamp,
        // Any other status means the outcome was cleared.
        record: status == 'taken' || status == 'skipped'
            ? DoseRecord(
                taken: status == 'taken',
                scheduledAt: scheduledAt,
                takenAt: status == 'taken'
                    ? DateTime.tryParse(
                        event['taken_at']?.toString() ?? '',
                      )?.toLocal()
                    : null,
              )
            : null,
      );
      _recordedNames[id] = event['medication_name']?.toString() ?? 'Medication';
    }
    for (final MapEntry(:key, :value) in newest.entries) {
      final record = value.record;
      if (record == null) continue;
      final id = key.substring(0, key.lastIndexOf('@'));
      _records.putIfAbsent(id, () => []).add(record);
    }
  }

  /// The doses planned on [day], then doses recorded on it outside the
  /// current plan, such as a dose of a medication deleted since.
  List<PlannedDose> dosesOn(DateTime day, {bool includeUnplanned = true}) {
    final timed = <PlannedDose>[];
    final untimed = <PlannedDose>[];
    final matched = <DoseRecord>{};

    for (final medication in _medications) {
      final records = _records[medication.id] ?? const <DoseRecord>[];
      if (!medication.weekdays.contains(day.weekday)) continue;
      for (final minute in medication.times) {
        final slot = DateTime(
          day.year,
          day.month,
          day.day,
          minute ~/ 60,
          minute % 60,
        );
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
      final byId = {for (final item in _medications) item.id: item};
      for (final MapEntry(key: id, value: records) in _records.entries) {
        final medication = byId[id];
        for (final record in records) {
          if (matched.contains(record) || !_sameDay(record.scheduledAt, day)) {
            continue;
          }
          final dose = medication != null
              ? medication.dose(record: record)
              : PlannedDose(
                  scheduleId: id,
                  name: _recordedNames[id] ?? 'Medication',
                  record: record,
                  canChange: false,
                );
          untimed.add(dose);
        }
      }
    }
    timed.sort((a, b) => a.slot!.compareTo(b.slot!));
    return [...timed, ...untimed];
  }

  DoseDay summaryOf(DateTime day) {
    final all = dosesOn(day);
    final planned = dosesOn(day, includeUnplanned: false).length;
    return DoseDay(
      day: day,
      planned: planned,
      taken: all.where((dose) => dose.record?.taken ?? false).length,
    );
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

  PlannedDose dose({DateTime? slot, DoseRecord? record}) => PlannedDose(
    scheduleId: id,
    name: name,
    details: details,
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
