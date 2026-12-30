/// Dates and times in words. Every screen reads them from here, so one moment
/// has the same name everywhere and follows the 24-hour setting of the device.
library;

import 'package:flutter/material.dart';

import 'log_timestamp.dart';

export 'log_timestamp.dart' show logMonthNames;

const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// A time of day in the format of the device: "7:29 PM" or "19:29".
String clockTime(BuildContext context, DateTime time) =>
    clockText(time, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));

/// [clockTime] for a time that was chosen without a day.
String timeOfDayText(BuildContext context, TimeOfDay time) =>
    clockTime(context, DateTime(2000, 1, 1, time.hour, time.minute));

/// [clockTime] for code without a context.
///
/// The space before "PM" is one where no line can end.
String clockText(DateTime time, {required bool is24Hour}) {
  final minute = time.minute.toString().padLeft(2, '0');
  if (is24Hour) return '${time.hour.toString().padLeft(2, '0')}:$minute';
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '$hour:$minute\u00A0${time.hour < 12 ? 'AM' : 'PM'}';
}

/// How many calendar days [day] is after [now].
int daysFrom(DateTime now, DateTime day) =>
    // UTC days are all 24 hours long, so a clock change never shifts the
    // difference between two calendar days.
    DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

String? _nearDay(DateTime day, DateTime now) => switch (daysFrom(now, day)) {
  0 => 'Today',
  -1 => 'Yesterday',
  _ => null,
};

String _withYear(String date, DateTime day, DateTime now) =>
    day.year == now.year ? date : '$date, ${day.year}';

/// "March 4", with the year when it is not the current one.
String calendarDay(DateTime day, DateTime now) =>
    _withYear('${logMonthNames[day.month - 1]} ${day.day}', day, now);

/// "Mar 4", with the year when it is not the current one.
String shortDate(DateTime day, DateTime now) => _withYear(
  '${logMonthNames[day.month - 1].substring(0, 3)} ${day.day}',
  day,
  now,
);

/// A calendar day on its own: "Today", "Yesterday", or "March 4".
String nearOrCalendarDay(DateTime day, DateTime now) =>
    _nearDay(day, now) ?? calendarDay(day, now);

/// A calendar day as a heading: "Today" or "Saturday, December 26".
String dayLabel(DateTime? day, DateTime now) => day == null
    ? 'Date unknown'
    : _nearDay(day, now) ??
          '${weekdayNames[day.weekday - 1]}, ${calendarDay(day, now)}';

/// A calendar day inside a line: "Today", "Sat, Dec 26", or "Dec 26, 2025".
String shortDayLabel(DateTime? day, DateTime now) {
  if (day == null) return 'Date unknown';
  final date = shortDate(day, now);
  return _nearDay(day, now) ??
      (day.year == now.year
          ? '${weekdayNames[day.weekday - 1].substring(0, 3)}, $date'
          : date);
}

/// A day inside a sentence: "today", "yesterday", "tomorrow", or "on March 4",
/// with the year when it is not the current one.
String relativeDay(DateTime day, DateTime now) => switch (daysFrom(now, day)) {
  0 => 'today',
  -1 => 'yesterday',
  1 => 'tomorrow',
  _ => 'on ${calendarDay(day, now)}',
};

/// "today at 2:40 PM".
String relativeMoment(
  DateTime moment,
  DateTime now, {
  required bool is24Hour,
}) => '${relativeDay(moment, now)} at ${clockText(moment, is24Hour: is24Hour)}';
