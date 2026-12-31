/// Prompts of the live coach.
///
/// The coach decides when a prompt is due and gives its code. The app decides
/// how it looks and sounds.
library;

enum ExerciseCueKind {
  /// Move further, only if it is comfortable.
  amplitude('amplitude'),

  /// Two movements in a row were too small to count.
  tooSmall('too_small'),
  slowerPace('slower_pace'),
  smoothness('smoothness'),
  symmetry('symmetry'),
  alternation('alternation'),
  returnToStart('return_to_start'),

  /// One side stayed still in an exercise that uses both together. The
  /// repetition counted.
  bothSides('both_sides'),
  sideLean('side_lean'),
  straighterElbows('straighter_elbows'),
  straighterKnee('straighter_knee'),

  /// The movement went well past the size this exercise calls for.
  smallerRange('smaller_range'),

  /// The movement looked like another exercise and was not counted.
  differentMovement('different_movement'),

  /// Nothing has happened for a while.
  readyToStart('ready_to_start'),

  /// A counted repetition without a correction. [LiveExerciseCue.praise] says
  /// what was measured.
  positive('positive');

  const ExerciseCueKind(this.code);

  /// Stored with the results, so it never changes.
  final String code;
}

/// What a counted repetition did well. Each value was measured.
enum ExercisePraise {
  /// Counted, and nothing else to say.
  counted,

  /// Counted after a correction that has not helped yet. It claims no
  /// improvement.
  ownPace,
  largerRange,
  slowerPace,
  smoother,
  upright,
  straighterArms,

  /// The largest repetition so far in this exercise.
  largestRange,

  /// As far as the guide, for the first time in this exercise.
  guideRange,
}

final class LiveExerciseCue {
  const LiveExerciseCue({
    required this.kind,
    required this.text,
    required this.isCorrective,
    this.praise,
  });

  final ExerciseCueKind kind;

  /// Set only for [ExerciseCueKind.positive].
  final ExercisePraise? praise;

  /// The reviewed sentence for this prompt.
  final String text;
  final bool isCorrective;
}
