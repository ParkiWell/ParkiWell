import 'package:flutter/material.dart';

import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import 'home_clock.dart';

/// Practice this week against the weekly goals.
///
/// Each session of the goal is one capsule. A finished session fills its
/// capsule and carries the first letter of the day it was done, so the
/// progress reads without color.
class WeekPracticeCard extends StatelessWidget {
  final WeekPractice movement;
  final WeekPractice speech;
  final VoidCallback onOpen;

  const WeekPracticeCard({
    super.key,
    required this.movement,
    required this.speech,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.card);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: radius,
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          hint: 'Opens Recovery',
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
              child: Column(
                children: [
                  _GoalRow(
                    label: 'Movement',
                    week: movement,
                    color: colors.movement,
                  ),
                  const SizedBox(height: 24),
                  _GoalRow(label: 'Speech', week: speech, color: colors.speech),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GoalRow extends StatelessWidget {
  final String label;
  final WeekPractice week;
  final Color color;

  const _GoalRow({
    required this.label,
    required this.week,
    required this.color,
  });

  /// Above this goal a capsule is too narrow for its letter, so the row
  /// shows one bar.
  static const int _maxCapsules = 8;

  String get _count {
    if (week.goal == 0) {
      return week.done == 0 ? 'No goal set' : '${week.done} done';
    }
    if (week.done > week.goal) return '${week.done} done, goal ${week.goal}';
    return '${week.done} of ${week.goal}';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final days = week.finished
        .map((at) => weekdayNames[at.weekday - 1])
        .join(', ');
    return Semantics(
      label:
          '$label, $_count this week'
          '${week.reached ? ', goal reached' : ''}'
          '${days.isEmpty ? '' : '. Done on $days'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            children: [
              // The invisible width keeps the two texts at the edges.
              const SizedBox(width: double.infinity),
              Text(label, style: textTheme.titleMedium),
              Text(
                week.reached ? '$_count, goal reached' : _count,
                style: textTheme.bodyMedium,
              ),
            ],
          ),
          if (week.goal > 0) ...[
            const SizedBox(height: 12),
            if (week.goal <= _maxCapsules)
              _Capsules(week: week, color: color)
            else
              _GoalBar(fraction: week.done / week.goal, color: color),
          ],
        ],
      ),
    );
  }
}

class _Capsules extends StatelessWidget {
  final WeekPractice week;
  final Color color;

  const _Capsules({required this.week, required this.color});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        for (var i = 0; i < week.goal; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 38,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: i < week.done ? color : color.withValues(alpha: 0.13),
                shape: const StadiumBorder(),
              ),
              child: i < week.done
                  ? Text(
                      weekdayNames[week.finished[i].weekday - 1][0],
                      // The capsule has a fixed height.
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.3),
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colors.textOnPrimary,
                        height: 1,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ],
    );
  }
}

class _GoalBar extends StatelessWidget {
  final double fraction;
  final Color color;

  const _GoalBar({required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    height: 16,
    clipBehavior: Clip.antiAlias,
    decoration: ShapeDecoration(
      color: color.withValues(alpha: 0.13),
      shape: const StadiumBorder(),
    ),
    child: FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: fraction.clamp(0.0, 1.0),
      child: DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
      ),
    ),
  );
}
