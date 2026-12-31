/// What a live session can show and say about the movement under way.
library;

/// Where the person is in a repetition.
enum LiveExercisePhase {
  /// In the resting position.
  rest,

  /// Moving away from it.
  goingOut,

  /// Far enough for a repetition, and hardly moving.
  atTop,

  /// On the way back.
  comingBack,

  /// The camera has not seen enough of the person to say.
  unknown,
}

/// Where the person is in the current movement, updated on every frame.
final class LiveMotionState {
  const LiveMotionState({
    required this.phase,
    required this.fill,
    this.lastSide,
  });

  static const LiveMotionState unseen = LiveMotionState(
    phase: LiveExercisePhase.unknown,
    fill: 0,
  );

  final LiveExercisePhase phase;

  /// Distance from rest as a share of the person's own comfortable range, from
  /// 0 to 1. The first two repetitions set that range, and it can grow.
  final double fill;

  /// `left`, `right`, or `both` for the last counted repetition, or null before
  /// the first one.
  final String? lastSide;

  bool get isMoving => switch (phase) {
        LiveExercisePhase.goingOut ||
        LiveExercisePhase.atTop ||
        LiveExercisePhase.comingBack =>
          true,
        LiveExercisePhase.rest || LiveExercisePhase.unknown => false,
      };

  bool get isTracking => phase != LiveExercisePhase.unknown;
}
