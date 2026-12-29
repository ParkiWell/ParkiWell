import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_routine_catalog.dart';
import 'motion_session_stage.dart' show guideSource;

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
    final int movements = steps.fold<int>(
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
                  const SizedBox(height: 18),
                  Semantics(
                    header: true,
                    child: Text(
                      widget.description.title,
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.5),
                      style: text.headlineLarge,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 34,
                    runSpacing: 14,
                    children: <Widget>[
                      _Amount(
                        value: widget.description.approximateMinutes,
                        unit: 'minutes or so',
                      ),
                      _Amount(value: steps.length, unit: 'exercises'),
                      _Amount(value: movements, unit: 'movements'),
                    ],
                  ),
                  const SizedBox(height: 30),
                  SectionHeading(
                    title: widget.description.requiresStanding
                        ? 'You sit and stand'
                        : 'You stay seated',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.description.requiresStanding
                        ? 'Use a stable chair with space around it, and keep '
                              'a hand near it when you stand. Stand the phone '
                              'far enough back to see your head and feet.'
                        : 'Use a stable chair with room for your arms. Stand '
                              'the phone where it can see all of you.',
                    style: text.bodyLarge,
                  ),
                  const SizedBox(height: 30),
                  const SectionHeading(title: 'What you will do'),
                  const SizedBox(height: 4),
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
                  const SizedBox(height: 18),
                  Text(
                    'Nothing is recorded. The camera picture is measured on '
                    'this phone and then forgotten. Move within a comfortable '
                    'range, and stop if you feel unwell.',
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
                text: 'Open the camera',
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A number that matters with its unit under it.
class _Amount extends StatelessWidget {
  const _Amount({required this.value, required this.unit});

  final int value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$value',
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.4),
            style: text.displayMedium?.copyWith(
              height: 1,
              color: context.colors.primary,
            ),
          ),
          const SizedBox(height: 2),
          Text(unit, style: text.bodyMedium),
        ],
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
          onTapHint: isOpen ? 'close the demonstration' : 'see how it is done',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppRadius.control),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: <Widget>[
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
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(exercise.shortTitle, style: text.titleMedium),
                        Text('$repetitions movements', style: text.bodyMedium),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: isOpen ? 0.5 : 0,
                    duration: Duration(milliseconds: still ? 0 : 200),
                    child: Icon(
                      AppIcons.down,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // An AnimatedSize with no duration fails during layout.
        if (still)
          demonstration
        else
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: demonstration,
          ),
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
            Text(motionClipCredit, style: text.bodySmall),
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
