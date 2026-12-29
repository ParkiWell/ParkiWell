import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/weekly_goal.dart';
import 'recovery_data.dart';

/// This week's sessions against the weekly goals, with the way to change the
/// goals. Practice and Profile both show it.
class WeekPanel extends StatelessWidget {
  final WeekProgress week;
  final VoidCallback onEditGoal;

  /// Records a session done away from the app. Null leaves the button out.
  final VoidCallback? onLog;

  /// Tour target on the Edit goals button.
  final GlobalKey? editGoalKey;

  const WeekPanel({
    super.key,
    required this.week,
    required this.onEditGoal,
    this.onLog,
    this.editGoalKey,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasGoal = week.goal > 0;
    return GlassSurface(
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
                  child: Text(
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
              "Choose how often you'd like to practice each week.",
              style: textTheme.bodyMedium,
            )
          else
            for (final (kind, done, goal) in [
              (PracticeKind.movement, week.movementDone, week.movementGoal),
              (PracticeKind.speech, week.speechDone, week.speechGoal),
            ]) ...[
              if (kind == PracticeKind.speech)
                const SizedBox(height: AppSpace.tight),
              WeeklyGoalProgress(
                label: kind.label,
                done: done,
                goal: goal,
                color: kind.colorOf(colors),
              ),
            ],
          if (onLog != null) ...[
            const SizedBox(height: AppSpace.tight),
            Divider(height: 1, color: colors.divider),
            _EdgeAligned(
              child: TextActionButton(
                text: 'Log a completed session',
                icon: AppIcons.add,
                onPressed: onLog,
              ),
            ),
          ] else
            const SizedBox(height: AppSpace.s3),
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
