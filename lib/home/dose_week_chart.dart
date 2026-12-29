import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import 'home_clock.dart';

/// Planned doses of this week, one mark for each dose.
///
/// A taken dose is a filled pill, and a planned dose without a record is an
/// outline. The difference is in the shape, so it reads without color.
class DoseWeekChart extends StatelessWidget {
  final List<DoseDay> days;
  final DateTime today;
  final VoidCallback onOpen;

  const DoseWeekChart({
    super.key,
    required this.days,
    required this.today,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final taken = days.fold(0, (sum, day) => sum + day.taken);
    // A share of the whole week would read as a shortfall on every day but
    // the last, so the sentence gives only the count.
    final summary = taken == 0
        ? 'No doses recorded yet this week.'
        : 'You recorded $taken ${taken == 1 ? 'dose' : 'doses'} as taken '
              'this week.';

    return Semantics(
      button: true,
      label: '$summary ${_describeDays()}',
      hint: 'Opens Medications',
      excludeSemantics: true,
      onTap: onOpen,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                summary,
                style: textTheme.titleMedium?.copyWith(height: 1.4),
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final day in days)
                    Expanded(
                      child: _DayColumn(
                        day: day,
                        isToday: DateUtils.isSameDay(day.day, today),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Filled marks are doses you recorded. Outlines come from '
                'your current schedule.',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textTertiary,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _describeDays() => [
    for (final day in days)
      if (day.planned > 0 || day.taken > 0)
        '${weekdayNames[day.day.weekday - 1]}, ${day.taken} of '
            '${math.max(day.planned, day.taken)}.',
  ].join(' ');
}

class _DayColumn extends StatelessWidget {
  final DoseDay day;
  final bool isToday;

  const _DayColumn({required this.day, required this.isToday});

  /// More marks than this do not fit a column. The number under the column
  /// then gives the rest.
  static const int _maxMarks = 8;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final total = math.max(day.planned, day.taken);
    // The marks keep their proportion when a day has more than fit.
    final shown = math.min(total, _maxMarks);
    final filled = total == 0 ? 0 : (day.taken * shown / total).floor();

    return Column(
      children: [
        for (var i = shown - 1; i >= 0; i--)
          Container(
            width: 26,
            height: 11,
            margin: const EdgeInsets.only(top: 4),
            decoration: ShapeDecoration(
              color: i < filled ? colors.medication : null,
              shape: StadiumBorder(
                side: i < filled
                    ? BorderSide.none
                    : BorderSide(color: colors.border, width: 1.3),
              ),
            ),
          ),
        const SizedBox(height: 10),
        Text(
          weekdayNames[day.day.weekday - 1].substring(0, 3),
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.3),
          maxLines: 1,
          style: textTheme.labelMedium?.copyWith(
            color: isToday ? colors.textPrimary : colors.textTertiary,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
