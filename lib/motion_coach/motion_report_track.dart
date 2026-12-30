import 'dart:math' as math;
import 'dart:ui';

import 'motion_coach_session.dart';
import 'motion_pose_bridge.dart';

/// The joints of the person in their own video, over time.
///
/// Positions run from 0 to 1 across the displayed video, and times count
/// from the start of the file.
class MotionReportTrack {
  MotionReportTrack(List<MotionPoseSample> samples)
    : _times = <int>[
        for (final MotionPoseSample sample in samples)
          sample.detection.timestampMs,
      ],
      _poses = <List<MotionPoseLandmark>?>[
        for (final MotionPoseSample sample in samples)
          sample.detection.normalizedLandmarks,
      ];

  /// Joints the model is unsure of stay hidden, so no line points at a guess.
  static const double _minimumVisibility = 0.5;

  /// Two poses further apart than this are not blended.
  static const int _maximumBlendMs = 200;

  final List<int> _times;
  final List<List<MotionPoseLandmark>?> _poses;

  /// Time of the first analysed frame. Repetition times count from it.
  Duration get start => Duration(milliseconds: _times.firstOrNull ?? 0);

  /// The visible joints at [position], keyed by MediaPipe landmark index.
  Map<int, Offset> at(Duration position) {
    if (_times.isEmpty) return const <int, Offset>{};
    final int ms = position.inMilliseconds;
    int low = 0;
    int high = _times.length - 1;
    while (low < high) {
      final int middle = (low + high + 1) ~/ 2;
      if (_times[middle] <= ms) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    final List<MotionPoseLandmark>? pose = _poses[low];
    if (pose == null || (ms - _times[low]).abs() > _maximumBlendMs * 2) {
      return const <int, Offset>{};
    }
    final int next = math.min(low + 1, _times.length - 1);
    final int gap = _times[next] - _times[low];
    final List<MotionPoseLandmark> target = gap > 0 && gap <= _maximumBlendMs
        ? _poses[next] ?? pose
        : pose;
    final double mix = gap <= 0
        ? 0
        : ((ms - _times[low]) / gap).clamp(0.0, 1.0);
    return <int, Offset>{
      for (int joint = 11; joint < 33; joint += 1)
        if (pose[joint].visibility >= _minimumVisibility)
          joint: Offset(
            lerpDouble(pose[joint].x, target[joint].x, mix)!,
            lerpDouble(pose[joint].y, target[joint].y, mix)!,
          ),
    };
  }

  /// The area the person covers, with the head and without rare outliers.
  late final Rect bounds = _measure();

  Rect _measure() {
    final List<double> xs = <double>[];
    final List<double> ys = <double>[];
    final int step = math.max(1, _poses.length ~/ 200);
    for (int index = 0; index < _poses.length; index += step) {
      final List<MotionPoseLandmark>? pose = _poses[index];
      if (pose == null) continue;
      for (final int joint in const <int>[0, 11, 12, 15, 16, 23, 24, 27, 28]) {
        if (pose[joint].visibility < _minimumVisibility) continue;
        xs.add(pose[joint].x);
        ys.add(pose[joint].y);
      }
    }
    if (xs.length < 20) return const Rect.fromLTRB(0, 0, 1, 1);
    xs.sort();
    ys.sort();
    double at(List<double> values, double share) =>
        values[((values.length - 1) * share).round()].clamp(0.0, 1.0);
    return Rect.fromLTRB(
      at(xs, 0.01),
      at(ys, 0.01),
      at(xs, 0.99),
      at(ys, 0.99),
    );
  }
}

/// Where to place a picture of proportions [aspect] so that the person, who
/// covers [person] of it, is large and complete inside [box].
///
/// The picture may leave a margin or run past the box. Its scale stays
/// between fitting the whole picture and twice the scale that fills the box.
Rect placeAroundPerson(Size box, double aspect, Rect person) {
  if (box.isEmpty || aspect <= 0) return Rect.zero;
  final double contain = math.min(box.width, box.height * aspect);
  final double cover = math.max(box.width, box.height * aspect);
  final Rect area = _withOutline(person);
  final double fit = math.min(
    box.width / area.width,
    box.height * aspect / area.height,
  );
  final double width = fit.clamp(contain, cover * 2);
  final Size size = Size(width, width / aspect);
  double start(double room, double length, double center) => length <= room
      ? (room - length) / 2
      : (room / 2 - center * length).clamp(room - length, 0.0);
  return Offset(
        start(box.width, size.width, area.center.dx),
        start(box.height, size.height, area.center.dy),
      ) &
      size;
}

/// Height over width of the picture area that [person] fills, for a panel
/// that wastes little room around them.
double personShape(double aspect, Rect person) {
  final Rect area = _withOutline(person);
  return area.height / (area.width * aspect);
}

/// The head and hands reach past the joints that are tracked.
Rect _withOutline(Rect person) => Rect.fromLTRB(
  person.left - 0.04,
  person.top - 0.08,
  person.right + 0.04,
  person.bottom + 0.04,
);
