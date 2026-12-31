import 'package:flutter/material.dart';

import '../services/practice_week.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/edge_text_button.dart';
import '../widgets/weekly_goal.dart';
import 'recovery_data.dart';

/// This week's sessions against the weekly goals, with the ways to change the
/// goals and to add an activity.
class WeekPanel extends StatelessWidget {
  final PracticeWeek week;

  /// The goals in the order shown.
  final List<PracticeKind> kinds;
  final VoidCallback onEditGoal;

  /// Records something that was done away from the app.
  final VoidCallback onLog;

  const WeekPanel({
    super.key,
    required this.week,
    required this.kinds,
    required this.onEditGoal,
    required this.onLog,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasGoal = week.goal > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The button moves under the heading when the two do not fit.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpace.s3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              container: true,
              header: true,
              child: WholeWordText('This week', style: textTheme.titleLarge),
            ),
            EdgeTextButton(
              text: hasGoal ? 'Change goals' : 'Set goals',
              onPressed: onEditGoal,
            ),
          ],
        ),
        if (!hasGoal && week.done == 0)
          Text(
            "You can set a goal for how often you'd like to practice each week.",
            style: textTheme.bodyMedium,
          )
        else
          for (final shown in kinds)
            for (final (kind, done, goal) in week.byKind)
              if (kind == shown) ...[
                if (kind != kinds.first) const SizedBox(height: AppSpace.s3),
                WeeklyGoalProgress(
                  label: kind.label,
                  done: done,
                  goal: goal,
                  color: kind.colorOf(colors),
                ),
              ],
        if (week.combinesExercises) ...[
          const SizedBox(height: AppSpace.s3),
          Text(exerciseCountRule, style: textTheme.bodySmall),
        ],
        const SizedBox(height: AppSpace.s1),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: EdgeTextButton(
            text: logActivityLabel,
            icon: AppIcons.add,
            onPressed: onLog,
          ),
        ),
      ],
    );
  }
}
