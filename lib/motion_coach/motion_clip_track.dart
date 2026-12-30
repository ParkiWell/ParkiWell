import 'dart:math' as math;
import 'dart:ui';

/// The joints of the person in a demonstration clip, over time.
///
/// The positions come from the pose model that the coach runs on the phone,
/// smoothed for display. `scripts/build-clip-tracks.py` generates the files.
class MotionClipTrack {
  MotionClipTrack._({
    required this.exerciseId,
    required this.aspectRatio,
    required this.frameIntervalMs,
    required this.frameCount,
    required List<int> joints,
    required List<int> points,
  }) : _joints = joints,
       _points = points;

  factory MotionClipTrack.fromJson(Map<String, Object?> document) {
    if (document['schema_version'] != 'clip-track.v1') {
      throw const FormatException('unsupported clip track schema');
    }
    final joints = List<int>.from(document['joints']! as List<Object?>);
    final points = List<int>.from(document['points']! as List<Object?>);
    final stride = joints.length * 2;
    if (joints.isEmpty || points.isEmpty || points.length % stride != 0) {
      throw const FormatException('clip track has an inconsistent size');
    }
    return MotionClipTrack._(
      exerciseId: document['exercise_id']! as String,
      aspectRatio:
          (document['width']! as num).toDouble() /
          (document['height']! as num).toDouble(),
      frameIntervalMs: (document['frame_interval_ms']! as num).toDouble(),
      frameCount: points.length ~/ stride,
      joints: joints,
      points: points,
    );
  }

  static const double _unit = 10000;

  final String exerciseId;

  /// Width over height of the clip.
  final double aspectRatio;
  final double frameIntervalMs;
  final int frameCount;
  final List<int> _joints;
  final List<int> _points;

  /// The joints at [position], keyed by MediaPipe landmark index. Positions
  /// run from 0 to 1 across the clip, and frames are blended.
  Map<int, Offset> at(Duration position) {
    final double frame = position.inMicroseconds / 1000 / frameIntervalMs;
    final int first = frame.floor().clamp(0, frameCount - 1);
    final int second = (first + 1).clamp(0, frameCount - 1);
    final double mix = (frame - first).clamp(0.0, 1.0);
    final int stride = _joints.length * 2;
    double read(int row, int column) => _points[row * stride + column] / _unit;
    return <int, Offset>{
      for (int i = 0; i < _joints.length; i++)
        _joints[i]: Offset(
          read(first, i * 2) * (1 - mix) + read(second, i * 2) * mix,
          read(first, i * 2 + 1) * (1 - mix) + read(second, i * 2 + 1) * mix,
        ),
    };
  }

  /// The area the person covers during the whole clip, from 0 to 1.
  late final Rect bounds = _measure((_) => true);

  /// The area that [joints] cover during the whole clip.
  Rect boundsOf(Set<int> joints) => _measure(joints.contains);

  /// The highest point of the head during the clip. The track has the nose and
  /// the shoulders, and the top of a head is about two thirds of the distance
  /// between them above the nose.
  late final double headTop = () {
    if (!_joints.contains(0)) return bounds.top;
    final double nose = _measure((int joint) => joint == 0).top;
    final double shoulders = _measure((int joint) => joint == 11).top;
    return math.max(0.0, nose - (shoulders - nose) * 2 / 3);
  }();

  Rect _measure(bool Function(int joint) includes) {
    double left = 1, top = 1, right = 0, bottom = 0;
    for (int i = 0; i < _points.length; i += 2) {
      if (!includes(_joints[i ~/ 2 % _joints.length])) continue;
      final double x = _points[i] / _unit;
      final double y = _points[i + 1] / _unit;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }
}
