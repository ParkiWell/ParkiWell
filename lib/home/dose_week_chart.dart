import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import 'dose_legend.dart';
import 'home_clock.dart';

/// Planned doses of this week, one mark for each dose.
///
/// A dose marked as taken is a filled pill, and any other planned dose is an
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
    final textTheme = Theme.of(context).textTheme;
    final taken = days.fold(0, (sum, day) => sum + day.taken);
    // A share of the whole week would read as a shortfall on every day but
    // the last, so the sentence gives only the count.
    final summary = switch (taken) {
      0 => 'No doses marked as taken this week.',
      1 => 'You marked 1 dose as taken this week.',
      _ => 'You marked $taken doses as taken this week.',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(summary, style: textTheme.bodyLarge),
        const SizedBox(height: AppSpace.s4),
        Semantics(
          label: _describeDays(),
          excludeSemantics: true,
          child: Row(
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
        ),
        const SizedBox(height: AppSpace.s4),
        const DoseLegend([
          (_Mark(isTaken: true), 'Taken'),
          (_Mark(isTaken: false), 'Scheduled, not marked as taken'),
        ]),
        const SizedBox(height: AppSpace.s2),
        Center(
          child: TextActionButton(text: 'View medications', onPressed: onOpen),
        ),
      ],
    );
  }

  String _describeDays() => [
    for (final day in days)
      if (day.planned > 0 || day.taken > 0)
        '${weekdayNames[day.day.weekday - 1]}: ${day.taken} of '
            '${math.max(day.planned, day.taken)} doses taken.',
  ].join(' ');
}

class _Mark extends StatelessWidget {
  final bool isTaken;

  const _Mark({required this.isTaken});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      width: 26,
      height: 12,
      decoration: ShapeDecoration(
        color: isTaken ? colors.medication : null,
        shape: StadiumBorder(
          side: isTaken
              ? BorderSide.none
              : BorderSide(color: colors.border, width: 1.5),
        ),
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  final DoseDay day;
  final bool isToday;

  const _DayColumn({required this.day, required this.isToday});

  /// More marks than this make the column taller than the rest of the page.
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
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s1),
            child: _Mark(isTaken: i < filled),
          ),
        const SizedBox(height: AppSpace.s2),
        Text(
          weekdayNames[day.day.weekday - 1].substring(0, 3),
          // Seven labels share the width of the chart.
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.3),
          maxLines: 1,
          style: textTheme.labelMedium?.copyWith(
            color: isToday ? colors.textPrimary : null,
            fontWeight: isToday ? FontWeight.w700 : null,
          ),
        ),
      ],
    );
  }
}
