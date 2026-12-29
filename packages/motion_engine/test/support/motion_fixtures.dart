/// Pose streams shared by the engine tests.
///
/// Real footage comes from the archived landmark replays that the app tests
/// already use, so no additional recordings are stored in this package.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';

const String armRaise = 'seated_bilateral_lateral_arm_raise';
const String forwardReach = 'seated_bilateral_forward_reach';
const String elbowBend = 'seated_bilateral_elbow_flexion';

final String _root = Directory('../../assets/motion').existsSync()
    ? '../..'
    : throw StateError('run the tests from packages/motion_engine');

final Map<String, Map<String, Object?>> _templates =
    <String, Map<String, Object?>>{};

Map<String, Object?> templateFor(String exerciseId) => _templates.putIfAbsent(
      exerciseId,
      () => jsonDecode(
        File('$_root/assets/motion/templates/$exerciseId.template.v1.json')
            .readAsStringSync(),
      ) as Map<String, Object?>,
    );

Object? _decodeFixture(String name) => jsonDecode(
      utf8.decode(
        gzip.decode(File('$_root/test/fixtures/$name').readAsBytesSync()),
      ),
    );

final Map<String, Object?> _replays =
    (_decodeFixture('motion-replays.v1.json.gz')!
        as Map<String, Object?>)['exercises']! as Map<String, Object?>;

final Map<String, Object?> _expanded =
    _decodeFixture('expanded_motion_exercises.v1.json.gz')!
        as Map<String, Object?>;

/// Landmarks extracted from the National Institute on Aging footage.
List<PoseFrame> footage(String exerciseId) => _replay(exerciseId, 'nia');

/// Landmarks of an analytic body performing [exerciseId].
List<PoseFrame> analytic(String exerciseId, {int repetitions = 4}) {
  if (_replays.containsKey(exerciseId)) {
    return _replay(exerciseId, 'synthetic');
  }
  final List<Object?> cycles = (_expanded[exerciseId]!
      as Map<String, Object?>)['cycles']! as List<Object?>;
  final List<PoseFrame> frames = <PoseFrame>[];
  for (int index = 0; index < repetitions; index += 1) {
    for (final Object? value
        in cycles[index % cycles.length]! as List<Object?>) {
      final List<double> points = (value! as List<Object?>)
          .map((Object? number) => (number! as num).toDouble())
          .toList(growable: false);
      frames.add(
        PoseFrame(
          timestampMs: frames.length * 50,
          landmarks: List<PoseLandmark>.generate(
            33,
            (int point) => PoseLandmark(
              position: Vector3(
                points[3 * point],
                points[3 * point + 1],
                points[3 * point + 2],
              ),
              visibility: 1,
            ),
          ),
        ),
      );
    }
  }
  return frames;
}

List<PoseFrame> _replay(String exerciseId, String source) {
  final Map<String, Object?> replay = (_replays[exerciseId]!
      as Map<String, Object?>)[source]! as Map<String, Object?>;
  return (replay['frames']! as List<Object?>).map((Object? value) {
    final List<Object?> frame = value! as List<Object?>;
    final List<int>? points = (frame[1] as List<Object?>?)?.cast<int>();
    return PoseFrame(
      timestampMs: frame[0]! as int,
      landmarks: points == null
          ? null
          : List<PoseLandmark>.generate(
              33,
              (int point) => PoseLandmark(
                position: Vector3(
                  points[4 * point] / 10000,
                  points[4 * point + 1] / 10000,
                  points[4 * point + 2] / 10000,
                ),
                visibility: points[4 * point + 3] / 1000,
              ),
            ),
    );
  }).toList(growable: false);
}

/// One raise-and-lower cycle of the parametric arm raise.
final class ArmRep {
  const ArmRep({
    this.left = 76,
    this.right = 75,
    this.seconds = 5.2,
    this.elbowBend = 0,
    this.sideLean = 0,
  });

  /// Degrees each arm travels from its resting angle.
  final double left;
  final double right;
  final double seconds;

  /// Constant bend at both elbows, in degrees.
  final double elbowBend;

  /// Sideways trunk tilt reached at the top of the movement, in degrees.
  final double sideLean;
}

/// A seated person facing the camera who performs [repetitions].
///
/// [visibleAt] hides the whole pose when it returns false. [wobble] adds a
/// sinusoid of that many degrees at [wobbleHz] to both arms.
List<PoseFrame> armRaises(
  List<ArmRep> repetitions, {
  double restSeconds = 1.2,
  double framesPerSecond = 30,
  double wobble = 0,
  double wobbleHz = 2,
  bool Function(int timestampMs)? visibleAt,
}) {
  final List<PoseFrame> frames = <PoseFrame>[];
  int index = 0;
  void add(ArmRep rep, double fraction) {
    final int timestampMs = (index * 1000 / framesPerSecond).round();
    index += 1;
    final double shake =
        wobble * math.sin(2 * math.pi * wobbleHz * timestampMs / 1000);
    frames.add(
      PoseFrame(
        timestampMs: timestampMs,
        landmarks: visibleAt?.call(timestampMs) ?? true
            ? seatedPose(
                leftArm: 12 + rep.left * fraction + shake,
                rightArm: 12 + rep.right * fraction + shake,
                elbowBend: rep.elbowBend,
                sideLean: rep.sideLean * fraction,
              )
            : null,
      ),
    );
  }

  void rest(ArmRep rep) {
    for (int step = 0; step < restSeconds * framesPerSecond; step += 1) {
      add(rep, 0);
    }
  }

  rest(repetitions.first);
  for (final ArmRep rep in repetitions) {
    final int count = (rep.seconds * framesPerSecond).round();
    for (int step = 0; step < count; step += 1) {
      add(rep, (1 - math.cos(2 * math.pi * step / count)) / 2);
    }
    rest(rep);
  }
  return frames;
}

/// World landmarks for a seated person facing the camera, in metres with y
/// pointing down and the camera toward negative z.
List<PoseLandmark> seatedPose({
  double leftArm = 12,
  double rightArm = 12,
  double elbowBend = 0,
  double sideLean = 0,
}) {
  final List<Vector3> points =
      List<Vector3>.filled(33, const Vector3(0, -0.65, 0));
  double radians(double degrees) => degrees * math.pi / 180;
  void arm(String side, double sign, double raise) {
    final Vector3 shoulder = Vector3(sign * 0.18, -0.5, 0);
    final double angle = radians(raise);
    final Vector3 elbow = shoulder +
        Vector3(sign * 0.28 * math.sin(angle), 0.28 * math.cos(angle), 0);
    // The forearm bends upward within the plane of the raise.
    final double forearm = angle + radians(elbowBend);
    points[landmarkIndex['${side}_shoulder']!] = shoulder;
    points[landmarkIndex['${side}_elbow']!] = elbow;
    points[landmarkIndex['${side}_wrist']!] = elbow +
        Vector3(sign * 0.25 * math.sin(forearm), 0.25 * math.cos(forearm), 0);
  }

  void leg(String side, double sign) {
    points[landmarkIndex['${side}_hip']!] = Vector3(sign * 0.11, 0, 0);
    points[landmarkIndex['${side}_knee']!] = Vector3(sign * 0.11, 0.03, -0.42);
    points[landmarkIndex['${side}_ankle']!] = Vector3(sign * 0.11, 0.45, -0.42);
    points[landmarkIndex['${side}_foot_index']!] =
        Vector3(sign * 0.11, 0.5, -0.57);
  }

  arm('left', 1, leftArm);
  arm('right', -1, rightArm);
  if (sideLean != 0) {
    final double angle = radians(sideLean);
    for (int index = 0; index < 23; index += 1) {
      final Vector3 point = points[index];
      points[index] = Vector3(
        point.x * math.cos(angle) - point.y * math.sin(angle),
        point.x * math.sin(angle) + point.y * math.cos(angle),
        point.z,
      );
    }
  }
  leg('left', 1);
  leg('right', -1);
  return <PoseLandmark>[
    for (final Vector3 point in points)
      PoseLandmark(position: point, visibility: 1),
  ];
}

PoseStream streamOf(List<PoseFrame> frames) => PoseStream(
      schemaVersion: 'pose-stream.v1',
      engineVersion: 'test',
      poseModel: const PoseModelContract(
        runtime: 'mediapipe_tasks',
        model: 'pose_landmarker',
        version: '0.10',
        coordinateSpace: 'mediapipe_world_3d',
      ),
      camera: const CameraContract(
        orientation: 'portrait_up',
        mirrored: false,
        width: 480,
        height: 640,
      ),
      frames: frames,
    );

/// Run the offline analysis exactly as the app does.
Map<String, Object?> analyzeFrames(List<PoseFrame> frames, String exerciseId) =>
    analyzePoseStream(
      streamOf(frames),
      ExerciseTemplate.fromJson(templateFor(exerciseId)),
      engineVersion: 'test',
    );

/// Patterns of every repetition the offline segmentation accepts.
List<MovementPattern> observedPatterns(
  List<PoseFrame> frames,
  String exerciseId,
) {
  final ExerciseSpec spec = exerciseSpecById(exerciseId);
  final List<int> timestamps = <int>[
    for (final PoseFrame frame in frames) frame.timestampMs,
  ];
  final List<double> primary = lowpassTimestamped(
    computeFeatures(streamOf(frames), spec)[spec.primarySignal]!,
    timestamps,
  );
  final ReferenceMotion reference =
      ReferenceMotion.fromTemplate(templateFor(exerciseId));
  final List<MovementPattern> patterns = <MovementPattern>[];
  for (final RepBoundary rep in segmentReps(
    primary,
    timestamps,
    SegmentationConfig(
      referenceRomDeg: reference.romDeg,
      referenceTempoS: reference.tempoS,
    ),
  )) {
    final int start = math.max(0, rep.startIndex - 6);
    final int end = math.min(frames.length, rep.endIndex + 5);
    final MovementPattern? pattern = MovementPattern.observe(
      frames.sublist(start, end),
      primary.sublist(start, end),
    );
    if (pattern != null) patterns.add(pattern);
  }
  return patterns;
}
