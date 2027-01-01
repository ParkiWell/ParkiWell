import 'package:flutter/material.dart';

import '../motion_coach/figure/motion_figure.dart';
import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_home_screen.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_exercise_page.dart';
import '../services/practice_suggestion.dart' show CoachPractice;
import 'practice_card.dart';
import '../motion_coach/motion_exercise_facts.dart';

/// Opens the Motion Coach home, where the device supports it. The control that
/// calls it gives the haptic.
void openMotionCoach(BuildContext context, {bool showsRoutines = false}) {
  if (!motionCoachAvailable) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MotionCoachHomeScreen(showsRoutines: showsRoutines),
    ),
  );
}

/// What Motion Coach is, for someone who has not used it.
const String motionCoachIntro =
    'Uses your camera to count repetitions and give you feedback as you '
    'exercise.';

/// The way into Motion Coach from Home. It loads nothing itself.
///
/// For someone who has not used Motion Coach, the card says what the feature
/// does and offers "Choose an exercise". Afterward it names the next exercise,
/// with a button for that exercise and one for all of them.
///
/// No tap on this card starts the camera.
class MotionCoachCard extends StatelessWidget {
  const MotionCoachCard({
    super.key,
    required this.practice,
    this.progress,
    this.isFilled = false,
  });

  final CoachPractice practice;

  /// The state of the weekly movement goal.
  final Widget? progress;

  /// Fills the main button, when nothing on the page is more important.
  final bool isFilled;

  @override
  Widget build(BuildContext context) {
    final next = practice.next;
    void openAll() => openMotionCoach(context);
    return PracticeCard(
      picture: MotionFigure.still(
        exercise: next ?? seatedArmRaiseExercise,
        onStage: false,
      ),
      title: 'Motion Coach',
      intro: next == null ? motionCoachIntro : null,
      next: next?.shortTitle,
      facts: next == null ? const [] : exerciseFacts(next),
      doneToday: practice.doneToday,
      progress: progress,
      isFilled: isFilled,
      main: next == null
          ? PracticeAction('Choose an exercise', openAll)
          : PracticeAction(
              'View exercise',
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MotionExercisePage(exercise: next),
                ),
              ),
              semanticLabel: 'View exercise, ${next.shortTitle}',
            ),
      other: next == null ? null : PracticeAction('All exercises', openAll),
    );
  }
}
