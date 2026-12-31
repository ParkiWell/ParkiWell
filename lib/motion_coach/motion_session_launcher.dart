import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../widgets/app_feedback.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_coach_consent.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_routine_catalog.dart';
import 'motion_session_history.dart';
import 'motion_session_intro_sheet.dart';
import 'motion_session_screen.dart';
import 'motion_tutorial_launcher.dart';

/// Coach one exercise with the camera while recording it, then show the
/// report. Returns when the person is back.
Future<void> startMotionExercise(
  BuildContext context,
  MotionExerciseDefinition exercise, {
  MotionReferenceLibrary? library,
  MotionSessionHistory? history,
}) => _guard(context, exercise.exerciseId, () async {
  final source = library ?? MotionReferenceLibrary.shared;
  if (!await ensureMotionCoachConsent(context) || !context.mounted) return;
  if (!await offerMotionTutorial(context, library: source)) return;
  await source.templateFor(exercise.exerciseId);
  if (!context.mounted) return;
  await _present(
    context,
    (onHandOff) => MotionSessionScreen.exercise(
      exercise: exercise,
      library: source,
      history: history,
      onHandOff: onHandOff,
    ),
  );
});

/// Coach a routine with the camera, then show its results. Nothing is
/// recorded. Returns when the person is back.
Future<void> startMotionRoutine(
  BuildContext context,
  MotionRoutineDescription description, {
  MotionReferenceLibrary? library,
  MotionSessionHistory? history,
}) => _guard(context, description.routineAssetId, () async {
  final source = library ?? MotionReferenceLibrary.shared;
  final routine = await source.loadRoutine(description.routineAssetId);
  if (!context.mounted) return;
  final begin = await showMotionSessionIntro(
    context,
    description: description,
    routine: routine,
  );
  if (!begin || !context.mounted) return;
  if (!await ensureMotionCoachConsent(context) || !context.mounted) return;
  if (!await offerMotionTutorial(context, library: source) ||
      !context.mounted) {
    return;
  }
  await _present(
    context,
    (onHandOff) => MotionSessionScreen.routine(
      title: description.title,
      routine: routine,
      library: source,
      history: history,
      onHandOff: onHandOff,
    ),
  );
});

/// Opens a session and waits for it and for the results page that takes its
/// place. The route future alone completes when the results replace it.
Future<void> _present(
  BuildContext context,
  Widget Function(void Function(Future<void>) onHandOff) build,
) async {
  if (!motionCoachAvailable) return;
  Future<void>? results;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => build((closed) => results = closed),
    ),
  );
  await results;
}

Future<void> _guard(
  BuildContext context,
  String id,
  Future<void> Function() open,
) async {
  if (!motionCoachAvailable) return;
  try {
    await open();
  } on Object catch (error, stackTrace) {
    AppLogger().warning('Motion session $id failed to open', error, stackTrace);
    if (!context.mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    if (messenger == null) return;
    showAppMessageOn(messenger, "Couldn't open the session. Try again.");
  }
}

/// A single exercise as a routine of one step, so both kinds of session run
/// through the same engine path.
RoutineDefinition singleExerciseRoutine(MotionExerciseDefinition exercise) =>
    RoutineDefinition(
      routineId: 'single_${exercise.exerciseId}',
      routineVersion: 1,
      displayName: exercise.title,
      steps: <RoutineStepDefinition>[
        RoutineStepDefinition(
          exerciseId: exercise.exerciseId,
          targetRepetitions: exercise.maximumRecordingRepetitions,
          // The step ends on the repetition count in practice. This limit
          // protects against a session that is not being tracked at all, and
          // it caps the length of the recording.
          maximumDurationS: 180,
          restDurationS: 0,
        ),
      ],
    );
