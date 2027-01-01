import 'confidence.dart';
import 'features.dart';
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

  /// Whether the camera saw the landmark [name].
  bool sees(String name) {
    final PoseLandmark? point = frame.landmarks?[landmarkIndex[name]!];
    return point != null &&
        point.position?.isFinite == true &&
        point.visibility >= trustedVisibility;
  }

  /// The angle [name] in degrees, or NaN when a part was not in view.
  double angle(String name) =>
      isClear ? _angles[name] ?? double.nan : double.nan;
}

/// Whether a part of the body was out of view for too much of [samples] to
/// compare the movement with the reference.
bool isPoorlySeen(List<MotionSample> samples) =>
    samples.where((MotionSample sample) => !sample.isClear).length >
    0.3 * samples.length;
