import '../utils/log_timestamp.dart' show logMonthNames;

/// "2:40 PM".
String clockTime(DateTime moment) {
  final hour = moment.hour % 12 == 0 ? 12 : moment.hour % 12;
  final minute = moment.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${moment.hour < 12 ? 'AM' : 'PM'}';
}

/// "today", "yesterday", "tomorrow", or "on March 4", with the year when it
/// is not the current one.
String relativeDay(DateTime moment, DateTime now) {
  // UTC days are all 24 hours long, so a clock change never shifts the
  // difference between two calendar days.
  final days = DateTime.utc(
    moment.year,
    moment.month,
    moment.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    0 => 'today',
    -1 => 'yesterday',
    1 => 'tomorrow',
    _ => 'on ${calendarDay(moment, now)}',
  };
}

/// "March 4", with the year when it is not the current one.
String calendarDay(DateTime moment, DateTime now) {
  final day = '${logMonthNames[moment.month - 1]} ${moment.day}';
  return moment.year == now.year ? day : '$day, ${moment.year}';
}

/// "today at 2:40 PM".
String relativeMoment(DateTime moment, DateTime now) =>
    '${relativeDay(moment, now)} at ${clockTime(moment)}';

/// Capitalizes the first letter of a phrase that starts a sentence.
String sentence(String phrase) =>
    phrase.isEmpty ? phrase : phrase[0].toUpperCase() + phrase.substring(1);

/// "1 change" or "3 changes".
String counted(int count, String singular, [String? plural]) =>
    '$count ${count == 1 ? singular : plural ?? '${singular}s'}';

/// "a", "a and b", or "a, b, and c".
String listed(List<String> items) => switch (items) {
  [] => '',
  [final only] => only,
  [final first, final second] => '$first and $second',
  [...final rest, final last] => '${rest.join(', ')}, and $last',
};
