import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import 'dose_recorder.dart';

/// The name of a [PlannedDose.isUnscheduled].
const String unscheduledDose = 'Unscheduled dose';

/// When a dose is planned: "Scheduled for 8:00 AM". A null [slot] belongs to
/// a medication without set times: "Any time today", or "Any time on Monday,
/// December 28" for an earlier [day].
String scheduledLabel(
  BuildContext context,
  DateTime? slot,
  DateTime now, {
  DateTime? day,
}) => slot == null
    ? 'Any time ${_dayInSentence(day ?? now, now)}'
    : 'Scheduled for ${_slotTime(context, slot, now)}';

/// "today", "yesterday", or "on Monday, December 28".
String _dayInSentence(DateTime day, DateTime now) =>
    daysFrom(now, day).abs() < 2
    ? relativeDay(day, now)
    : 'on ${dayLabel(day, now)}';

/// [scheduledLabel] for the card and the sheet that ask about a dose. In the
/// small card and with large text it is the time alone, which leaves room for the
/// button below it.
String doseTiming(
  BuildContext context,
  DateTime? slot,
  DateTime now, {
  DateTime? day,
  bool isShort = false,
}) => slot != null && (isShort || usesLargeText(context))
    ? _slotTime(context, slot, now)
    : scheduledLabel(context, slot, now, day: day);

/// "8:00 AM", with the day when it is not today.
String _slotTime(BuildContext context, DateTime slot, DateTime now) {
  final time = clockTime(context, slot);
  return switch (daysFrom(now, slot)) {
    0 => time,
    -1 => '$time yesterday',
    _ => '$time on ${shortDayLabel(slot, now)}',
  };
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

/// "Mark as taken" for a screen reader, on a page with several such buttons.
String markAsTakenFor(BuildContext context, String name, DateTime? slot) =>
    'Mark $name, '
    '${slot == null ? 'any time today' : clockTime(context, slot)}, as taken';

/// What an answer recorded, without the names: "Taken at 8:02 AM" or "Marked as
/// skipped".
String receiptTitle(BuildContext context, DoseReceipt receipt) {
  final time = receipt.takenAt;
  return switch (receipt.mark) {
    DoseMark.open => 'Dose record removed',
    DoseMark.skipped => 'Marked as skipped',
    DoseMark.taken when time == null => 'Marked as taken',
    DoseMark.taken =>
      'Taken at ${clockTime(context, time!)}'
          '${DateUtils.isSameDay(time, receipt.at) ? '' : ' on ${shortDate(time, receipt.at)}'}',
  };
}

/// "Next dose tomorrow at 8:00 AM", or "Next dose on Friday at 8:00 AM".
String laterDoseLabel(BuildContext context, LaterDose dose, DateTime now) =>
    'Next dose ${laterDoseTime(context, dose, now)}';

/// "tomorrow at 8:00 AM", or "on Friday" for a dose without a set time.
String laterDoseTime(BuildContext context, LaterDose dose, DateTime now) {
  final day = switch (daysFrom(now, dose.at)) {
    1 => 'tomorrow',
    // A week ahead, the name of the day alone could also mean today.
    7 => 'on ${dayLabel(dose.at, now)}',
    _ => 'on ${weekdayNames[dose.at.weekday - 1]}',
  };
  return dose.hasTime ? '$day at ${clockTime(context, dose.at)}' : day;
}

/// "First dose: Friday at 8:00 AM", for a [LaterDose.isFirst].
String firstDoseLabel(BuildContext context, LaterDose dose, DateTime now) {
  final day = switch (daysFrom(now, dose.at)) {
    1 => 'tomorrow',
    // A week ahead, the name of the day alone could also mean today.
    7 => dayLabel(dose.at, now),
    _ => weekdayNames[dose.at.weekday - 1],
  };
  return 'First dose: $day at ${clockTime(context, dose.at)}';
}

/// Stands where every listed dose has a record. [isPartial] is for a day on which
/// a schedule began after some of its times, see `TodayPlan.unlisted`.
String completeDayLabel({required bool isPartial}) => isPartial
    ? 'Nothing more to record today'
    : "All of today's doses are recorded";

/// What the app knows about a dose. One of today that is still open is "Not
/// recorded yet", and an earlier one "Not recorded", because the app cannot tell
/// whether it was taken.
String doseStatus(BuildContext context, PlannedDose dose, DateTime now) {
  if (dose.record case final record?) return recordLabel(context, record, now);
  return switch (dose.phaseAt(now)) {
    DosePhase.due || DosePhase.later => 'Scheduled',
    _ when dose.day != null && !DateUtils.isSameDay(dose.day, now) =>
      'Not recorded',
    _ => 'Not recorded yet',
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
