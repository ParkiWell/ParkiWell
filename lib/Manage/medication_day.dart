import 'package:flutter/material.dart';

import '../services/dose_changes.dart' show isSameMedicationName;
import '../services/medication_reminder_service.dart';
import '../services/record_rows.dart';
import '../services/today_plan.dart';
import '../singleton.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';

/// Every dose of one day, in time order.
class MedicationDay {
  final List<PlannedDose> doses;

  /// Monday to Sunday of this week, with all medications.
  final List<DoseDay> week;

  const MedicationDay(this.doses, {this.week = const []});

  /// Reads the same plan that Home shows, so both agree on every dose.
  factory MedicationDay.of(Singleton singleton, DateTime now) {
    final plan = TodayPlan.build(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      doses: singleton.doses,
      log: const [],
      recoverySessions: const [],
      movementGoal: 0,
      speechGoal: 0,
      now: now,
    );
    return MedicationDay([
      for (final item in plan.timelineAt(now)) ?item.dose,
    ], week: plan.doseWeek);
  }

  int get takenCount => doses.where((dose) => dose.isTaken).length;
  int get skippedCount => doses.where((dose) => dose.isSkipped).length;

  /// The doses that need a record at [now].
  List<PlannedDose> waitingAt(DateTime now) => [
    for (final dose in doses)
      if (dose.isOpen && dose.phaseAt(now) != DosePhase.later) dose,
  ];

  bool get isComplete =>
      doses.isNotEmpty && doses.every((dose) => !dose.isOpen);

  List<PlannedDose> forSchedule(String scheduleId) =>
      doses.where((dose) => dose.scheduleId == scheduleId).toList();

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

/// Whether [dose] was taken in addition to the other doses of its day, [doses].
/// It has no scheduled time, and the day has one that is scheduled or an earlier
/// one without a time.
bool isAdditionalDose(PlannedDose dose, Iterable<PlannedDose> doses) {
  final record = dose.record;
  if (record == null || !record.taken || dose.slot != null) return false;
  return doses.any(
    (other) =>
        !identical(other, dose) &&
        other.scheduleId == dose.scheduleId &&
        (other.slot != null ||
            (other.record?.scheduledAt.isBefore(record.scheduledAt) ?? false)),
  );
}

/// Recorded doses of one medication, newest first.
List<DoseRecord> doseHistory(Singleton singleton, String scheduleId) =>
    [...singleton.doses.of(scheduleId)]..sort((a, b) {
      final order = b.scheduledAt.compareTo(a.scheduledAt);
      return order != 0
          ? order
          : b.scheduledMoment.compareTo(a.scheduledMoment);
    });

/// One saved medication, read for the screens from its [MedicationRow].
class MedicationEntry {
  final String id;
  final String name;
  final String details;
  final String daysText;
  final Set<int> weekdays;
  final List<TimeOfDay> times;

  /// When the person stopped the medication. Null while it is in use.
  final DateTime? endsAt;

  MedicationEntry(String id, List<String> row) : this._(id, MedicationRow(row));

  MedicationEntry._(this.id, MedicationRow row)
    : name = row.name.trim().isEmpty ? 'Medication' : row.name.trim(),
      details = row.details.trim(),
      daysText = row.days.trim(),
      weekdays = MedicationReminderService.weekdaysFromScheduleText(row.days),
      times = MedicationReminderService.doseTimesFromText(row.times)
        ..sort(compareTimes),
      endsAt = row.endsAt;

  bool get isStopped => endsAt != null;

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
}

/// "Every day at 8:00 AM" for a saved medication.
String describeSchedule(BuildContext context, MedicationEntry entry) =>
    describeDaysAndTimes(
      context,
      weekdays: entry.weekdays,
      times: entry.times,
      daysText: entry.daysText,
    );

/// "Stopped today", "Stopped yesterday", or "Stopped on March 4".
String stoppedLabel(DateTime at, DateTime now) => switch (daysFrom(at, now)) {
  0 => 'Stopped today',
  1 => 'Stopped yesterday',
  _ => 'Stopped on ${calendarDay(at, now)}',
};

/// The names that more than one medication in use has, each once.
List<String> repeatedNames(Iterable<MedicationEntry> entries) {
  final seen = <String>[];
  final repeated = <String>[];
  for (final entry in entries) {
    if (entry.isStopped) continue;
    bool isSame(String other) => isSameMedicationName(other, entry.name);
    final first = seen.where(isSame).firstOrNull;
    if (first == null) {
      seen.add(entry.name);
    } else if (!repeated.contains(first)) {
      repeated.add(first);
    }
  }
  return repeated;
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
  final clock = joinWords([
    for (final time in times) timeOfDayText(context, time),
  ]);
  return '$days at $clock';
}
