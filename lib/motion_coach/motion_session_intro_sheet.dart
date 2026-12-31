import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'figure/motion_figure.dart';
import 'figure/motion_figure_player.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_exercise_instructions.dart';
import 'motion_feedback_copy.dart';
import 'motion_routine_catalog.dart';
import '../widgets/smooth_size.dart';

/// Shows what a routine holds and what it needs before the camera opens.
Future<bool> showMotionSessionIntro(
  BuildContext context, {
  required MotionRoutineDescription description,
  required RoutineDefinition routine,
}) async {
  final bool? start = await showAppSheet<bool>(
    context: context,
    builder: (_) =>
        _RoutineIntroSheet(description: description, routine: routine),
  );
  return start ?? false;
}

class _RoutineIntroSheet extends StatefulWidget {
  const _RoutineIntroSheet({required this.description, required this.routine});

  final MotionRoutineDescription description;
  final RoutineDefinition routine;

  @override
  State<_RoutineIntroSheet> createState() => _RoutineIntroSheetState();
}

class _RoutineIntroSheetState extends State<_RoutineIntroSheet> {
  /// The exercise whose demonstration is open, or null.
  int? _open;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<RoutineStepDefinition> steps = widget.routine.steps;
    final int repetitions = steps.fold<int>(
      0,
      (int total, RoutineStepDefinition step) => total + step.targetRepetitions,
    );
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.gutter,
                  16,
                  AppSpace.gutter,
                  24,
                ),
                children: <Widget>[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: GlassIconButton(
                      icon: AppIcons.close,
                      tooltip: 'Not now',
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(height: AppSpace.s4),
                  Semantics(
                    header: true,
                    child: Text(
                      widget.description.title,
                      style: text.headlineLarge,
                    ),
                  ),
                  const SizedBox(height: AppSpace.s2),
                  MetadataLine(<String>[
                    widget.description.durationLabel,
                    '${steps.length} exercises',
                    '$repetitions repetitions',
                  ]),
                  const SizedBox(height: AppSpace.section),
                  const SectionHeading(title: 'Before you start'),
                  const SizedBox(height: AppSpace.heading),
                  Text(
                    routineSetup(<MotionExerciseDefinition>[
                      for (final RoutineStepDefinition step in steps)
                        motionExerciseById(step.exerciseId),
                    ]),
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: AppSpace.section),
                  const SectionHeading(title: 'Exercises in this routine'),
                  const SizedBox(height: AppSpace.s1),
                  for (final (int index, RoutineStepDefinition step)
                      in steps.indexed)
                    _ExerciseRow(
                      exercise: motionExerciseById(step.exerciseId),
                      repetitions: step.targetRepetitions,
                      isOpen: _open == index,
                      onTap: () =>
                          setState(() => _open = _open == index ? null : index),
                    ),
                  const SizedBox(height: AppSpace.s6),
                  Text(
                    'Move within a comfortable range, and stop if you feel '
                    'pain, dizziness, or shortness of breath. Camera frames '
                    'are processed on your device and discarded. Routines are '
                    'not recorded.',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
            ActionDock(
              ground: context.colors.surfaceSheet,
              child: ModernButton(
                text: 'Start routine',
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One exercise of the routine. A tap opens its demonstration under it.
class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({
    required this.exercise,
    required this.repetitions,
    required this.isOpen,
    required this.onTap,
  });

  final MotionExerciseDefinition exercise;
  final int repetitions;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final colors = context.colors;
    final bool still = MediaQuery.disableAnimationsOf(context);
    final Widget demonstration = isOpen
        ? _demonstration(context)
        : const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: isOpen,
          onTapHint: isOpen
              ? 'hide the demonstration'
              : 'show the demonstration',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.control),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: <Widget>[
                  // Large text needs the width of the picture, which the open
                  // row shows as well.
                  if (!usesLargeText(context)) ...<Widget>[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surfaceVariant,
                        borderRadius: BorderRadius.circular(AppRadius.control),
                      ),
                      child: SizedBox(
                        width: 72,
                        height: 72,
                        child: ExcludeSemantics(
                          child: MotionFigure.still(
                            exercise: exercise,
                            onStage: false,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(exercise.shortTitle, style: text.titleMedium),
                        Text(
                          '$repetitions repetitions',
                          style: text.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: isOpen ? 0.5 : 0,
                    duration: Duration(milliseconds: still ? 0 : 200),
                    child: Icon(
                      AppIcons.down,
                      size: scaledIconSize(context, 20),
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SmoothSize(child: demonstration),
      ],
    );
  }

  Widget _demonstration(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: ColoredBox(
              color: motionStageBlue,
              child: MotionFigurePlayer(exercise: exercise, height: 210),
            ),
          ),
          if (exercise.viewNote case final String note) ...<Widget>[
            const SizedBox(height: AppSpace.s2),
            Text(note, style: Theme.of(context).textTheme.bodyMedium),
          ],
          const SizedBox(height: AppSpace.s3),
          MotionExerciseText(exercise: exercise),
        ],
      ),
    );
  }
}
