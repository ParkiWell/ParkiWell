import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_home_screen.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_exercise_page.dart';

/// Opens the Motion Coach home, where the device supports it. The control that
/// calls it gives the haptic.
void openMotionCoach(BuildContext context) {
  if (!motionCoachAvailable) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const MotionCoachHomeScreen()),
  );
}

/// Opens the page of [exercise], from which a session starts. Like
/// [openMotionCoach], it leaves the haptic to the control.
void openMotionExercise(
  BuildContext context,
  MotionExerciseDefinition exercise,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MotionExercisePage(exercise: exercise),
    ),
  );
}
