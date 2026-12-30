import 'package:flutter/material.dart';

import '../services/practice_week.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/weekly_goal.dart';
import 'recovery_data.dart';

/// This week's sessions against the weekly goals, with the way to change the
/// goals.
class WeekPanel extends StatelessWidget {
  final PracticeWeek week;

  /// The goals in the order shown.
  final List<PracticeKind> kinds;
  final VoidCallback onEditGoal;

  /// Records a session done away from the app.
  final VoidCallback onLog;

  /// Tour target on the Edit goals button.
  final GlobalKey? editGoalKey;

  const WeekPanel({
    super.key,
    required this.week,
    required this.kinds,
    required this.onEditGoal,
    required this.onLog,
    this.editGoalKey,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasGoal = week.goal > 0;
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.card,
        AppSpace.s2,
        AppSpace.card,
        AppSpace.s2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The button moves under the heading when the two do not fit.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
                child: Semantics(
                  header: true,
                  child: WholeWordText(
                    "This week's practice",
                    style: textTheme.titleLarge,
                  ),
                ),
              ),
              _EdgeAligned(
                child: TextActionButton(
                  key: editGoalKey,
                  text: hasGoal ? 'Edit goals' : 'Set goals',
                  onPressed: onEditGoal,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.s2),
          if (!hasGoal && week.done == 0)
            Text(
              "Weekly goals are optional. Set one if you'd like to plan how "
              'often you practice.',
              style: textTheme.bodyMedium,
            )
          else
            for (final shown in kinds)
              for (final (kind, done, goal) in week.byKind)
                if (kind == shown) ...[
                  if (kind != kinds.first)
                    const SizedBox(height: AppSpace.tight),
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
          const SizedBox(height: AppSpace.tight),
          Divider(height: 1, color: colors.divider),
          _EdgeAligned(
            child: TextActionButton(
              text: 'Log a completed session',
              icon: AppIcons.add,
              onPressed: onLog,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lines the label of a text button up with the content above it. The padding
/// of the button would otherwise indent the label.
class _EdgeAligned extends StatelessWidget {
  final Widget child;

  const _EdgeAligned({required this.child});

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      textButtonTheme: TextButtonThemeData(
        style: Theme.of(context).textButtonTheme.style?.copyWith(
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(vertical: AppSpace.s3),
          ),
          minimumSize: const WidgetStatePropertyAll(
            Size(AppSpace.s12, AppSpace.control),
          ),
        ),
      ),
    ),
    child: Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      heightFactor: 1,
      child: child,
    ),
  );
}
