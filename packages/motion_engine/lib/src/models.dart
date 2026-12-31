/// Camera-independent data contracts consumed by the motion engine.
library;

final class Vector3 {
  const Vector3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite;

  Vector3 operator -(Vector3 other) =>
      Vector3(x - other.x, y - other.y, z - other.z);

  Vector3 operator +(Vector3 other) =>
      Vector3(x + other.x, y + other.y, z + other.z);

  Vector3 operator /(double divisor) =>
      Vector3(x / divisor, y / divisor, z / divisor);
}

final class PoseLandmark {
  const PoseLandmark({
    required this.position,
    required this.visibility,
  });

  final Vector3? position;
  final double visibility;
}

/// Height of the trunk in the picture, as shares of the picture height from the
/// top.
final class TrunkInPicture {
  const TrunkInPicture({required this.shoulderY, required this.hipY});

  /// Middle of both shoulders, and middle of both hips.
  final double shoulderY;
  final double hipY;
}

final class PoseFrame {
  const PoseFrame({
    required this.timestampMs,
    required this.landmarks,
    this.trunkInPicture,
  });

  final int timestampMs;
  final List<PoseLandmark>? landmarks;

  /// Null when the shoulders or the hips are outside the picture, and in
  /// recordings that hold only world landmarks.
  final TrunkInPicture? trunkInPicture;
}
