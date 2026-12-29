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
  ..._tutorialLines,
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
  "Continue when you're ready.",
  'Thirty seconds left. The exercise will end automatically.',
  'Your session has ended.',
];

/// Written in `motion_session_framing.dart`.
const List<String> _framingLines = <String>[
  'Come back into view',
  'Sit where the camera can see you',
  'Stand where the camera can see you',
  'Make sure only you are in view',
  'Come a little closer',
  'Good. Stay right there',
];

/// Said by `motion_tutorial_screen.dart`, next to lines of the lists above.
const List<String> _tutorialLines = <String>[
  'Watch the instructor. The ring fills as the arms go up, and the check mark '
      'shows the full range.',
  'Your turn. Raise both arms, then lower them.',
  'One repetition counted.',
  "Now move with the instructor. The white marker shows the instructor's pace.",
  'Your turn. Raise your arms, and the instructor moves with you. Do two '
      'repetitions.',
  'Two repetitions counted.',
  'Next, see how a suggestion works. The instructor raises both arms only '
      'halfway.',
  'Your turn. Raise your arms only halfway, then lower them.',
  'That was a full movement. Try raising your arms only halfway.',
  'That movement was too small to count. Raise your arms a little higher, if '
      'comfortable.',
  'Orange shows your movement, and blue shows the guide. Raise your arms a '
      'little higher, if comfortable.',
  'The tutorial is complete.',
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
  "Start gently when you're ready.",
  "When you're ready, return to the starting position.",
  'Try that again, a little slower.',
  'Your range of motion increased.',
  'Good, that pace was slower.',
  'Good, that was smoother.',
  'Good, your posture was upright.',
  'Good, your arms were straighter.',
  'Good, both sides moved together.',
  'Your largest range of motion yet.',
  "You reached the guide's full range.",
  'Sit tall as you move.',
  'Hold your support and stay tall.',
  'Keep the bend small and easy.',
  'Use your other side for the next repetition.',
  'Keep your arms a little straighter, if comfortable.',
  'Keep the lifted leg a little straighter, if comfortable.',
  'Move both sides evenly, if comfortable.',
  'Move a little slower on the next repetition.',
];
