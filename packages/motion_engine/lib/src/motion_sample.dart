import 'models.dart';

/// One frame with the angles of the exercise.
final class MotionSample {
  const MotionSample(
    this.frame,
    this._angles, {
    required this.isClear,
    this.isJump = false,
  });

  final PoseFrame frame;
  final Map<String, double> _angles;

  /// Whether every part of the body that the exercise needs was in view.
  final bool isClear;

  /// Whether the pose moved farther than a person can. It was left out.
  final bool isJump;

  /// The angle [name] in degrees, or NaN when a part was not in view.
  double angle(String name) =>
      isClear ? _angles[name] ?? double.nan : double.nan;
}
