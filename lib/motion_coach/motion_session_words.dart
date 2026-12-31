/// Every sentence that a live session shows and says.
///
/// A sentence reads the same on screen and aloud, so nobody has to connect two
/// wordings. `motion_voice_lines.dart` collects the spoken ones, and a script
/// runs that file with `dart`. This file must therefore not import Flutter.
library;

import 'package:motion_engine/motion_engine.dart';

import 'motion_exercise_catalog.dart';

/// The lines that belong to no exercise.
abstract final class SessionLines {
  static const String inPosition = "You're in position";
  static const String readyForHand =
      "You're in position. Raise one hand when you're ready.";

  /// For a phone that cannot see the hands, as in an exercise of the feet.
  static const String readyForTap =
      "You're in position. Tap the button when you're ready.";
  static const String startsByItself =
      "You're in position. Starting in ten seconds.";
  static const String startsWhenPlaced =
      "The exercise starts once you're in position.";
  static const String countdown = 'Starting in five.';
  static const String goOn = "Continue when you're ready.";
  static const String away = 'Paused. Come back into view to continue.';
  static const String startGently = "Start gently when you're ready.";

  /// Said before the suggestion that follows a movement without a number.
  static const String tooSmall = "That one wasn't counted.";
  static const String endsSoon = 'This exercise will end soon.';

  /// Said while a movement still gives more time.
  static const String endsUnlessMoving =
      "This exercise will end soon. Move again if you'd like to continue.";
  static const String ended = 'Your session has ended.';
  static const String routineDone = 'That was the last exercise.';
}

/// The lines that only the tutorial says.
abstract final class TutorialLines {
  static const String sign = 'Raise one hand to start.';
  static const String signSeen = "That's how you start.";
  static const String goOn = 'Raise one hand or tap Continue.';
  static const String pause = 'Tap Pause whenever you need a break.';
  static const String done = "You're ready to exercise.";
}

const List<String> _numbers = <String>[
  'One',
  'Two',
  'Three',
  'Four',
  'Five',
  'Six',
  'Seven',
  'Eight',
];

/// The most repetitions that have a number to say.
int get mostCounted => _numbers.length;

/// The number of a counted repetition.
String countLine(int repetition) => '${_numbers[repetition - 1]}.';

/// Said in place of the last number, once an exercise has all of them.
String completedLine(int repetitions) =>
    "That's ${_numbers[repetitions - 1].toLowerCase()} "
    '${repetitions == 1 ? 'repetition' : 'repetitions'}.';

/// Said when a rest begins, about the exercise after it.
String restLine(MotionExerciseDefinition exercise) =>
    'Rest for as long as you like. Next, '
    '${wordingFor(exercise.exerciseId).plural}.';

/// "2 of 5 repetitions"
String countOf(int done, int target) =>
    '$done of $target ${target == 1 ? 'repetition' : 'repetitions'}';

/// "1 repetition", "4 repetitions"
String repetitionCount(int count) =>
    '$count ${count == 1 ? 'repetition' : 'repetitions'}';

/// Both halves of a movement in one line, for someone who moves too fast to
/// read the two halves in turn.
String bothWays(MotionExerciseDefinition exercise) =>
    _bothWays[exercise.exerciseId] ?? exercise.goingOut;

const Map<String, String> _bothWays = <String, String>{
  'seated_bilateral_lateral_arm_raise': 'Raise and lower your arms',
  'seated_bilateral_forward_reach': 'Reach forward and back',
  'seated_bilateral_elbow_flexion': 'Bend and straighten your elbows',
  'seated_chest_press': 'Push your hands forward and back',
  'seated_lateral_trunk_lean': 'Lean from side to side',
  'seated_upper_body_turn': 'Turn from side to side',
  'seated_alternating_march': 'Keep marching',
  'seated_knee_extension': 'Straighten one knee, then the other',
  'seated_heel_raise': 'Lift and lower your heels',
  'seated_toe_lift': 'Lift and lower your toes',
  'sit_to_stand': 'Stand up and sit down',
  'standing_hip_flexion': 'Lift one knee, then the other',
  'standing_knee_flexion': 'Bend one knee, then the other',
  'standing_side_leg_raise': 'Lift one leg, then the other',
  'standing_heel_raise': 'Lift and lower your heels',
  'standing_back_leg_reach': 'Reach one leg back, then the other',
  'supported_shallow_knee_bend': 'Bend and straighten your knees',
};

/// What the coach says for [kind] during [exercise].
///
/// Whatever asks for more effort is optional, and the same sentence says so.
String promptFor(ExerciseCueKind kind, MotionExerciseDefinition exercise) {
  final ExerciseSpec spec = exercise.engineSpec;
  return switch (kind) {
    ExerciseCueKind.amplitude ||
    ExerciseCueKind.tooSmall => spec.cues.amplitude,
    ExerciseCueKind.slowerPace => 'Move a little slower, if comfortable.',
    ExerciseCueKind.smoothness =>
      'Try one smooth, easy movement, if comfortable.',
    ExerciseCueKind.symmetry => 'Move both sides evenly, if comfortable.',
    ExerciseCueKind.alternation =>
      'Switch to your other side for the next one, if comfortable.',
    ExerciseCueKind.returnToStart =>
      "${exercise.comingBack} when you're ready.",
    ExerciseCueKind.bothSides =>
      '${wordingFor(exercise.exerciseId).bothSidesCue.replaceFirst('.', '')}, '
          'if comfortable.',
    ExerciseCueKind.sideLean =>
      spec.posture == ExercisePosture.seated
          ? 'Sit tall as you move, if comfortable.'
          : 'Hold your support, and stand tall if comfortable.',
    ExerciseCueKind.straighterElbows =>
      'Keep your arms a little straighter, if comfortable.',
    ExerciseCueKind.straighterKnee =>
      'Keep the lifted leg a little straighter, if comfortable.',
    ExerciseCueKind.smallerRange => 'Keep the bend small and easy.',
    ExerciseCueKind.differentMovement => wordingFor(
      exercise.exerciseId,
    ).expectedCue,
    ExerciseCueKind.readyToStart => SessionLines.startGently,
    ExerciseCueKind.positive => spec.cues.positive,
  };
}

/// The kinds of prompts that [exercise] can cause.
Iterable<ExerciseCueKind> promptsOf(MotionExerciseDefinition exercise) {
  final ExerciseSpec spec = exercise.engineSpec;
  final bool alternates = spec.laterality == ExerciseLaterality.alternating;
  return <ExerciseCueKind>[
    ExerciseCueKind.amplitude,
    ExerciseCueKind.slowerPace,
    ExerciseCueKind.smoothness,
    ExerciseCueKind.returnToStart,
    ExerciseCueKind.sideLean,
    ExerciseCueKind.differentMovement,
    ExerciseCueKind.straighterElbows,
    ExerciseCueKind.straighterKnee,
    ExerciseCueKind.readyToStart,
    if (spec.laterality ==
        ExerciseLaterality.bilateralSync) ...<ExerciseCueKind>[
      ExerciseCueKind.symmetry,
      ExerciseCueKind.bothSides,
    ],
    if (alternates || spec.laterality == ExerciseLaterality.none)
      ExerciseCueKind.alternation,
    if (exercise.exerciseId == 'supported_shallow_knee_bend')
      ExerciseCueKind.smallerRange,
  ];
}

/// What to say when a repetition followed a suggestion, or null. Every
/// repetition has its number, so praise without a suggestion before it would
/// only be one more sentence to follow.
String? praiseFor(ExercisePraise? praise) => switch (praise) {
  ExercisePraise.largerRange => 'You moved a little farther that time.',
  ExercisePraise.slowerPace => 'You took that one a little slower.',
  ExercisePraise.smoother => 'That one was smoother.',
  ExercisePraise.upright => 'Your upper body stayed upright.',
  ExercisePraise.straighterArms => 'Your arms were straighter this time.',
  ExercisePraise.counted ||
  ExercisePraise.ownPace ||
  ExercisePraise.largestRange ||
  ExercisePraise.guideRange ||
  null => null,
};

/// The change of position before [next], or null when the person can stay.
///
/// [followers] is how many exercises from [next] on share its position.
String? positionChange(
  MotionExerciseDefinition current,
  MotionExerciseDefinition next, {
  required int followers,
}) {
  bool sits(MotionExerciseDefinition exercise) =>
      exercise.equipment == MotionEquipment.chair;
  if (sits(current) == sits(next)) return null;
  final String subject = followers > 1
      ? 'The next exercises are'
      : 'The next exercise is';
  return switch (next.equipment) {
    MotionEquipment.chair => '$subject seated. Sit in a stable chair.',
    MotionEquipment.chairToHold =>
      '$subject standing. Move your phone back and place a stable chair '
          'beside you.',
    MotionEquipment.support =>
      '$subject standing. Move your phone back and stand beside a stable '
          'support.',
  };
}

/// The parts of the body, as guidance names them.
const List<String> framingParts = <String>[
  'face',
  'shoulders',
  'hips',
  'elbows',
  'hands',
  'knees',
  'feet',
];

/// What to do so that the camera sees enough, one step at a time.
///
/// These have no period, because they are shown large. No sentence asks for a
/// step backward, which makes a fall more likely.
abstract final class FramingLines {
  static const String sit = 'Sit where the camera can see you';
  static const String stand = 'Stand where the camera can see you';
  static const String comeBack = 'Come back into view';
  static const String middle = 'Stay in the middle';
  static const String closer = 'Come a little closer';

  static String farther(String part) =>
      'Move the phone farther away to show your $part';

  /// For an exercise of the feet, where more distance would make the feet too
  /// small to measure.
  static String tilt(String part) => 'Tilt the phone down to show your $part';
  static String unclear(String part) =>
      "The camera can't see your $part clearly";

  /// What the camera can miss in the exercises that it follows.
  static Set<String> get all => <String>{
    middle,
    closer,
    comeBack,
    for (final MotionExerciseDefinition exercise
        in measurableExercises) ...<String>[
      exercise.equipment == MotionEquipment.chair ? sit : stand,
      for (final String part in _partsOf(exercise)) ...<String>[
        unclear(part),
        needsOnlyFeet(exercise) ? tilt(part) : farther(part),
      ],
    ],
  };

  /// Whether the camera follows nothing above the knees.
  static bool needsOnlyFeet(MotionExerciseDefinition exercise) => _partsOf(
    exercise,
  ).intersection(const <String>{'shoulders', 'hips'}).isEmpty;

  static Set<String> _partsOf(MotionExerciseDefinition exercise) => <String>{
    for (final String name in exercise.engineSpec.requiredLandmarks)
      switch (name.split('_')[1]) {
        'shoulder' => 'shoulders',
        'hip' => 'hips',
        'elbow' => 'elbows',
        'wrist' => 'hands',
        'knee' => 'knees',
        _ => 'feet',
      },
  };
}
