import 'package:motion_engine/motion_engine.dart';

import 'motion_exercise_catalog.dart';
import 'motion_session_words.dart';

/// Every sentence that the coach can say, exactly as the session says it.
///
/// `scripts/build-coach-voice.py` records one clip for each of these. A
/// sentence that is missing here has no recording, and the phone's own voice
/// reads it instead. `test/motion_voice_test.dart` compares this list with the
/// places that speak.
///
/// This file must not import Flutter, because the script runs it with `dart`.
Set<String> coachVoiceLines() => <String>{
  ..._sessionLines,
  ...FramingLines.all,
  ..._tutorialLines,
  for (int count = 1; count <= mostCounted; count += 1) countLine(count),
  for (final ExercisePraise praise in ExercisePraise.values) ?praiseFor(praise),
  for (final MotionExerciseDefinition exercise
      in measurableExercises) ...<String>[
    exercise.setupHint,
    restLine(exercise),
    exercise.goingOut,
    exercise.goingOutOther,
    exercise.comingBack,
    completedLine(exercise.maximumRecordingRepetitions),
    for (final ExerciseCueKind kind in promptsOf(exercise))
      promptFor(kind, exercise),
  ],
  // The exercise page reads these aloud, also for an exercise that the camera
  // does not coach.
  for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
    exercise.instructions,
};

/// Said by `motion_session_screen.dart`.
const List<String> _sessionLines = <String>[
  SessionLines.readyForHand,
  SessionLines.readyForTap,
  SessionLines.startsByItself,
  SessionLines.startsWhenPlaced,
  SessionLines.countdown,
  SessionLines.goOn,
  SessionLines.away,
  SessionLines.tooSmall,
  SessionLines.endsSoon,
  SessionLines.endsUnlessMoving,
  SessionLines.ended,
  SessionLines.routineDone,
];

/// Said by `motion_tutorial_screen.dart`, next to lines of the lists above.
final List<String> _tutorialLines = <String>[
  SessionLines.inPosition,
  TutorialLines.sign,
  TutorialLines.goOn,
  TutorialLines.pause,
  TutorialLines.done,
  completedLine(1),
  seatedArmRaiseExercise.framing!,
];
