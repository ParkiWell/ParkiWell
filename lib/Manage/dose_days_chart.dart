import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/app_page.dart' show scaledIconSize;

/// Days of doses, one mark for each dose, under the totals of each kind. The marks
/// of the totals explain the ones of the days.
/// The page of a medication and the one with all of them share it, so a mark
/// means the same on both.
class DoseDaysChart extends StatelessWidget {
  final List<DoseDay> days;
  final DateTime now;

  /// Opens the doses of one day. A day that is still to come opens nothing.
  final ValueChanged<DateTime> onOpenDay;

  /// Opens the list of days. Where a day is too narrow for a finger, a touch
  /// anywhere on the days does this.
  final VoidCallback onOpenDays;

  const DoseDaysChart({
    super.key,
    required this.days,
    required this.now,
    required this.onOpenDay,
    required this.onOpenDays,
  });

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

  /// How many doses of [days] were taken, skipped, or not recorded, in words.
  ///
  /// Doses still to come say nothing about what was recorded. The chart shows
  /// them, and the totals leave them out.
  static List<String> totals(List<DoseDay> days, DateTime now) {
    final past = _count([
      for (final day in days)
        for (final state in day.statesAt(now))
          if (state != DoseState.scheduled) state,
    ]);
    return past.isEmpty ? const ['No doses recorded'] : past;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final states = [for (final day in days) day.statesAt(now)];
    final all = states.expand((day) => day).toList();
    final shown = DoseState.values.where(all.contains);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shown.isEmpty)
          Text('No doses recorded', style: textTheme.bodyLarge)
        else
          DoseCounts([
            for (final state in shown)
              (state, all.where((item) => item == state).length),
          ]),
        const SizedBox(height: AppSpace.s4),
        LayoutBuilder(
          builder: (context, box) {
            final fitsFinger = box.maxWidth / days.length >= AppSpace.target;
            final row = Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (index, day) in days.indexed)
                  Expanded(
                    child: _DayColumn(
                      day: day.day,
                      states: states[index],
                      isToday: DateUtils.isSameDay(day.day, now),
                      takesTouch: fitsFinger,
                      onOpen: day.day.isAfter(now)
                          ? null
                          : () => onOpenDay(day.day),
                    ),
                  ),
              ],
            );
            return fitsFinger
                ? row
                // A screen reader still finds each day and opens it.
                : InkWell(
                    onTap: onOpenDays,
                    excludeFromSemantics: true,
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    child: row,
                  );
          },
        ),
      ],
    );
  }
}

/// How many doses there are of each kind, beside the mark that the chart uses.
class DoseCounts extends StatelessWidget {
  final List<(DoseState, int)> counts;

  const DoseCounts(this.counts, {super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Wrap(
        spacing: AppSpace.card,
        runSpacing: AppSpace.s1,
        children: [
          for (final (state, count) in counts)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DoseStateMark(state, size: scaledIconSize(context, 16)),
                const SizedBox(width: AppSpace.s2),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$count',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(
                          text: ' ${DoseDaysChart._label(state).toLowerCase()}',
                        ),
                      ],
                    ),
                    style: textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  final DateTime day;
  final List<DoseState> states;
  final bool isToday;

  /// False where the whole chart takes the touch. [onOpen] is then only for a
  /// screen reader.
  final bool takesTouch;
  final VoidCallback? onOpen;

  const _DayColumn({
    required this.day,
    required this.states,
    required this.isToday,
    required this.takesTouch,
    required this.onOpen,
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

    final radius = BorderRadius.circular(AppRadius.control);
    return Semantics(
      container: true,
      label:
          '${isToday ? 'Today' : name}: '
          '${counts.isEmpty ? 'no doses' : counts.join(', ')}.',
      button: onOpen != null ? true : null,
      onTapHint: onOpen != null ? 'show this day in Dose history' : null,
      onTap: onOpen,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: takesTouch ? onOpen : null,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: onOpen == null ? 0 : AppSpace.target,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.s1),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SizedBox(
                    width: columns * size + (columns - 1) * gap,
                    child: Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      // The first state of the list stands at the bottom.
                      verticalDirection: VerticalDirection.up,
                      children: [
                        for (final state in states)
                          DoseStateMark(state, size: size),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      name.substring(0, 3),
                      // Seven labels share the width of the chart.
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.3),
                      maxLines: 1,
                      style: textTheme.labelMedium?.copyWith(
                        color: isToday
                            ? colors.textPrimary
                            : colors.textSecondary,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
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
