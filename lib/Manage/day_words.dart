import 'package:flutter/material.dart';

import '../utils/log_timestamp.dart';

const List<String> weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String? _nearDay(DateTime day, DateTime now) {
  bool isOffset(int days) =>
      DateUtils.isSameDay(day, DateTime(now.year, now.month, now.day + days));
  if (isOffset(0)) return 'Today';
  if (isOffset(-1)) return 'Yesterday';
  return null;
}

/// A calendar day as a heading: "Today" or "Saturday, December 26".
String dayLabel(DateTime? value, DateTime now) {
  if (value == null) return 'Date unknown';
  final date =
      '${weekdayNames[value.weekday - 1]}, '
      '${logMonthNames[value.month - 1]} ${value.day}';
  return _nearDay(value, now) ??
      (value.year == now.year ? date : '$date, ${value.year}');
}

/// A calendar day inside a line: "Today", "Sat, Dec 26", or "Dec 26, 2025".
String shortDayLabel(DateTime? value, DateTime now) {
  if (value == null) return 'Date unknown';
  final date = '${logMonthNames[value.month - 1].substring(0, 3)} ${value.day}';
  return _nearDay(value, now) ??
      (value.year == now.year
          ? '${weekdayNames[value.weekday - 1].substring(0, 3)}, $date'
          : '$date, ${value.year}');
}

/// A time of day in the format of the device.
String clockTime(BuildContext context, DateTime value) =>
    TimeOfDay.fromDateTime(value).format(context);

/// Joins items the way a sentence does: "a and b", or "a, b, and c".
String joinWords(List<String> items) => switch (items) {
  [] => '',
  [final only] => only,
  [final first, final second] => '$first and $second',
  _ => '${items.sublist(0, items.length - 1).join(', ')}, and ${items.last}',
};
