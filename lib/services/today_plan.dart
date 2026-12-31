/// Works out what a person has to do today and which dose comes first.
///
/// Everything here is pure: the caller passes the records and the time, and
/// gets values back. A [TodayPlan] is built once for each change of the
/// records and each new day. Questions that depend on the minute, such as
/// [TodayPlan.medicationSlotAt], are cheap enough to ask on every tick of a
/// clock.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mergeSort;

import 'care_focus.dart';
import 'dose_changes.dart' show isSameMedicationName, readMoment;
import 'dose_log.dart';
import 'medication_schedule.dart';
import 'practice_week.dart';
import 'record_rows.dart';
import 'saved_symptom.dart';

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
  final DateTime? _day;

  /// True for a dose that was taken beside the scheduled ones of its day. It is
  /// false where the app cannot tell, for example on a day before the medication
  /// was added.
  final bool isUnscheduled;

  /// True when the medication was deleted after the dose was recorded. The
  /// record can still be changed, and no other dose can be recorded beside it.
  final bool isDeleted;

  const PlannedDose({
    required this.scheduleId,
    required this.name,
    this.details = '',
    this.slot,
    this.record,
    this.isUnscheduled = false,
    this.isDeleted = false,
    DateTime? day,
  }) : _day = day;

  bool get isOpen => record == null;

  /// Midnight of the day that the dose belongs to. A dose without a [slot] and
  /// without a record has it only from the constructor. Null then means one more
  /// dose, which nobody planned and which belongs to the day it is taken on.
  DateTime? get day {
    final at = slot ?? record?.scheduledAt ?? _day;
    return at == null ? null : DateTime(at.year, at.month, at.day);
  }

  /// Identifies the dose across two plans.
  String get key =>
      '$scheduleId@'
      '${slot ?? record?.scheduledAt.toIso8601String() ?? 'any $day'}';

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

/// A practice session finished today.
class PracticeMoment {
  final DateTime at;

  /// As it is stored. The practice history has the words for it.
  final Map<String, dynamic> record;

  const PracticeMoment(this.at, this.record);

  bool get isSpeech => record['type'] == 'speech';
}

/// One line of the day: a dose, the symptoms of one time, or a practice session.
class TimelineItem {
  /// Decides the place of the line. It is null for the lines at the end.
  final DateTime? at;
  final PlannedDose? dose;
  final SymptomMoment? symptoms;
  final PracticeMoment? practice;

  TimelineItem.dose(PlannedDose this.dose, {bool isLast = false})
    : at = isLast ? null : dose.at,
      symptoms = null,
      practice = null;
  TimelineItem.symptoms(SymptomMoment this.symptoms)
    : at = symptoms.at,
      dose = null,
      practice = null;
  TimelineItem.practice(PracticeMoment this.practice)
    : at = practice.at,
      dose = null,
      symptoms = null;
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

  /// True for the first dose of a new medication, whose times of today had
  /// passed when it was added. Today is then a day of the schedule without a
  /// dose.
  final bool isFirst;

  const LaterDose(this.at, {required this.hasTime, this.isFirst = false});
}

/// The first dose that is planned for a day after [now], or null when the next
/// week has none. With [scheduleId], only that medication counts.
LaterDose? laterDose({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DoseLog doses,
  required DateTime now,
  String? scheduleId,
}) => _DoseBook(
  schedule: schedule,
  scheduleIds: scheduleIds,
  log: DoseLog.empty,
  from: now,
  to: now,
  now: now,
  only: scheduleId,
).firstAfter(now, doses);

/// What the charts tell apart, in the order in which they stack it.
enum DoseState { taken, skipped, notRecorded, scheduled }

/// The doses of one day in a chart.
class DoseDay {
  final DateTime day;
  final List<PlannedDose> doses;

  /// The medications whose schedule of this day is not known. A dose that they
  /// have without a record is not in [doses], because nobody can say whether it
  /// was planned.
  final Set<String> unknown;

  const DoseDay({
    required this.day,
    required this.doses,
    this.unknown = const {},
  });

  /// The state of one of [doses] at [now]. The words agree with the lists of
  /// doses: a dose without a record is "Scheduled" until it is overdue. One
  /// without a set time can be taken until its day ends.
  DoseState stateOf(PlannedDose dose, DateTime now) =>
      switch (dose.phaseAt(now)) {
        DosePhase.taken => DoseState.taken,
        DosePhase.skipped => DoseState.skipped,
        DosePhase.overdue => DoseState.notRecorded,
        DosePhase.due || DosePhase.later => DoseState.scheduled,
        DosePhase.anytime =>
          now.isBefore(_addDays(day, 1))
              ? DoseState.scheduled
              : DoseState.notRecorded,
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
  now: now,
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

/// Today has a scheduled dose, and every dose that the app lists has a record.
class DosesComplete extends MedicationSlot {
  /// This and [skipped] are zero when the records belong to another day or
  /// another medication.
  final int taken;
  final int skipped;
  final LaterDose? next;

  /// See [TodayPlan.unlisted].
  final bool isPartial;

  const DosesComplete({
    required this.taken,
    required this.skipped,
    required this.next,
    required this.isPartial,
  });
}

/// The person has medications, and the app lists no scheduled dose of them for
/// today. A dose that was taken as needed changes nothing about that.
class NoDosesToday extends MedicationSlot {
  final LaterDose? next;

  /// See [TodayPlan.unlisted].
  final bool isPartial;

  const NoDosesToday(this.next, {required this.isPartial});
}

/// The person has no medications, or has stopped all of them.
class NoMedications extends MedicationSlot {
  /// True when there is one that the person has stopped.
  final bool hasInactive;

  const NoMedications({required this.hasInactive});
}

/// The records of one day, joined with the medication schedule.
class TodayPlan {
  /// Local midnight at the start of the day.
  final DateTime day;

  /// Doses of [day] in time order. Open doses without a set time come last.
  final List<PlannedDose> doses;

  /// Doses of the previous evening. They matter only shortly after
  /// midnight: a dose due at 11 PM can still be recorded at 12:30 AM.
  final List<PlannedDose> lateYesterday;

  /// The entries of [day].
  final List<SavedSymptom> symptoms;
  final List<PracticeMoment> practice;
  final PracticeWeek week;

  /// Monday to Sunday of the current week.
  final List<DoseDay> doseWeek;

  /// The first dose of the days after [day].
  final LaterDose? nextLaterDose;

  /// Whether the person said that a dose of [day] is one with a record of
  /// another day or another medication. It is then not in [doses].
  final bool isRecordedElsewhere;

  /// The medications with a scheduled time of [day] that has no record and that
  /// the app does not ask about. The time was over before the medication was
  /// added, or tracking of the medication has stopped since.
  /// Nothing may therefore say that all doses of the day are recorded.
  final Set<String> unlisted;

  /// The medications with a dose of [day] that has no set time.
  final Set<String> anytime;

  /// False when the person has none, or has stopped all of them.
  final bool hasMedications;

  /// True when there is a medication that the person has stopped.
  final bool hasInactive;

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
    required this.isRecordedElsewhere,
    required this.unlisted,
    required this.anytime,
    required this.hasMedications,
    required this.hasInactive,
    required this.hasHistory,
    required this.priorities,
  });

  /// How long after midnight an unrecorded evening dose stays on Home.
  static const Duration carryOver = Duration(hours: 4);

  /// Joins the stored records into the plan for the day of [now].
  ///
  /// [schedule] holds `[name, details, days, times]` rows and [scheduleIds]
  /// holds the id of each row, as the singleton stores them. [symptoms] has
  /// every entry.
  factory TodayPlan.build({
    required List<List<String>> schedule,
    required List<String> scheduleIds,
    required DoseLog doses,
    required List<SavedSymptom> symptoms,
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
      now: now,
    );

    final practice = <PracticeMoment>[];
    for (final session in recoverySessions) {
      final at = readMoment(session['completed_at'])?.toLocal();
      if (at == null || !_sameDay(at, today)) continue;
      practice.add(PracticeMoment(at, session));
    }

    final stopped = {
      for (var i = 0; i < math.min(schedule.length, scheduleIds.length); i++)
        if (MedicationRow(schedule[i]).isStopped) scheduleIds[i],
    };
    // Nothing asks for a dose of a medication that the person has stopped. The
    // history still shows that the dose has no record.
    Iterable<PlannedDose> askedOn(DateTime day) => book
        .dosesOn(day)
        .where((dose) => !dose.isOpen || !stopped.contains(dose.scheduleId));
    final yesterday = _addDays(today, -1);
    final asked = [...askedOn(today)];
    final listed = {for (final dose in asked) dose.key};
    return TodayPlan(
      day: today,
      doses: asked,
      unlisted: {
        for (final dose in book.openWithTimeOn(today))
          if (!dose.slot!.isAfter(now) && !listed.contains(dose.key))
            dose.scheduleId,
      },
      anytime: book.anytimeOn(today),
      lateYesterday: [
        for (final dose in askedOn(yesterday))
          if (dose.slot != null && today.difference(dose.slot!) <= carryOver)
            dose,
      ],
      symptoms: [
        for (final entry in symptoms)
          if (entry.at case final at? when _sameDay(at, today)) entry,
      ],
      practice: practice,
      week: PracticeWeek.of(
        recoverySessions,
        movementGoal: movementGoal,
        speechGoal: speechGoal,
        now: now,
      ),
      doseWeek: book.chart(monday, 7, now),
      nextLaterDose: book.firstAfter(today, doses),
      isRecordedElsewhere: scheduleIds.any(
        (id) => doses.hasRecordElsewhere(id, today),
      ),
      hasMedications: schedule.any(
        (entry) => entry.isNotEmpty && !MedicationRow(entry).isStopped,
      ),
      hasInactive: stopped.isNotEmpty,
      hasHistory:
          symptoms.isNotEmpty ||
          recoverySessions.isNotEmpty ||
          doses.all.isNotEmpty,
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
  /// come last. So do the ones of the medications in [stayLast], which have a
  /// record since a moment ago.
  List<TimelineItem> timelineAt(
    DateTime now, {
    Set<String> stayLast = const {},
  }) {
    final items = [
      for (final dose in dosesAt(now))
        TimelineItem.dose(
          dose,
          isLast: dose.slot == null && stayLast.contains(dose.scheduleId),
        ),
      for (final moment in groupByTime(symptoms)) TimelineItem.symptoms(moment),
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
    ...?doseMomentAt(now)?.doses.map((dose) => dose.key),
    for (final dose in dosesAt(now)) dose.phaseAt(now).index,
  ].join(',');

  /// The dose to ask about at [now], or the next one of today. Home and Health
  /// both show this answer.
  DoseMoment? doseMomentAt(DateTime now) => doseMomentOf(dosesAt(now), now);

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
    if (!hasMedications) return NoMedications(hasInactive: hasInactive);
    if (!hasScheduledDose(doses, anytime) && !isRecordedElsewhere) {
      return NoDosesToday(nextLaterDose, isPartial: unlisted.isNotEmpty);
    }
    final taken = recorded.where((dose) => dose.record!.taken).length;
    return DosesComplete(
      taken: taken,
      skipped: recorded.length - taken,
      next: nextLaterDose,
      isPartial: unlisted.isNotEmpty,
    );
  }

  /// The doses that need a record at [now], in the order in which the app asks
  /// about them. The first item is the answer of [doseMomentAt].
  List<DoseMoment> waitingMomentsAt(DateTime now) {
    final open = dosesAt(now).toList();
    final moments = <DoseMoment>[];
    for (
      var moment = doseMomentOf(open, now);
      moment != null && moment.isWaiting;
      moment = doseMomentOf(open, now)
    ) {
      moments.add(moment);
      open.removeWhere(moment.doses.contains);
    }
    return moments;
  }

  /// The scheduled doses of today that need no record yet at [now].
  Iterable<PlannedDose> laterDosesAt(DateTime now) =>
      doses.where((dose) => dose.phaseAt(now) == DosePhase.later);

  /// Whether a session of this kind is still open today. One session a day is
  /// enough, and a reached weekly goal asks for no more. A person without a goal
  /// can still practice, so its absence stops nothing.
  bool wantsPractice({required bool isSpeech}) =>
      !practice.any((session) => session.isSpeech == isSpeech) &&
      !(isSpeech ? week.reachedSpeech : week.reachedMovement);
}

/// Whether one of [doses] was scheduled for the day. [anytime] has the
/// medications whose dose of the day has no set time.
///
/// Without one, for example with a dose that was taken as needed, nobody can say
/// that the doses of the day are complete.
bool hasScheduledDose(Iterable<PlannedDose> doses, Set<String> anytime) =>
    doses.any((dose) => dose.slot != null || anytime.contains(dose.scheduleId));

/// The doses of one medication on [day], recorded or not, in the order of
/// [PlannedDose.at]. An open dose without a set time comes last.
List<PlannedDose> dosesOfMedication({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DoseLog doses,
  required String scheduleId,
  required DateTime day,
  required DateTime now,
}) => _DoseBook(
  schedule: schedule,
  scheduleIds: scheduleIds,
  log: doses,
  // The whole day, also when [day] has a time.
  from: _addDays(day, 0),
  to: _addDays(day, 1),
  now: now,
  only: scheduleId,
).dosesOn(day);

/// The doses with a set time on [day] that a person can still record.
///
/// They include times before the medication was added, or its schedule changed,
/// for which the app never asked. The person may have taken it before that.
List<PlannedDose> dosesToRecord({
  required List<List<String>> schedule,
  required List<String> scheduleIds,
  required DoseLog doses,
  required String scheduleId,
  required DateTime day,
  required DateTime now,
}) => _DoseBook(
  schedule: schedule,
  scheduleIds: scheduleIds,
  log: doses,
  // The whole day, also when [day] has a time.
  from: _addDays(day, 0),
  to: _addDays(day, 1),
  now: now,
  only: scheduleId,
).openWithTimeOn(day);

/// Reads doses for any day out of the schedule and the recorded events.
class _DoseBook {
  /// The records of each medication by [_dayNumber], so that a year of days does
  /// not search a year of records each.
  final Map<int, Map<String, List<DoseRecord>>> _records = {};
  final Map<String, String> _recordedNames = {};

  /// The day of the first record for each weekday and scheduled time of a
  /// medication. The time is null for a medication without set times.
  ///
  /// This and [_lastOnOldSchedule] stand in for the dates that medications of
  /// earlier versions do not have. See [MedicationSchedule.knownSince].
  final Map<(String, int, (int, int)?), int> _firstRecorded = {};

  /// The last day with a record at a time that the schedule of the medication
  /// does not have. The schedule is newer than that day.
  final Map<String, int> _lastOnOldSchedule = {};
  final Map<String, _Medication> _medications = {};
  final DoseLog _log;
  final DateTime _now;

  /// Keeps the records between [from] and [to], and with [only] those of one
  /// medication.
  _DoseBook({
    required List<List<String>> schedule,
    required List<String> scheduleIds,
    required DoseLog log,
    required DateTime from,
    required DateTime to,
    required DateTime now,
    String? only,
  }) : _log = log,
       _now = now {
    for (var i = 0; i < math.min(schedule.length, scheduleIds.length); i++) {
      final entry = schedule[i];
      if (entry.isEmpty || (only != null && scheduleIds[i] != only)) continue;
      final row = MedicationRow(entry);
      _medications[scheduleIds[i]] = _Medication(
        id: scheduleIds[i],
        name: row.name.trim().isEmpty ? 'Medication' : row.name.trim(),
        details: row.details.trim(),
        schedule: MedicationSchedule.read(row),
        isStopped: row.isStopped,
      );
    }

    for (final item in log.all) {
      if (only != null && item.scheduleId != only) continue;
      final at = item.record.scheduledAt;
      _noteSchedule(item.scheduleId, item.record);
      if (at.isBefore(from) || !at.isBefore(to)) continue;
      ((_records[_dayNumber(at)] ??= {})[item.scheduleId] ??= []).add(
        item.record,
      );
      _recordedNames[item.scheduleId] = item.name;
    }
  }

  /// Learns from [record] since when a schedule applies whose date is not
  /// stored.
  void _noteSchedule(String id, DoseRecord record) {
    final schedule = _medications[id]?.schedule;
    if (schedule == null) return;
    final at = record.scheduledAt;
    if (!(schedule.knownSince?.isAfter(at) ?? true)) return;
    final day = _dayNumber(at);
    final slot = record.slot;
    if (schedule.planned(at, slot)) {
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

  /// The record of the dose of [medication] at [slot].
  DoseRecord? _recordAt(DateTime slot, _Medication medication) => recordOfSlot(
    slot,
    _records[_dayNumber(slot)]?[medication.id] ?? const [],
    now: _now,
  );

  static (int, int)? _clock(DateTime? slot) =>
      slot == null ? null : (slot.hour, slot.minute);

  /// After a flight to the west, the local time of a stop can be ahead. A
  /// stopped medication has no dose to come all the same.
  bool _isOver(_Medication medication, DateTime due) =>
      medication.isStopped && due.isAfter(_now);

  /// The medications with a dose of [day] that has no set time.
  Set<String> anytimeOn(DateTime day) => {
    for (final medication in _medications.values)
      if (medication.schedule.hasAnytimeOn(day)) medication.id,
  };

  /// See [dosesToRecord].
  List<PlannedDose> openWithTimeOn(DateTime day) => [
    for (final medication in _medications.values)
      for (final slot in medication.schedule.slotsToRecordOn(day))
        if (!_isOver(medication, slot) &&
            _recordAt(slot, medication) == null &&
            !_log.isRecordedElsewhere(
              medication.id,
              slot: slot,
              day: day,
              now: _now,
            ))
          medication.dose(slot: slot),
  ]..sort((a, b) => a.slot!.compareTo(b.slot!));

  /// The doses planned on [day] by the schedule of that time, and the ones
  /// recorded on it outside the plan, such as one of a deleted medication. They
  /// are in the order of [PlannedDose.at], and open doses without a set time
  /// come last.
  List<PlannedDose> dosesOn(DateTime day, {bool includeUnplanned = true}) {
    final timed = <PlannedDose>[];
    final untimed = <PlannedDose>[];
    final matched = <DoseRecord>{};
    final recorded = _records[_dayNumber(day)] ?? const {};

    for (final medication in _medications.values) {
      for (final slot in medication.schedule.slotsOn(day)) {
        final record = _recordAt(slot, medication);
        if (record != null) {
          matched.add(record);
        } else if (_isOver(medication, slot) ||
            _log.isRecordedElsewhere(
              medication.id,
              slot: slot,
              day: day,
              now: _now,
            )) {
          continue;
        }
        timed.add(medication.dose(slot: slot, record: record));
      }
      if (medication.schedule.hasAnytimeOn(day) &&
          !_isOver(medication, _addDays(day, 1)) &&
          !recorded.containsKey(medication.id) &&
          !_log.isRecordedElsewhere(medication.id, day: day, now: _now)) {
        untimed.add(medication.dose(day: day));
      }
    }

    if (includeUnplanned) {
      final withSlots = {for (final dose in timed) dose.scheduleId};
      for (final MapEntry(key: id, value: records) in recorded.entries) {
        final medication = _medications[id];
        bool isUnscheduled(DoseRecord record) {
          if (!record.taken ||
              record.slot != null ||
              _log.isScheduledElsewhere(record)) {
            return false;
          }
          final others = records.where((other) => !identical(other, record));
          // The schedule of a deleted medication is known from its records only.
          return medication == null
              ? others.any((other) => other.slot != null)
              : withSlots.contains(id) ||
                    (medication.schedule.hasAnytimeOn(day) &&
                        others.any(
                          (other) =>
                              other.scheduledAt.isBefore(record.scheduledAt),
                        ));
        }

        for (final record in records) {
          if (matched.contains(record)) continue;
          // Two doses can have one local time after a trip. The second one is
          // in addition to the dose of that time.
          final slot =
              timed.any(
                (dose) => dose.scheduleId == id && dose.slot == record.slot,
              )
              ? null
              : record.slot;
          final dose = medication != null
              ? medication.dose(
                  slot: slot,
                  record: record,
                  isUnscheduled: isUnscheduled(record),
                )
              : PlannedDose(
                  scheduleId: id,
                  name: _recordedNames[id] ?? 'Medication',
                  slot: slot,
                  record: record,
                  isUnscheduled: isUnscheduled(record),
                  isDeleted: true,
                );
          (slot == null ? untimed : timed).add(dose);
        }
      }
    }
    final withTime = [...timed, ...untimed.where((dose) => !dose.isOpen)];
    // This sort keeps the order of two doses with one time.
    mergeSort(withTime, compare: (a, b) => a.at!.compareTo(b.at!));
    return [...withTime, ...untimed.where((dose) => dose.isOpen)];
  }

  /// Whether [medication] is one that the person has recorded before.
  static bool _isIn(DoseLog log, _Medication medication) => log.all.any(
    (dose) =>
        dose.scheduleId == medication.id ||
        isSameMedicationName(dose.name, medication.name),
  );

  /// The first planned dose on one of the seven days after [now]. [history] has
  /// every record.
  LaterDose? firstAfter(DateTime now, DoseLog history) {
    for (var offset = 1; offset <= 7; offset++) {
      final day = _addDays(now, offset);
      final doses = dosesOn(day, includeUnplanned: false);
      if (doses.isEmpty) continue;
      // Doses with a time come first.
      final slot = doses.first.slot;
      final medication = _medications[doses.first.scheduleId]!;
      return LaterDose(
        slot ?? day,
        hasTime: slot != null,
        isFirst:
            medication.schedule.beganAfterTimesOn(now) &&
            !_isIn(history, medication),
      );
    }
    return null;
  }

  /// The days of a chart.
  ///
  /// A day before today shows a dose without a record when the dose was on the
  /// schedule by then. For a schedule whose date is not stored, an earlier
  /// record has to prove that, because the person may have added the
  /// medication, the time, or the weekday since.
  List<DoseDay> chart(DateTime first, int count, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    bool counts(PlannedDose dose, DateTime day) {
      if (!dose.isOpen || !day.isBefore(today)) return true;
      final known = _medications[dose.scheduleId]?.schedule.knownSince;
      if (known != null && _dayNumber(day) >= _dayNumber(known)) return true;
      final since =
          _firstRecorded[(dose.scheduleId, day.weekday, _clock(dose.slot))];
      final old = _lastOnOldSchedule[dose.scheduleId];
      final number = _dayNumber(day);
      return since != null && number >= since && (old == null || number > old);
    }

    DoseDay dayOf(DateTime day) {
      final doses = <PlannedDose>[];
      final unknown = <String>{};
      for (final dose in dosesOn(day)) {
        if (counts(dose, day)) {
          doses.add(dose);
        } else {
          unknown.add(dose.scheduleId);
        }
      }
      return DoseDay(day: day, doses: doses, unknown: unknown);
    }

    return [for (var i = 0; i < count; i++) dayOf(_addDays(first, i))];
  }
}

class _Medication {
  final String id;
  final String name;
  final String details;
  final MedicationSchedule schedule;
  final bool isStopped;

  const _Medication({
    required this.id,
    required this.name,
    required this.details,
    required this.schedule,
    required this.isStopped,
  });

  /// A dose of this medication. A recorded one has the name it was recorded
  /// with and no details, because they may have changed since.
  PlannedDose dose({
    DateTime? slot,
    DoseRecord? record,
    DateTime? day,
    bool isUnscheduled = false,
  }) => PlannedDose(
    scheduleId: id,
    name: record?.name ?? name,
    details: record == null ? details : '',
    slot: slot,
    record: record,
    day: day,
    isUnscheduled: isUnscheduled,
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
