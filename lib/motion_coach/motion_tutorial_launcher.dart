import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import '../widgets/app_feedback.dart';
import 'motion_coach_preferences.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_session_notices.dart';
import 'motion_tutorial_instructor.dart';
import 'motion_tutorial_screen.dart';

/// Open the tutorial. It asks for consent itself before it opens the camera.
/// Says so when it cannot load. Returns whether the person came to its end.
Future<bool> openMotionTutorial(
  BuildContext context, {
  MotionReferenceLibrary? library,
  bool leadsToExercise = false,
}) => _open(context, library: library, leadsToExercise: leadsToExercise);

/// Shows how to get into position for [exercise], the first step of the
/// tutorial alone.
Future<void> openPositioningHelp(
  BuildContext context,
  MotionExerciseDefinition exercise, {
  MotionReferenceLibrary? library,
}) => _open(context, library: library, positionFor: exercise);

/// Asks once before the first exercise with the camera whether the person wants
/// to see how it works. Returns false when they left the tutorial early and the
/// exercise should not start.
Future<bool> offerMotionTutorial(
  BuildContext context, {
  MotionReferenceLibrary? library,
  MotionCoachPreferences? preferences,
}) async {
  final MotionCoachPreferences stored =
      preferences ?? MotionCoachPreferences.shared;
  if (!stored.isLoaded) await stored.load();
  if (stored.isIntroduced || !context.mounted) return true;
  final bool? wantsToSee = await showMotionChoice<bool>(
    context,
    title: 'Would you like to see how it works first?',
    body:
        'It takes four short steps. You can open it again later with the '
        'question mark on the Motion Coach page.',
    choices: const <MotionChoice<bool>>[
      MotionChoice<bool>('Show me', true, isPrimary: true),
      MotionChoice<bool>('Start the exercise', false),
    ],
  );
  // Closing the question decides nothing, so it can come again.
  if (wantsToSee == null) return false;
  await stored.setIntroduced();
  if (!wantsToSee) return true;
  return context.mounted &&
      await openMotionTutorial(
        context,
        library: library,
        leadsToExercise: true,
      );
}

Future<bool> _open(
  BuildContext context, {
  MotionReferenceLibrary? library,
  bool leadsToExercise = false,
  MotionExerciseDefinition? positionFor,
}) async {
  final MotionReferenceLibrary source =
      library ?? MotionReferenceLibrary.shared;
  final TutorialInstructor instructor;
  try {
    await source.templateFor(
      (positionFor ?? seatedArmRaiseExercise).exerciseId,
    );
    instructor = await TutorialInstructor.load();
  } on Object catch (error, stackTrace) {
    AppLogger().warning('Tutorial failed to load', error, stackTrace);
    if (context.mounted) {
      showAppMessage(context, "Couldn't open the tutorial. Try again.");
    }
    return false;
  }
  if (!context.mounted) {
    instructor.dispose();
    return false;
  }
  return await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          fullscreenDialog: true,
          builder: (_) => MotionTutorialScreen(
            instructor: instructor,
            library: source,
            leadsToExercise: leadsToExercise,
            positionFor: positionFor,
          ),
        ),
      ) ??
      false;
}
