import 'package:flutter/material.dart';

import '../Manage/day_words.dart' show joinWords, shortDayLabel;
import '../services/today_plan.dart';
import '../utils/log_timestamp.dart' show logMonthNames;
import 'home_clock.dart';

/// When a dose is planned: "Scheduled for 8:00 AM". A null [slot] belongs to
/// a medication without set times.
String scheduledLabel(BuildContext context, DateTime? slot, DateTime now) {
  if (slot == null) return 'Any time today';
  final time = 'Scheduled for ${clockTime(context, slot)}';
  if (DateUtils.isSameDay(slot, now)) return time;
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  return DateUtils.isSameDay(slot, yesterday)
      ? '$time yesterday'
      : '$time on ${shortDayLabel(slot, now)}';
}

/// What a record says: "Taken at 9:15 AM" or "Skipped". The date is added when
/// a dose was taken on another day than the one it belongs to.
String recordLabel(BuildContext context, DoseRecord record, DateTime now) {
  if (!record.taken) return 'Skipped';
  final at = record.takenAt;
  if (at == null) return 'Taken';
  final time = 'Taken at ${clockTime(context, at)}';
  return DateUtils.isSameDay(at, record.scheduledAt)
      ? time
      : '$time on ${dateWords(at, now)}';
}

/// "Dec 26" inside a sentence, with the year when it is not this one.
String dateWords(DateTime day, DateTime now) {
  final date = '${logMonthNames[day.month - 1].substring(0, 3)} ${day.day}';
  return day.year == now.year ? date : '$date, ${day.year}';
}

/// What the app knows about a dose. An open dose is "Not recorded", because
/// the app cannot tell whether it was taken.
String doseStatus(BuildContext context, PlannedDose dose, DateTime now) {
  if (dose.record case final record?) return recordLabel(context, record, now);
  return switch (dose.phaseAt(now)) {
    DosePhase.due || DosePhase.later => 'Scheduled',
    _ => 'Not recorded',
  };
}

/// The recorded outcomes of a day: "4 doses taken, 1 skipped".
String doseCounts({required int taken, required int skipped}) {
  String doses(int count) => count == 1 ? '1 dose' : '$count doses';
  if (taken == 0) return '${doses(skipped)} skipped';
  final text = '${doses(taken)} taken';
  return skipped == 0 ? text : '$text, $skipped skipped';
}

/// Names in a sentence. More than three would hide the rest of it, so they
/// become a number.
String doseNames(List<PlannedDose> doses) => doses.length > 3
    ? '${doses.length} medications'
    : joinWords([for (final dose in doses) dose.name]);
