import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

String sessionCount(int count) => count == 1 ? '1 session' : '$count sessions';

/// Whether [done] sessions reach a [goal]. No goal is never reached.
bool isGoalReached(int done, int goal) => goal > 0 && done >= goal;

/// Sessions done against a goal: "2 of 4 sessions completed", "6 sessions
/// completed · Goal reached", or "No goal set".
String goalStatus(int done, int goal) => isGoalReached(done, goal)
    ? '${sessionCount(done)} completed · Goal reached'
    : _goalCount(done, goal);

String _goalCount(int done, int goal) {
  if (goal == 0 && done == 0) return 'No goal set';
  return goal == 0 || isGoalReached(done, goal)
      ? '${sessionCount(done)} completed'
      : '$done of ${sessionCount(goal)} completed';
}

/// Practice of one kind this week against its goal. Home and Practice use it.
///
/// The numbers say everything. The bar repeats them with one length for each
/// session of the goal.
class WeeklyGoalProgress extends StatelessWidget {
  const WeeklyGoalProgress({
    super.key,
    required this.label,
    required this.done,
    required this.goal,
    required this.color,
  });

  final String label;
  final int done;
  final int goal;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isReached = isGoalReached(done, goal);
    final count = _goalCount(done, goal);
    return Semantics(
      label: [
        label,
        if (goal == 0 && done == 0) count else '$count this week',
        if (isReached) 'goal reached',
      ].join(', '),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The count moves below the label when the two do not fit on a line.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.s3,
            runSpacing: 2,
            children: [
              WholeWordText(label, style: textTheme.titleSmall),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isReached) ...[
                    Icon(
                      AppIcons.checkCircle,
                      size: scaledIconSize(context, 18),
                      color: colors.success,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      goalStatus(done, goal),
                      style: textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (goal > 0) ...[
            const SizedBox(height: AppSpace.s2),
            _GoalBar(done: done, goal: goal, color: color),
          ],
        ],
      ),
    );
  }
}

class _GoalBar extends StatelessWidget {
  const _GoalBar({required this.done, required this.goal, required this.color});

  final int done;
  final int goal;
  final Color color;

  /// Above this the lengths are too short to count, so the bar is whole.
  static const int _maxLengths = 10;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final Color track = colors.primary.withValues(
      alpha: context.isDarkMode ? 0.24 : 0.13,
    );
    final int lengths = goal > _maxLengths ? 1 : goal;
    final double filled = (done / goal).clamp(0.0, 1.0) * lengths;
    return Row(
      children: [
        for (int i = 0; i < lengths; i += 1) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: Container(
                height: 10,
                color: track,
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: (filled - i).clamp(0.0, 1.0)),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                  builder: (context, share, _) => FractionallySizedBox(
                    widthFactor: share,
                    heightFactor: 1,
                    child: ColoredBox(color: color),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sets the number of sessions a week, with two large buttons. Setup and the
/// goal editor use it.
class WeeklyGoalStepper extends StatelessWidget {
  const WeeklyGoalStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.maximum = 14,
  });

  /// The kind of session, such as "Movement sessions".
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final int maximum;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final String amount = value == 0 ? 'No goal' : '$value per week';

    Widget step(IconData icon, String tooltip, int next) => IconButton(
      tooltip: tooltip,
      onPressed: next < 0 || next > maximum
          ? null
          : () {
              HapticUtils.selectionClick();
              onChanged(next);
            },
      style: IconButton.styleFrom(
        fixedSize: const Size.square(AppSpace.control),
        backgroundColor: colors.surfaceVariant,
        foregroundColor: colors.textPrimary,
        disabledForegroundColor: colors.textTertiary.withValues(alpha: 0.5),
        side: BorderSide(color: colors.border),
      ),
      icon: Icon(icon, size: 24),
    );

    final fewer = step(
      AppIcons.remove,
      'Fewer ${label.toLowerCase()}',
      value - 1,
    );
    final more = step(AppIcons.add, 'More ${label.toLowerCase()}', value + 1);

    // Large text puts the number between its buttons. Two goals then fit a small
    // phone together.
    if (usesLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(child: _fitted(label, textTheme.bodyMedium)),
          const SizedBox(height: AppSpace.s1),
          Row(
            children: [
              fewer,
              const SizedBox(width: AppSpace.s2),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  label: '$label, $amount',
                  excludeSemantics: true,
                  child: SizedBox(
                    height: AppSpace.control,
                    child: _fitted(
                      value == 0 ? 'No goal' : '$value',
                      textTheme.headlineSmall,
                      alignment: Alignment.center,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.s2),
              more,
            ],
          ),
        ],
      );
    }

    return AdaptiveRow(
      stackedGap: AppSpace.s3,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          fewer,
          const SizedBox(width: AppSpace.s3),
          more,
        ],
      ),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: textTheme.bodyMedium),
            Text(amount, style: textTheme.headlineSmall),
          ],
        ),
      ),
    );
  }

  /// One line that gives up some of its size on a narrow phone.
  static Widget _fitted(
    String text,
    TextStyle? style, {
    Alignment alignment = Alignment.centerLeft,
  }) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(text, maxLines: 1, style: style),
  );
}
