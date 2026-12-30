import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import 'dose_recorder.dart';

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

/// [scheduledLabel] for the card that asks about a dose. With large text it is
/// the time alone, so that the button below it stays in view.
String doseTiming(BuildContext context, DateTime? slot, DateTime now) {
  if (slot == null || !usesLargeText(context)) {
    return scheduledLabel(context, slot, now);
  }
  final time = clockTime(context, slot);
  return DateUtils.isSameDay(slot, now) ? time : '$time yesterday';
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
      : '$time on ${shortDate(at, now)}';
}

/// [clockTime] for a title. With large text it cannot break before "PM".
String titleTime(BuildContext context, DateTime time) {
  final text = clockTime(context, time);
  return usesLargeText(context) ? text.replaceFirst(' ', '\u00A0') : text;
}

/// "Mark as taken" for a screen reader, on a page with several such buttons.
String markAsTakenFor(BuildContext context, String name, DateTime? slot) =>
    'Mark $name, '
    '${slot == null ? 'Any time today' : clockTime(context, slot)}, as taken';

/// What an answer recorded, without the names: "Taken at 8:02 AM" or "Marked as
/// skipped".
String receiptTitle(BuildContext context, DoseReceipt receipt) {
  final time = receipt.takenAt;
  return switch (receipt.mark) {
    DoseMark.open => 'Dose record cleared',
    DoseMark.skipped => 'Marked as skipped',
    DoseMark.taken when time == null => 'Marked as taken',
    DoseMark.taken =>
      'Taken at ${titleTime(context, time!)}'
          '${DateUtils.isSameDay(time, receipt.at) ? '' : ' on ${shortDate(time, receipt.at)}'}',
  };
}

/// "Next dose tomorrow at 8:00 AM", or "Next dose on Friday at 8:00 AM".
String laterDoseLabel(BuildContext context, LaterDose dose, DateTime now) {
  final when = switch (daysFrom(now, dose.at)) {
    1 => 'tomorrow',
    // A week ahead, the name of the day alone could also mean today.
    7 => 'on ${dayLabel(dose.at, now)}',
    _ => 'on ${weekdayNames[dose.at.weekday - 1]}',
  };
  return dose.hasTime
      ? 'Next dose $when at ${clockTime(context, dose.at)}'
      : 'Next dose $when';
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
