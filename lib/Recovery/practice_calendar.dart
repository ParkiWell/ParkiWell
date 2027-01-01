import 'package:flutter/material.dart';

import '../services/practice_week.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show GroupedRow;
import '../widgets/liquid_glass.dart';
import '../widgets/weekly_goal.dart' show sessionCount;
import 'recovery_data.dart' show exerciseCountRule;

/// The last four weeks as a calendar with every practice day filled in.
///
/// Each row is one week from Monday to Sunday. A filled day has at least one
/// session that counts, and today has a ring. The heading gives the totals in
/// words. The sessions are those of the weekly goals.
class PracticeCalendar extends StatelessWidget {
  /// The weeks shown, oldest first. The last one is the week of [today].
  final List<PracticeWeek> weeks;
  final DateTime today;

  /// Opens the Motion Coach results, which are the last row of the card. Null
  /// leaves the row out.
  final VoidCallback? onOpenResults;

  const PracticeCalendar({
    super.key,
    required this.weeks,
    required this.today,
    this.onOpenResults,
  });

  /// The days of [weeks] weeks up to the one of [today], oldest first. Calendar
  /// arithmetic keeps each one at midnight across a clock change.
  static List<DateTime> daysEndingOn(DateTime today, int weeks) {
    final monday = PracticeWeek.startOf(today);
    return [
      for (var i = 0; i < weeks * 7; i++)
        DateTime(monday.year, monday.month, monday.day - (weeks - 1) * 7 + i),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final days = daysEndingOn(today, weeks.length);
    final practiced = {
      for (final week in weeks)
        for (final at in week.movement.followedBy(week.speech))
          DateUtils.dateOnly(at),
    }.toList()..sort();
    final count = practiced.length;
    final headline = count == 0
        ? 'No practice days'
        : counted(count, 'practice day');
    final sessions = weeks.fold(0, (sum, week) => sum + week.done);
    final period = count == 0
        ? 'No sessions in the last ${weeks.length} weeks'
        : '${sessionCount(sessions)} in the last ${weeks.length} weeks';
    final isCombined = weeks.any((week) => week.combinesExercises);

    final calendar = Padding(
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
          if (isCombined) exerciseCountRule,
        ].join('. '),
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: WholeWordText(headline, style: textTheme.titleLarge),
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
            for (var week = 0; week < weeks.length; week++)
              Row(
                children: [
                  for (final day in days.skip(week * 7).take(7))
                    Expanded(
                      child: _DayMark(
                        day: day,
                        practiced: practiced.contains(day),
                        isToday: day == today,
                        isFuture: day.isAfter(today),
                      ),
                    ),
                ],
              ),
            if (isCombined)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, AppSpace.s3, 4, 0),
                child: Text(exerciseCountRule, style: textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          calendar,
          if (onOpenResults != null) ...[
            Divider(
              height: 1,
              indent: AppSpace.card,
              endIndent: AppSpace.card,
              color: colors.divider,
            ),
            GroupedRow(title: 'Motion Coach results', onTap: onOpenResults),
          ],
        ],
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
