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
  /// Shortly after midnight, they include the late ones of the evening before.
  final List<PlannedDose> doses;

  /// Midnight of the day. Null when all [doses] are of one day.
  final DateTime? date;

  /// Monday to Sunday of this week, with all medications.
  final List<DoseDay> week;

  /// See [TodayPlan.unlisted].
  final Set<String> unlisted;

  /// See [TodayPlan.anytime].
  final Set<String> anytime;

  const MedicationDay(
    this.doses, {
    this.date,
    this.week = const [],
    this.unlisted = const {},
    this.anytime = const {},
  });

  /// Reads the same plan that Home shows, so both agree on every dose.
  factory MedicationDay.of(Singleton singleton, DateTime now) {
    final plan = TodayPlan.build(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      doses: singleton.doses,
      symptoms: const [],
      recoverySessions: const [],
      movementGoal: 0,
      speechGoal: 0,
      now: now,
    );
    return MedicationDay(
      [for (final item in plan.timelineAt(now)) ?item.dose],
      date: plan.day,
      week: plan.doseWeek,
      unlisted: plan.unlisted,
      anytime: plan.anytime,
    );
  }

  /// The [doses] without the ones of the evening before.
  Iterable<PlannedDose> get _own =>
      date == null ? doses : doses.where((dose) => dose.day == date);

  int get takenCount => _own.where((dose) => dose.isTaken).length;
  int get skippedCount => _own.where((dose) => dose.isSkipped).length;

  /// How many of the listed [doses] have a record.
  int get recordedCount => doses.where((dose) => !dose.isOpen).length;

  /// The doses that need a record at [now].
  List<PlannedDose> waitingAt(DateTime now) => [
    for (final dose in doses)
      if (dose.isOpen && dose.phaseAt(now) != DosePhase.later) dose,
  ];

  /// Whether every listed dose has a record.
  bool get isRecorded =>
      doses.isNotEmpty && doses.every((dose) => !dose.isOpen);

  /// Whether the day has a scheduled dose and every listed one has a record. See
  /// [hasScheduledDose].
  bool get isComplete => isRecorded && hasScheduledDose(_own, anytime);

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

/// When the last dose of a medication was taken, or null without any.
DateTime? lastTaken(Singleton singleton, String scheduleId) {
  DateTime? last;
  for (final record in singleton.doses.of(scheduleId)) {
    final at = record.takenAt;
    if (at != null && (last?.isBefore(at) ?? true)) last = at;
  }
  return last;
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

  /// See [MedicationRow.isAsNeeded].
  final bool isAsNeeded;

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
      isAsNeeded = row.isAsNeeded,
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

/// "Tracking stopped today", or "Tracking stopped on March 4".
String stoppedLabel(DateTime at, DateTime now) => switch (daysFrom(at, now)) {
  0 => 'Tracking stopped today',
  1 => 'Tracking stopped yesterday',
  _ => 'Tracking stopped on ${calendarDay(at, now)}',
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

/// Where the control for one more time opens, so that few steps lead to the time
/// that the person wants.
///
/// Most schedules start in the morning, and their doses are some hours apart. It
/// is never one of the times in [chosen].
TimeOfDay suggestedDoseTime(Set<TimeOfDay> chosen) {
  const morning = TimeOfDay(hour: 7, minute: 0);
  if (chosen.every((time) => time.hour >= 12)) return morning;
  final last = chosen.reduce((a, b) => compareTimes(a, b) > 0 ? a : b);
  const latest = TimeOfDay(hour: 22, minute: 0);
  final later = TimeOfDay(hour: last.hour + 4, minute: last.minute);
  final next = compareTimes(later, latest) > 0 ? latest : later;
  return [
    for (var hour = next.hour; hour >= 0; hour--) next.replacing(hour: hour),
    for (var hour = next.hour + 1; hour < 24; hour++)
      next.replacing(hour: hour),
  ].firstWhere((time) => !chosen.contains(time), orElse: () => next);
}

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

/// The days of a schedule in words: "Every day", "Weekdays", or "Monday and
/// Friday".
///
/// [daysText] is shown as it was written when no weekday can be read from it,
/// such as "As needed" or the free text of an earlier version.
String describeDays(Set<int> weekdays, {String daysText = ''}) =>
    switch (weekdays.toList()..sort()) {
      [] => daysText.isEmpty ? 'No days selected' : daysText,
      [1, 2, 3, 4, 5, 6, 7] => 'Every day',
      [1, 2, 3, 4, 5] => 'Weekdays',
      [6, 7] => 'Weekends',
      final some => joinWords([for (final day in some) weekdayNames[day - 1]]),
    };

/// A schedule in words: "Every day at 8:00 AM and 6:00 PM", or "Every day, at any
/// time". See [describeDays].
String describeDaysAndTimes(
  BuildContext context, {
  required Set<int> weekdays,
  required Iterable<TimeOfDay> times,
  String daysText = '',
}) {
  final days = describeDays(weekdays, daysText: daysText);
  if (times.isEmpty) return weekdays.isEmpty ? days : '$days, at any time';
  final clock = joinWords([
    for (final time in times) timeOfDayText(context, time),
  ]);
  return '$days at $clock';
}
