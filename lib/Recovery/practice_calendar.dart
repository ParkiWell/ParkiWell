import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/weekly_goal.dart' show sessionCount;

/// The last four weeks as a calendar with every practice day filled in.
///
/// Each row is one week from Monday to Sunday. A filled day has at least one
/// session, and today has a ring. The heading gives the totals in words.
class PracticeCalendar extends StatelessWidget {
  static const int weeks = 4;

  final Map<DateTime, int> sessionsByDay;
  final DateTime today;

  const PracticeCalendar({
    super.key,
    required this.sessionsByDay,
    required this.today,
  });

  /// The days shown, oldest first. Calendar arithmetic keeps each one at
  /// midnight across a clock change.
  static List<DateTime> daysEndingOn(DateTime today) {
    final monday = today.day - (today.weekday - DateTime.monday);
    return [
      for (var i = 0; i < weeks * 7; i++)
        DateTime(today.year, today.month, monday - (weeks - 1) * 7 + i),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final days = daysEndingOn(today);
    final practiced = days.where(sessionsByDay.containsKey).toList();
    final count = practiced.length;
    final headline = count == 0
        ? 'No practice days'
        : '$count practice ${count == 1 ? 'day' : 'days'}';
    final sessions = practiced.fold(0, (sum, day) => sum + sessionsByDay[day]!);
    final period = count == 0
        ? 'No sessions in the last $weeks weeks'
        : '${sessionCount(sessions)} in the last $weeks weeks';

    return GlassSurface(
      padding: const EdgeInsets.all(AppSpace.card),
      child: Semantics(
        container: true,
        // One sentence replaces 28 separate numbers for a screen reader.
        label: [
          '$headline. $period',
          if (practiced.isNotEmpty)
            practiced.reversed
                .map((day) => '${logMonthNames[day.month - 1]} ${day.day}')
                .join(', '),
        ].join('. '),
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(headline, style: textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text(period, style: textTheme.bodyMedium),
            ),
            const SizedBox(height: AppSpace.s4),
            Row(
              children: [
                for (final name in weekdayNames)
                  Expanded(
                    child: Text(
                      name[0],
                      textAlign: TextAlign.center,
                      // One of seven fixed columns, like the days below it.
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.3),
                      style: textTheme.labelMedium?.copyWith(
                        color: colors.textTertiary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var week = 0; week < weeks; week++)
              Row(
                children: [
                  for (final day in days.skip(week * 7).take(7))
                    Expanded(
                      child: _DayMark(
                        day: day,
                        practiced: sessionsByDay.containsKey(day),
                        isToday: day == today,
                        isFuture: day.isAfter(today),
                      ),
                    ),
                ],
              ),
            const SizedBox(height: AppSpace.s3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'Filled circles are practice days.',
                style: textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayMark extends StatelessWidget {
  final DateTime day;
  final bool practiced;
  final bool isToday;
  final bool isFuture;

  /// A circle fills the row on a phone. A tablet has wider columns and
  /// keeps the same circles.
  static const double _rowHeight = 46;

  const _DayMark({
    required this.day,
    required this.practiced,
    required this.isToday,
    required this.isFuture,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: _rowHeight,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: practiced ? colors.primary : null,
            border: isToday && !practiced
                ? Border.all(color: colors.primary, width: 2)
                : null,
          ),
          child: Center(
            child: Text(
              '${day.day}',
              // The circle takes a seventh of the width, so its number stops
              // growing at 1.3x.
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: practiced
                    ? colors.textOnPrimary
                    : isFuture
                    ? colors.textTertiary
                    : colors.textSecondary,
                fontWeight: practiced || isToday
                    ? FontWeight.w700
                    : FontWeight.w400,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
