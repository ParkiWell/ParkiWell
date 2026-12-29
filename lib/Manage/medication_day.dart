import 'package:flutter/material.dart';

import '../services/medication_reminder_service.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import 'day_words.dart';

/// The doses to act on or to expect next. They share one planned time, or
/// it is a single group without a set time.
@immutable
class DoseMoment {
  final DosePhase phase;
  final List<PlannedDose> doses;

  const DoseMoment(this.phase, this.doses);

  DateTime? get slot => doses.first.slot;
}

/// Every dose of one day, in time order.
class MedicationDay {
  final List<PlannedDose> doses;

  const MedicationDay(this.doses);

  /// Reads the same plan that Home shows, so both agree on every dose.
  factory MedicationDay.of(Singleton singleton, DateTime now) {
    final plan = TodayPlan.build(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      medicationEvents: singleton.medicationEvents,
      log: const [],
      recoverySessions: const [],
      movementGoal: 0,
      speechGoal: 0,
      now: now,
    );
    return MedicationDay([for (final item in plan.timelineAt(now)) ?item.dose]);
  }

  int get takenCount => doses.where((dose) => dose.isTaken).length;
  int get skippedCount => doses.where((dose) => dose.isSkipped).length;

  bool get isComplete =>
      doses.isNotEmpty && doses.every((dose) => !dose.isOpen);

  List<PlannedDose> forSchedule(String scheduleId) =>
      doses.where((dose) => dose.scheduleId == scheduleId).toList();

  /// Null when nothing is left. The dose that Home leads with comes first,
  /// then doses with no set time, then the next planned one.
  DoseMoment? nextMoment(DateTime now) {
    final open = doses.where((dose) => dose.isOpen).toList();
    final timed = open.where((dose) => dose.slot != null).toList()
      ..sort((a, b) => a.slot!.compareTo(b.slot!));
    final anyTime = open.where((dose) => dose.slot == null).toList();

    final first = timed.isEmpty ? null : TodayPlan.leadingDose(timed, now);
    final phase = first?.phaseAt(now);
    if (anyTime.isNotEmpty && (phase == null || phase == DosePhase.later)) {
      return DoseMoment(DosePhase.anytime, anyTime);
    }
    if (first == null || phase == null) return null;
    return DoseMoment(phase, [
      for (final dose in timed)
        if (dose.slot == first.slot) dose,
    ]);
  }

  /// When the phase of a dose or the day itself next changes without a new
  /// record.
  DateTime nextChange(DateTime now) {
    final changes = [
      DateTime(now.year, now.month, now.day + 1),
      for (final dose in doses)
        if (dose.slot case final slot?) ...[
          slot.subtract(PlannedDose.leadTime),
          // The page leads with a dose from its own time on.
          slot,
          // A dose is overdue only after the grace period, so the check runs
          // just past its end.
          slot.add(PlannedDose.grace + const Duration(seconds: 1)),
          slot.add(TodayPlan.carryOver + const Duration(seconds: 1)),
        ],
    ].where((time) => time.isAfter(now)).toList()..sort();
    return changes.first;
  }
}

extension DoseOutcome on PlannedDose {
  bool get isTaken => record?.taken ?? false;
  bool get isSkipped => !(record?.taken ?? true);
}

/// Recorded doses of one medication, newest first.
List<DoseRecord> doseHistory(Singleton singleton, String scheduleId) {
  // Two events can exist for one dose after a change on two devices. The
  // newest one is the answer.
  final newest = <DateTime, ({String stamp, DoseRecord? record})>{};
  for (final event in singleton.medicationEvents) {
    if (event['schedule_id']?.toString() != scheduleId) continue;
    final at = DateTime.tryParse('${event['scheduled_at']}')?.toLocal();
    if (at == null) continue;
    final stamp = event['client_updated_at']?.toString() ?? '';
    final known = newest[at];
    if (known != null && known.stamp.compareTo(stamp) > 0) continue;
    final taken = event['status'] == 'taken';
    newest[at] = (
      stamp: stamp,
      // Any other status means that the answer was cleared.
      record: taken || event['status'] == 'skipped'
          ? DoseRecord(
              taken: taken,
              scheduledAt: at,
              takenAt: taken
                  ? DateTime.tryParse('${event['taken_at']}')?.toLocal()
                  : null,
            )
          : null,
    );
  }
  return [for (final item in newest.values) ?item.record]
    ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
}

/// One saved medication: `[name, details, days]` and optional dose times.
class MedicationEntry {
  final String id;
  final String name;
  final String details;
  final String daysText;
  final Set<int> weekdays;
  final List<TimeOfDay> times;

  MedicationEntry(this.id, List<String> row)
    : name = _cell(row, 0).isEmpty ? 'Medication' : _cell(row, 0),
      details = _cell(row, 1),
      daysText = _cell(row, 2),
      weekdays = MedicationReminderService.weekdaysFromScheduleText(
        _cell(row, 2),
      ),
      times = MedicationReminderService.doseTimesFromText(_cell(row, 3))
        ..sort(compareTimes);

  static String _cell(List<String> row, int index) =>
      index < row.length ? row[index].trim() : '';

  /// The saved medication with [id], or null after it was deleted.
  static MedicationEntry? find(Singleton singleton, String id) {
    final index = singleton.scheduleIDs.indexOf(id);
    if (index < 0 || index >= singleton.schedule.length) return null;
    return MedicationEntry(id, singleton.schedule[index]);
  }

  static List<MedicationEntry> readAll(Singleton singleton) => [
    for (
      var i = 0;
      i < singleton.schedule.length && i < singleton.scheduleIDs.length;
      i++
    )
      MedicationEntry(singleton.scheduleIDs[i], singleton.schedule[i]),
  ];

  bool isDueOn(DateTime day) => weekdays.contains(day.weekday);

  /// The first planned dose after [from] on a later day. The time of day is
  /// midnight when the medication has no dose times.
  DateTime? _nextDayWithDose(DateTime from) {
    for (var offset = 1; offset <= 7; offset++) {
      final day = DateTime(from.year, from.month, from.day + offset);
      if (!isDueOn(day)) continue;
      return times.isEmpty ? day : _at(day, times.first);
    }
    return null;
  }

  static DateTime _at(DateTime day, TimeOfDay time) =>
      DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

/// The first planned dose on a later day.
@immutable
class NextDose {
  final DateTime at;

  /// False when the medication has days but no dose times.
  final bool hasTime;

  const NextDose(this.at, {required this.hasTime});

  static NextDose? after(Iterable<MedicationEntry> entries, DateTime now) {
    NextDose? first;
    for (final entry in entries) {
      final at = entry._nextDayWithDose(now);
      if (at == null || (first != null && !at.isBefore(first.at))) continue;
      first = NextDose(at, hasTime: entry.times.isNotEmpty);
    }
    return first;
  }

  /// "Next dose tomorrow at 8:00 AM", or "Next dose on Friday at 8:00 AM".
  String describe(BuildContext context) {
    final now = DateTime.now();
    final days = DateTime.utc(
      at.year,
      at.month,
      at.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final when = switch (days) {
      1 => 'tomorrow',
      // A week ahead, the name of the day alone could also mean today.
      7 => 'on ${dayLabel(at, now)}',
      _ => 'on ${weekdayNames[at.weekday - 1]}',
    };
    return hasTime
        ? 'Next dose $when at ${clockTime(context, at)}'
        : 'Next dose $when';
  }
}

int compareTimes(TimeOfDay a, TimeOfDay b) =>
    (a.hour * 60 + a.minute) - (b.hour * 60 + b.minute);

/// The saved form of a set of ISO weekdays: "Everyday", or the names in
/// week order. The reminder service and the charts read this text.
String storedDays(Set<int> weekdays) {
  if (weekdays.length == 7) return 'Everyday';
  final names = [
    for (var day = 1; day <= 7; day++)
      if (weekdays.contains(day)) weekdayNames[day - 1],
  ];
  return 'Every ${names.join(', ')}';
}

/// The saved form of dose times: "08:00,13:30", in day order.
String storedTimes(Iterable<TimeOfDay> times) {
  String two(int value) => value.toString().padLeft(2, '0');
  return (times.toList()..sort(compareTimes))
      .map((time) => '${two(time.hour)}:${two(time.minute)}')
      .join(',');
}

/// A schedule in words: "Every day at 8:00 AM and 6:00 PM".
///
/// [daysText] is shown as it was written when no weekday can be read from
/// it, because an earlier version accepted free text.
String describeDaysAndTimes(
  BuildContext context, {
  required Set<int> weekdays,
  required Iterable<TimeOfDay> times,
  String daysText = '',
}) {
  final days = switch (weekdays.toList()..sort()) {
    [] => daysText.isEmpty ? 'No days selected' : daysText,
    [1, 2, 3, 4, 5, 6, 7] => 'Every day',
    [1, 2, 3, 4, 5] => 'Weekdays',
    [6, 7] => 'Weekends',
    final some => joinWords([for (final day in some) weekdayNames[day - 1]]),
  };
  if (times.isEmpty) return days;
  final clock = joinWords([for (final time in times) time.format(context)]);
  return '$days at $clock';
}
