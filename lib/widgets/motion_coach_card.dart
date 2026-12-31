import 'package:flutter/material.dart';

import '../motion_coach/figure/motion_figure.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import 'practice_card.dart';

/// The way into Motion Coach from Home and Practice.
///
/// The card shows what it is given and loads nothing. For someone who has not
/// used Motion Coach, leave [next] out: the card says what the feature does and
/// offers "Choose an exercise". Afterward it names the [next] exercise, with a
/// button for that exercise and one for all of them.
///
/// No tap on this card starts the camera.
class MotionCoachCard extends StatelessWidget {
  const MotionCoachCard({
    super.key,
    required this.onOpenAll,
    this.next,
    this.onOpenNext,
    this.doneToday,
    this.reason,
    this.progress,
    this.isFilled = false,
  }) : assert(
         next == null || onOpenNext != null,
         'A next exercise needs a way to open it.',
       );

  /// Opens the Motion Coach home.
  final VoidCallback onOpenAll;

  /// The exercise to name, which is the one that Motion Coach suggests.
  final MotionExerciseDefinition? next;

  /// Opens the page of [next].
  final VoidCallback? onOpenNext;

  /// Short name of the exercise or the routine practiced today.
  final String? doneToday;

  /// Why the exercise is worth doing now, as one short sentence. Leave it out
  /// when the records give no reason.
  final String? reason;

  /// The state of the weekly movement goal.
  final Widget? progress;

  /// Fills the main button, when nothing on the page is more important.
  final bool isFilled;

  @override
  Widget build(BuildContext context) {
    final next = this.next;
    return PracticeCard(
      picture: MotionFigure.still(
        exercise: next ?? seatedArmRaiseExercise,
        onStage: false,
      ),
      title: 'Motion Coach',
      intro: next == null ? 'Exercise with feedback from your camera.' : null,
      next: next?.shortTitle,
      facts: next?.facts ?? const [],
      doneToday: doneToday,
      reason: reason,
      progress: progress,
      isFilled: isFilled,
      main: next == null
          ? PracticeAction('Choose an exercise', onOpenAll)
          : PracticeAction(
              'View exercise',
              onOpenNext!,
              semanticLabel: 'View exercise, ${next.shortTitle}',
            ),
      other: next == null ? null : PracticeAction('All exercises', onOpenAll),
    );
  }
}
