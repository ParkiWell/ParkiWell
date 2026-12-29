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

/// A calendar day in the words a person uses for it.
String dayLabel(DateTime? value, DateTime now) {
  if (value == null) return 'Date unknown';
  final day = DateTime(value.year, value.month, value.day);
  DateTime offset(int days) => DateTime(now.year, now.month, now.day + days);
  if (day == offset(0)) return 'Today';
  if (day == offset(-1)) return 'Yesterday';
  if (day == offset(1)) return 'Tomorrow';
  final weekday = weekdayNames[day.weekday - 1];
  if (day.isAfter(offset(-7)) && day.isBefore(offset(7))) return weekday;
  final date = '${logMonthNames[day.month - 1]} ${day.day}';
  return day.year == now.year ? '$weekday, $date' : '$date, ${day.year}';
}

/// A time of day in the format of the device.
String clockTime(BuildContext context, DateTime value) =>
    TimeOfDay.fromDateTime(value).format(context);

/// Joins items the way a sentence does: "a, b and c".
String joinWords(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
