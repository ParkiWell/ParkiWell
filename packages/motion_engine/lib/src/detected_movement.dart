import 'movement_pattern.dart';

/// What became of a movement away from rest.
enum MovementOutcome {
  counted,
  tooSmall,

  /// Shorter than [shortestMovementMs], like a jerk or a knock.
  tooBrief,

  /// The camera lost the limb before it was nearly back.
  lostFromView,

  /// The person stayed away from rest.
  tooLong,

  /// The movement clearly was another exercise.
  different,
}

/// Shortest time that a person needs for a deliberate repetition.
const int shortestMovementMs = 450;

/// Longest repetition. It leaves room for a freeze and for a long hold.
const int longestMovementMs = 60000;

/// Stillness after which the limb has a new resting position.
const int newRestMs = 20000;

/// Longest absence of a limb from the picture that does not end its movement.
const int longestHiddenMs = 3000;

/// Share of its own range at which a movement is timed on the way out and back.
const double movementEdgeShare = 0.2;

/// One movement away from the resting position.
final class DetectedMovement {
  const DetectedMovement({
    required this.outcome,
    required this.side,
    required this.startMs,
    required this.peakMs,
    required this.endMs,
    required this.restDeg,
    required this.excursionDeg,
    required this.hiddenShare,
    this.verdict = PatternVerdict.unseen,
  });

  final MovementOutcome outcome;

  /// `left`, `right`, or `both`.
  final String side;
  final int startMs;
  final int peakMs;
  final int endMs;

  /// Main angle before the movement.
  final double restDeg;

  /// Distance between rest and the top, in degrees of the main angle.
  final double excursionDeg;

  /// Share of the time in which the camera did not see enough.
  final double hiddenShare;

  /// Whether it looked like the coached exercise.
  final PatternVerdict verdict;

  /// This movement after the exercise check.
  DetectedMovement judged(PatternVerdict verdict) => DetectedMovement(
        outcome: verdict.match == ExerciseMatch.different
            ? MovementOutcome.different
            : outcome,
        side: side,
        startMs: startMs,
        peakMs: peakMs,
        endMs: endMs,
        restDeg: restDeg,
        excursionDeg: excursionDeg,
        hiddenShare: hiddenShare,
        verdict: verdict,
      );
}
