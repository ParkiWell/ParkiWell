import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';
import '../widgets/app_feedback.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_tutorial_instructor.dart';
import 'motion_tutorial_screen.dart';

/// Set once someone has finished or left the tutorial.
const String motionTutorialDoneKey = 'parkiwell_motion_coach_practice_v1';

/// Offer the tutorial before the first session with the camera.
///
/// Completes when the person may go on. A failure to load the tutorial never
/// keeps anyone from a session.
Future<void> showFirstMotionTutorial(
  BuildContext context,
  MotionReferenceLibrary library,
) async {
  final SharedPreferences preferences = await SharedPreferences.getInstance();
  if (preferences.getBool(motionTutorialDoneKey) ?? false) return;
  if (!context.mounted) return;
  await openMotionTutorial(context, library: library, leadsToSession: true);
}

/// Open the tutorial. It asks for consent itself before it opens the camera.
/// Says so when it cannot load, unless a session follows either way.
Future<void> openMotionTutorial(
  BuildContext context, {
  MotionReferenceLibrary? library,
  bool leadsToSession = false,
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
    if (!leadsToSession && context.mounted) {
      showAppMessage(context, "Couldn't open the tutorial. Try again.");
    }
    return;
  }
  if (!context.mounted) {
    instructor.dispose();
    return;
  }
  final NavigatorState navigator = Navigator.of(context);
  final PageRoute<void> route = MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => MotionTutorialScreen(
      instructor: instructor,
      library: source,
      loop: loop,
      leadsToSession: leadsToSession,
    ),
  );
  await navigator.push(route);
  await (await SharedPreferences.getInstance()).setBool(
    motionTutorialDoneKey,
    true,
  );
}
