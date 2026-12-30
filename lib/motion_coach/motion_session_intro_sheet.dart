import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_routine_catalog.dart';
import 'motion_session_stage.dart' show guideSource;
import '../widgets/smooth_size.dart';

/// Shows what a routine holds and what it needs before the camera opens.
Future<bool> showMotionSessionIntro(
  BuildContext context, {
  required MotionRoutineDescription description,
  required RoutineDefinition routine,
  required MotionReferenceLibrary library,
}) async {
  final bool? start = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 720),
    builder: (_) => _RoutineIntroSheet(
      description: description,
      routine: routine,
      library: library,
    ),
  );
  return start ?? false;
}

class _RoutineIntroSheet extends StatefulWidget {
  const _RoutineIntroSheet({
    required this.description,
    required this.routine,
    required this.library,
  });

  final MotionRoutineDescription description;
  final RoutineDefinition routine;
  final MotionReferenceLibrary library;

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
      minimum: const EdgeInsets.only(bottom: 16),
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
                    widget.description.requiresStanding
                        ? 'This routine includes standing. Use a stable chair '
                              'with space around it, and keep a hand near it '
                              'when you stand. Place your phone far enough '
                              'away that your head and feet are visible in '
                              'the camera.'
                        : 'This routine is performed while seated. Use a '
                              'stable chair with room for your arms, and '
                              'position your phone so your body is visible in '
                              'the camera.',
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
                      library: widget.library,
                      isOpen: _open == index,
                      onTap: () =>
                          setState(() => _open = _open == index ? null : index),
                    ),
                  const SizedBox(height: AppSpace.s6),
                  Text(
                    'Move within a comfortable range, and stop if you feel '
                    'unwell. Camera frames are processed on your device and '
                    'discarded. Routines are not recorded.',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.gutter,
                8,
                AppSpace.gutter,
                0,
              ),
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
    required this.library,
    required this.isOpen,
    required this.onTap,
  });

  final MotionExerciseDefinition exercise;
  final int repetitions;
  final MotionReferenceLibrary library;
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
                          child: MotionReferenceView(
                            exercise: exercise,
                            library: library,
                            preferFigure: true,
                            playing: false,
                            onDark: false,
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
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.card),
            child: ColoredBox(
              color: motionStageBlue,
              child: SizedBox(
                height: 220,
                width: double.infinity,
                child: Semantics(
                  container: true,
                  image: true,
                  label: 'Demonstration of ${exercise.shortTitle}',
                  child: MotionReferenceView(
                    exercise: exercise,
                    library: library,
                  ),
                ),
              ),
            ),
          ),
          if (exercise.demoVideoAsset != null) ...<Widget>[
            const SizedBox(height: 6),
            const SourceCredit(motionClipSource),
          ],
          const SizedBox(height: 12),
          Text(exercise.instructions, style: text.bodyLarge),
          const SizedBox(height: 6),
          Text(guideSource(library, exercise), style: text.bodyMedium),
        ],
      ),
    );
  }
}
