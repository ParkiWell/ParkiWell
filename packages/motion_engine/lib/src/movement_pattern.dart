/// Recognizes which exercise a repetition looks like.
///
/// A repetition is summarized by how each body segment turns between the
/// resting pose and the top of the movement. Directions are expressed in a
/// body-relative frame, so the summary does not depend on where the person
/// sits, how far away they are, or which way the camera image is mirrored.
library;

import 'dart:math' as math;

import 'exercise_specs.dart';
import 'features.dart';
import 'models.dart';

/// How well a movement agrees with the exercise it was meant to be.
enum ExerciseMatch { match, unsure, different }

/// Body segments in table order. The left and right rows alternate, and
/// [_mirrorIndex] relies on that order.
const List<(String, String)> _segments = <(String, String)>[
  ('left_shoulder', 'right_shoulder'),
  (midHipPoint, midShoulderPoint),
  ('left_shoulder', 'left_elbow'),
  ('right_shoulder', 'right_elbow'),
  ('left_elbow', 'left_wrist'),
  ('right_elbow', 'right_wrist'),
  ('left_hip', 'left_knee'),
  ('right_hip', 'right_knee'),
  ('left_knee', 'left_ankle'),
  ('right_knee', 'right_ankle'),
  ('left_ankle', 'left_foot_index'),
  ('right_ankle', 'right_foot_index'),
];

const int _shoulderLine = 0;
const int _trunk = 1;

/// Table index of the left thigh. Everything from here on belongs to the legs,
/// and everything before it to the trunk and the arms.
const int leftThighSegment = 6;
const int rightThighSegment = 7;
const int segmentCount = 12;

/// Pairs of segments whose angle is a joint angle: shoulders, elbows, hips, and
/// knees.
const List<(int, int)> _joints = <(int, int)>[
  (_trunk, 2),
  (_trunk, 3),
  (2, 4),
  (3, 5),
  (_trunk, 6),
  (_trunk, 7),
  (6, 8),
  (7, 9),
];

const double _minimumVisibility = 0.5;

/// Unit directions of every segment, or null where the segment is not
/// visible. The axes are toward the person's right, up, and forward.
typedef SegmentPose = List<Vector3?>;

/// Read the segment directions from one frame, or null without a usable
/// left-to-right body axis.
SegmentPose? segmentPose(List<PoseLandmark>? points) {
  if (points == null || points.length != 33) {
    return null;
  }
  final Vector3? axis = _bodyAxis(points);
  if (axis == null) {
    return null;
  }
  // The person faces the camera, so forward is the horizontal normal of the
  // body axis that points toward it (negative depth).
  final double sign = axis.x > 0 ? -1 : 1;
  final Vector3 forward = Vector3(-axis.z * sign, 0, axis.x * sign);
  return <Vector3?>[
    for (final (String from, String to) in _segments)
      _direction(visiblePosition(points, from), visiblePosition(points, to),
          axis, forward),
  ];
}

Vector3? _bodyAxis(List<PoseLandmark> points) {
  for (final String joint in const <String>['hip', 'shoulder']) {
    final Vector3? left = visiblePosition(points, 'left_$joint');
    final Vector3? right = visiblePosition(points, 'right_$joint');
    if (left == null || right == null) {
      continue;
    }
    final Vector3 delta = right - left;
    final double width = math.sqrt(delta.x * delta.x + delta.z * delta.z);
    if (width > 1e-4) {
      return Vector3(delta.x / width, 0, delta.z / width);
    }
  }
  return null;
}

/// How far the hips are turned away from the camera, from 0 to 90 degrees.
double? bodyTurnDeg(List<PoseLandmark>? points) {
  final Vector3? axis =
      points == null || points.length != 33 ? null : _bodyAxis(points);
  return axis == null
      ? null
      : math.atan2(axis.z.abs(), axis.x.abs()) * 180 / math.pi;
}

/// The position of a landmark or a middle point, or null when it was hidden.
Vector3? visiblePosition(List<PoseLandmark> points, String name) {
  if (name == midHipPoint || name == midShoulderPoint) {
    final String joint = name == midHipPoint ? 'hip' : 'shoulder';
    final Vector3? left = visiblePosition(points, 'left_$joint');
    final Vector3? right = visiblePosition(points, 'right_$joint');
    return left == null || right == null ? null : (left + right) / 2;
  }
  final PoseLandmark landmark = points[landmarkIndex[name]!];
  final Vector3? position = landmark.position;
  // An exactly zero position is a placeholder for a landmark that the
  // detector did not report. A detected landmark never lands there.
  if (position == null ||
      !position.isFinite ||
      landmark.visibility < _minimumVisibility ||
      (position.x == 0 && position.y == 0 && position.z == 0)) {
    return null;
  }
  return position;
}

Vector3? _direction(
  Vector3? from,
  Vector3? to,
  Vector3 axis,
  Vector3 forward,
) {
  if (from == null || to == null) {
    return null;
  }
  final Vector3 ray = to - from;
  final double length = math.sqrt(_dot(ray, ray));
  if (length < 1e-5) {
    return null;
  }
  return Vector3(
    _dot(ray, axis) / length,
    -ray.y / length,
    _dot(ray, forward) / length,
  );
}

/// The resting pose and top pose of one repetition.
final class MovementPattern {
  const MovementPattern({required this.rest, required this.peak});

  /// Decode one generated table row of whole hundredths. A zero direction
  /// stands for a segment that was not visible in the reference.
  factory MovementPattern.fromTable(String row) {
    final List<int> values = row.split(' ').map(int.parse).toList();
    SegmentPose pose(int offset) => <Vector3?>[
          for (int index = 0; index < segmentCount; index += 1)
            _tableDirection(values, offset + 3 * index),
        ];
    return MovementPattern(
      rest: pose(0),
      peak: pose(3 * segmentCount),
    );
  }

  /// Average the poses near rest and near the top of one repetition.
  ///
  /// [primary] is the exercise's primary signal for the same frames.
  static MovementPattern? observe(
    List<PoseFrame> frames,
    List<double> primary,
  ) {
    final List<double> finite = <double>[
      for (final double value in primary)
        if (value.isFinite) value,
    ];
    if (finite.length < 3) {
      return null;
    }
    final double low = finite.reduce(math.min);
    final double range = finite.reduce(math.max) - low;
    if (range <= 0) {
      return null;
    }
    final List<SegmentPose> rest = <SegmentPose>[];
    final List<SegmentPose> peak = <SegmentPose>[];
    for (int index = 0; index < frames.length; index += 1) {
      final double level = (primary[index] - low) / range;
      if (!(level <= 0.2 || level >= 0.85)) {
        continue;
      }
      final SegmentPose? pose = segmentPose(frames[index].landmarks);
      if (pose != null) {
        (level <= 0.2 ? rest : peak).add(pose);
      }
    }
    return rest.isEmpty || peak.isEmpty
        ? null
        : MovementPattern(rest: averagePoses(rest), peak: averagePoses(peak));
  }

  final SegmentPose rest;
  final SegmentPose peak;

  /// The same movement performed by the opposite side.
  MovementPattern get mirrored =>
      MovementPattern(rest: _mirror(rest), peak: _mirror(peak));

  /// Sideways trunk tilt in degrees, positive toward the person's right.
  double? get restTilt => _tilt(rest);
  double? get peakTilt => _tilt(peak);

  /// Side that the shoulders turned toward at the top of the movement.
  String? get turnSide {
    final Vector3? line = peak[_shoulderLine];
    if (line == null || line.z.abs() < 0.12) {
      return null;
    }
    // Turning left brings the right shoulder toward the camera.
    return line.z > 0 ? 'left' : 'right';
  }

  /// Whether both whole arms were visible at the top of the movement.
  bool get showsElbows => peak.getRange(2, 6).every(
        (Vector3? direction) => direction != null,
      );

  /// Bend added at one knee between rest and the top, in degrees.
  double? kneeBendChange(String side) {
    final int thigh = side == 'left' ? leftThighSegment : rightThighSegment;
    return _jointChange(this, thigh, thigh + 2);
  }

  /// Change of the joint between two segments, summed over both shoulders or
  /// both elbows, in degrees. It is NaN when one of them was not visible.
  double get shoulderChange => _pairChange(0);
  double get elbowChange => _pairChange(2);

  double _pairChange(int first) {
    double total = 0;
    for (final (int, int) joint in _joints.getRange(first, first + 2)) {
      total += (_jointChange(this, joint.$1, joint.$2) ?? double.nan).abs();
    }
    return total;
  }

  /// Turn of one segment between rest and the top, in degrees.
  double? turnDeg(int segment) => _angleBetween(rest[segment], peak[segment]);

  /// Angle of a resting segment from straight down, in degrees.
  double? restFromDownDeg(int segment) =>
      _angleBetween(rest[segment], const Vector3(0, -1, 0));

  /// Squared turn of one segment, which shows its part of the movement.
  double energyOf(int segment) {
    final Vector3? turn = _difference(peak[segment], rest[segment]);
    return turn == null ? 0 : _dot(turn, turn);
  }

  static double? _tilt(SegmentPose pose) {
    final Vector3? trunk = pose[_trunk];
    return trunk == null ? null : math.atan2(trunk.x, trunk.y) * 180 / math.pi;
  }

  static SegmentPose _mirror(SegmentPose pose) => <Vector3?>[
        for (int index = 0; index < segmentCount; index += 1)
          _mirrorDirection(index, pose[_mirrorIndex(index)]),
      ];

  static int _mirrorIndex(int index) =>
      index <= _trunk ? index : (index.isEven ? index + 1 : index - 1);

  static Vector3? _mirrorDirection(int index, Vector3? value) => value == null
      ? null
      // Mirroring swaps the ends of the shoulder line, which reverses it.
      : index == _shoulderLine
          ? Vector3(value.x, -value.y, -value.z)
          : Vector3(-value.x, value.y, value.z);
}

Vector3? _tableDirection(List<int> values, int offset) {
  final int x = values[offset];
  final int y = values[offset + 1];
  final int z = values[offset + 2];
  if (x == 0 && y == 0 && z == 0) {
    return null;
  }
  final double length = math.sqrt((x * x + y * y + z * z).toDouble());
  return Vector3(x / length, y / length, z / length);
}

SegmentPose averagePoses(List<SegmentPose> poses) => <Vector3?>[
      for (int index = 0; index < segmentCount; index += 1)
        _averageDirection(<Vector3>[
          for (final SegmentPose pose in poses)
            if (pose[index] case final Vector3 direction) direction,
        ], poses.length),
    ];

Vector3? _averageDirection(List<Vector3> directions, int poseCount) {
  if (directions.isEmpty || directions.length < poseCount / 2) {
    return null;
  }
  Vector3 total = const Vector3(0, 0, 0);
  for (final Vector3 direction in directions) {
    total = total + direction;
  }
  final double length = math.sqrt(_dot(total, total));
  return length < 1e-6 ? null : total / length;
}

/// Agreement between two movements, where 1 means the same segments turn the
/// same way in the same proportion. Overall size does not affect the result.
///
/// [compare] can restrict the segments, by table index, to part of the body.
/// Returns null when too little of the reference movement is visible to
/// decide.
double? patternSimilarity(
  MovementPattern observed,
  MovementPattern reference, {
  bool Function(int segment)? compare,
}) {
  double product = 0;
  double observedEnergy = 0;
  double referenceEnergy = 0;
  double hiddenEnergy = 0;
  for (int index = 0; index < segmentCount; index += 1) {
    final Vector3? referenceTurn =
        _difference(reference.peak[index], reference.rest[index]);
    if (referenceTurn == null || !(compare?.call(index) ?? true)) {
      continue;
    }
    final Vector3? observedTurn =
        _difference(observed.peak[index], observed.rest[index]);
    if (observedTurn == null) {
      hiddenEnergy += _dot(referenceTurn, referenceTurn);
      continue;
    }
    product += _dot(observedTurn, referenceTurn);
    observedEnergy += _dot(observedTurn, observedTurn);
    referenceEnergy += _dot(referenceTurn, referenceTurn);
  }
  if (referenceEnergy <= 0 ||
      observedEnergy <= 0 ||
      hiddenEnergy > 0.4 * (hiddenEnergy + referenceEnergy)) {
    return null;
  }
  final double segments = product / math.sqrt(observedEnergy * referenceEnergy);

  // Segment directions alone cannot separate a bend at the elbow from a lift
  // at the shoulder that carries the forearm along, so joint angles count for
  // half of the result.
  double jointProduct = 0;
  double observedJoints = 0;
  double referenceJoints = 0;
  for (final (int first, int second) in _joints) {
    if (!(compare?.call(first) ?? true) || !(compare?.call(second) ?? true)) {
      continue;
    }
    final double? observedChange = _jointChange(observed, first, second);
    final double? referenceChange = _jointChange(reference, first, second);
    if (observedChange == null || referenceChange == null) {
      continue;
    }
    jointProduct += observedChange * referenceChange;
    observedJoints += observedChange * observedChange;
    referenceJoints += referenceChange * referenceChange;
  }
  // Exercises such as side leans hold every joint still.
  final double joints = referenceJoints < 15 * 15
      ? 1
      : observedJoints <= 0
          ? 0
          : jointProduct / math.sqrt(observedJoints * referenceJoints);
  return segments * (0.5 + 0.5 * joints);
}

double? _jointChange(MovementPattern pattern, int first, int second) {
  final double? before =
      _angleBetween(pattern.rest[first], pattern.rest[second]);
  final double? after =
      _angleBetween(pattern.peak[first], pattern.peak[second]);
  return before == null || after == null ? null : after - before;
}

double? _angleBetween(Vector3? first, Vector3? second) =>
    first == null || second == null
        ? null
        : math.acos(_dot(first, second).clamp(-1.0, 1.0)) * 180 / math.pi;

Vector3? _difference(Vector3? first, Vector3? second) =>
    first == null || second == null ? null : first - second;

double _dot(Vector3 first, Vector3 second) =>
    first.x * second.x + first.y * second.y + first.z * second.z;

/// Whether one repetition looked like the exercise that was coached.
final class PatternVerdict {
  const PatternVerdict({
    required this.match,
    required this.similarity,
    this.nearestExerciseId,
    this.nearestSimilarity,
  });

  static const PatternVerdict unseen =
      PatternVerdict(match: ExerciseMatch.unsure, similarity: null);

  final ExerciseMatch match;

  /// Agreement with the coached exercise, or null when it was not visible.
  final double? similarity;

  /// The other registered exercise that agrees best with the movement.
  final String? nearestExerciseId;
  final double? nearestSimilarity;

  /// The same measurements for a movement that something else rules out.
  PatternVerdict get asDifferent => PatternVerdict(
        match: ExerciseMatch.different,
        similarity: similarity,
        nearestExerciseId: nearestExerciseId,
        nearestSimilarity: nearestSimilarity,
      );
}
