import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../widgets/app_feedback.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_tutorial_instructor.dart';
import 'motion_tutorial_screen.dart';

/// Open the tutorial. It asks for consent itself before it opens the camera.
/// Says so when it cannot load.
Future<void> openMotionTutorial(
  BuildContext context, {
  MotionReferenceLibrary? library,
}) async {
  final MotionReferenceLibrary source =
      library ?? MotionReferenceLibrary.shared;
  final String exercise = seatedArmRaiseExercise.exerciseId;
  final MotionDemonstrationLoop loop;
  final TutorialInstructor instructor;
  try {
    await source.templateFor(exercise);
    await source.loadGuidePoses();
    loop = await source.loadDemonstration(exercise);
    instructor = await TutorialInstructor.load();
  } on Object catch (error, stackTrace) {
    AppLogger().warning('Tutorial failed to load', error, stackTrace);
    if (context.mounted) {
      showAppMessage(context, "Couldn't open the tutorial. Try again.");
    }
    return;
  }
  if (!context.mounted) {
    instructor.dispose();
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => MotionTutorialScreen(
        instructor: instructor,
        library: source,
        loop: loop,
      ),
    ),
  );
}
