import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart';
import 'dose_legend.dart';

/// The doses of this week with all medications together.
class DoseWeekChart extends StatelessWidget {
  final List<DoseDay> days;
  final DateTime now;
  final VoidCallback onOpen;

  const DoseWeekChart({
    super.key,
    required this.days,
    required this.now,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DoseDaysChart(days: days, now: now),
      const SizedBox(height: AppSpace.s2),
      Center(
        child: TextActionButton(text: 'View medications', onPressed: onOpen),
      ),
    ],
  );
}

/// Seven days of doses, one mark for each dose, with the totals in words and a
/// legend. Home and the page of a medication share it, so a mark means the
/// same on both.
class DoseDaysChart extends StatelessWidget {
  final List<DoseDay> days;
  final DateTime now;

  const DoseDaysChart({super.key, required this.days, required this.now});

  static String _label(DoseState state) => switch (state) {
    DoseState.taken => 'Taken',
    DoseState.skipped => 'Skipped',
    DoseState.notRecorded => 'Not recorded',
    DoseState.scheduled => 'Scheduled',
  };

  static List<String> _count(List<DoseState> states) => [
    for (final state in DoseState.values)
      if (states.where((item) => item == state).length case final n when n > 0)
        '$n ${_label(state).toLowerCase()}',
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final states = [for (final day in days) day.statesAt(now)];
    final all = states.expand((day) => day).toList();
    // Doses still to come say nothing about what was recorded. The chart shows
    // them, and the totals leave them out.
    final past = _count([
      for (final state in all)
        if (state != DoseState.scheduled) state,
    ]);
    final shown = DoseState.values.where(all.contains);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetadataLine(
          past.isEmpty ? const ['No doses recorded'] : past,
          style: textTheme.bodyLarge,
        ),
        const SizedBox(height: AppSpace.s4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (index, day) in days.indexed)
              Expanded(
                child: _DayColumn(
                  day: day.day,
                  states: states[index],
                  isToday: DateUtils.isSameDay(day.day, now),
                ),
              ),
          ],
        ),
        if (shown.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s4),
          DoseLegend([
            for (final state in shown)
              (
                DoseStateMark(state, size: scaledIconSize(context, 16)),
                _label(state),
              ),
          ]),
        ],
      ],
    );
  }
}

class _DayColumn extends StatelessWidget {
  final DateTime day;
  final List<DoseState> states;
  final bool isToday;

  const _DayColumn({
    required this.day,
    required this.states,
    required this.isToday,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final counts = DoseDaysChart._count(states);
    final name = weekdayNames[day.weekday - 1];
    // Every dose has a mark. A day with many of them uses two or three
    // columns, so the chart stays shorter than the screen.
    final columns = states.length <= 6 ? 1 : (states.length <= 14 ? 2 : 3);
    final size = columns == 1 ? 16.0 : 12.0;
    const gap = AppSpace.s1;

    return Semantics(
      label:
          '${isToday ? 'Today' : name}: '
          '${counts.isEmpty ? 'no doses' : counts.join(', ')}.',
      child: ExcludeSemantics(
        child: Column(
          children: [
            SizedBox(
              width: columns * size + (columns - 1) * gap,
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                // The first state of the list stands at the bottom.
                verticalDirection: VerticalDirection.up,
                children: [
                  for (final state in states) DoseStateMark(state, size: size),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s2),
            Text(
              name.substring(0, 3),
              // Seven labels share the width of the chart.
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              maxLines: 1,
              style: textTheme.labelMedium?.copyWith(
                color: isToday ? colors.textPrimary : colors.textSecondary,
                fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The mark of a dose in a chart. The shapes differ, so they read without
/// color: a full circle is taken, a ring with a bar is skipped, an empty ring
/// has no record, and a small ring is still to come.
class DoseStateMark extends StatelessWidget {
  final DoseState state;
  final double size;

  const DoseStateMark(this.state, {super.key, required this.size});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(state, context.colors),
  );
}

class _MarkPainter extends CustomPainter {
  final DoseState state;
  final AppColors colors;

  const _MarkPainter(this.state, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    if (state == DoseState.taken) {
      canvas.drawCircle(center, radius, Paint()..color = colors.medication);
      return;
    }
    final line = Paint()
      ..color = colors.border
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    canvas.drawCircle(
      center,
      state == DoseState.scheduled ? radius * 0.4 : radius - 1,
      line,
    );
    if (state == DoseState.skipped) {
      final half = Offset(radius * 0.45, 0);
      canvas.drawLine(center - half, center + half, line);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.state != state || old.colors != colors;
}
