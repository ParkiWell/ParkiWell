import 'package:motion_engine/motion_engine.dart';

import 'motion_exercise_catalog.dart';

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
  ..._framingLines,
  for (final String part in _bodyParts) 'Move back to show your $part',
  ..._coachLines,
  for (final MotionExerciseDefinition exercise
      in motionExerciseCatalog) ...<String>[
    'Begin. ${exercise.instructions}',
    'Rest. Next is ${exercise.shortTitle}. ${exercise.setupHint}',
    exercise.engineSpec.cues.amplitude,
    exercise.engineSpec.cues.tempo,
    exercise.engineSpec.cues.smoothness,
    exercise.engineSpec.cues.positive,
    wordingFor(exercise.exerciseId).expectedCue,
    wordingFor(exercise.exerciseId).bothSidesCue,
  ],
};

/// Said by `motion_session_screen.dart`.
const List<String> _sessionLines = <String>[
  'Three. Two. One.',
  'Go on when you’re ready.',
  'Thirty seconds left. The exercise will finish on its own.',
  'All done.',
];

/// Written in `motion_session_framing.dart`.
const List<String> _framingLines = <String>[
  'Move back into the picture',
  'Sit where you see yourself',
  'Stand where you see yourself',
  'Only you in the picture, please',
  'Come a little closer',
  'Good. Stay right there',
];

const List<String> _bodyParts = <String>[
  'face',
  'shoulders',
  'elbows',
  'hands',
  'hips',
  'knees',
  'feet',
];

/// Written in the engine's `live_exercise_coach.dart`.
const List<String> _coachLines = <String>[
  'Keep going at your own pace.',
  'Whenever you’re ready, start gently.',
  'When you’re ready, return to the starting position.',
  'Try that again, a little slower.',
  'Yes, that was bigger.',
  'Good, that pace is steadier.',
  'Good, that was smoother.',
  'Good, nice and upright.',
  'Good, nice long arms.',
  'Good, both sides together.',
  'That one was your biggest yet.',
  'Great, that was a full movement.',
  'Sit tall as you move.',
  'Hold your support and stay tall.',
  'Keep the bend small and easy.',
  'Try the other side for the next movement.',
  'Let your arms stay long, if comfortable.',
  'Keep the lifted leg long, if comfortable.',
  'Match both sides, if comfortable.',
  'A little slower on the next one.',
];
