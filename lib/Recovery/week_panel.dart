import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import 'recovery_data.dart';
import 'week_ribbons.dart';

/// The week so far: how many sessions are done, one ribbon for each goal,
/// and the way to record a session done elsewhere.
class WeekPanel extends StatelessWidget {
  final WeekProgress week;
  final VoidCallback onEditGoal;
  final VoidCallback onLog;

  /// Tour target on the Edit goal button.
  final GlobalKey? editGoalKey;

  const WeekPanel({
    super.key,
    required this.week,
    required this.onEditGoal,
    required this.onLog,
    this.editGoalKey,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return GlassSurface(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The button moves under the heading when the two do not fit.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'This week',
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Transform.translate(
                // Lines the label up with the edge of the content below.
                offset: const Offset(16, 0),
                child: KeyedSubtree(
                  key: editGoalKey,
                  child: TextButton(
                    onPressed: () {
                      HapticUtils.lightImpact();
                      onEditGoal();
                    },
                    child: Text(week.goal == 0 ? 'Set a goal' : 'Edit goal'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _WeekHeadline(week: week),
          const SizedBox(height: 22),
          _GoalLine(
            kind: PracticeKind.movement,
            done: week.movementDone,
            goal: week.movementGoal,
          ),
          const SizedBox(height: 18),
          _GoalLine(
            kind: PracticeKind.speech,
            done: week.speechDone,
            goal: week.speechGoal,
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: colors.divider),
          _LogButton(onLog: onLog),
        ],
      ),
    );
  }
}

/// The count of the week. An empty week states the goal and shows no zero,
/// which this audience can read as failure.
class _WeekHeadline extends StatelessWidget {
  final WeekProgress week;

  const _WeekHeadline({required this.week});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final body = textTheme.bodyLarge?.copyWith(color: colors.textSecondary);
    String sessions(int count) => count == 1 ? 'session' : 'sessions';

    if (week.done == 0) {
      return Text(
        week.goal == 0
            ? 'Sessions you finish show up here.'
            : 'Your goal is ${week.goal} ${sessions(week.goal)}. '
                  'Start with the one above.',
        style: body,
      );
    }

    // Extra sessions of one kind can bring the sum to the goal while the
    // other kind is still short, so the sum alone would claim too much.
    final showGoal = week.done <= week.goal && !week.isComplete;
    final label = week.isComplete
        ? '${sessions(week.done)}, weekly goal reached'
        : showGoal
        ? 'of ${week.goal} ${sessions(week.goal)} done'
        : '${sessions(week.done)} done';
    return Semantics(
      liveRegion: true,
      label: '${week.done} $label',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          _RollingNumber(value: week.done, style: textTheme.displayMedium),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: body)),
          if (week.isComplete)
            Icon(AppIcons.checkCircle, size: 28, color: colors.success),
        ],
      ),
    );
  }
}

/// A number that rolls up to its new value.
class _RollingNumber extends StatelessWidget {
  final int value;
  final TextStyle? style;

  const _RollingNumber({required this.value, required this.style});

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset(0, child.key == ValueKey<int>(value) ? 0.5 : -0.5),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: Text(
        '$value',
        key: ValueKey<int>(value),
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
        style: style,
      ),
    );
  }
}

class _GoalLine extends StatelessWidget {
  final PracticeKind kind;
  final int done;
  final int goal;

  const _GoalLine({required this.kind, required this.done, required this.goal});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final count = goal == 0 || done > goal ? '$done done' : '$done of $goal';
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(kind.label, style: textTheme.titleMedium),
              Text(
                count,
                style: textTheme.bodyLarge?.copyWith(
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          if (goal > 0) ...[
            const SizedBox(height: 8),
            GoalRibbon(
              done: done,
              goal: goal,
              color: kind.colorOf(colors),
              light: kind.sheenOf(colors),
              phase: kind == PracticeKind.speech ? 2.2 : 0,
            ),
          ],
        ],
      ),
    );
  }
}

/// The one place to record a session done away from the app.
class _LogButton extends StatelessWidget {
  final VoidCallback onLog;

  const _LogButton({required this.onLog});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () {
          HapticUtils.lightImpact();
          onLog();
        },
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(
            children: [
              Icon(
                AppIcons.add,
                size: scaledIconSize(context, 20),
                color: colors.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Log a completed session',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.primary,
                      fontSize: 17,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
