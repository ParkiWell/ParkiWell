import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';

import 'motion_pose_bridge.dart';

const List<int> _framingLandmarks = <int>[0, 11, 12, 23, 24];

/// A part of the body that the camera can miss, named the way guidance
/// names it to the person.
enum MotionBodyPart {
  head,
  shoulders,
  elbows,
  hands,
  hips,
  knees,
  feet;

  factory MotionBodyPart.ofLandmark(int index) => switch (index) {
    <= 10 => head,
    11 || 12 => shoulders,
    13 || 14 => elbows,
    <= 22 => hands,
    23 || 24 => hips,
    25 || 26 => knees,
    _ => feet,
  };

  bool get isLowerBody => this == knees || this == feet;
}

enum MotionFramingStatus {
  lookingForPerson,
  multiplePeople,
  showMoreBody,
  showLowerBody,
  moveCloser,
  ready,
}

/// Landmark indices an exercise needs beyond the base framing set, derived
/// from its engine specification.
List<int> framingLandmarksFor(ExerciseSpec spec) => <int>[
  for (final String name in spec.requiredLandmarks)
    if (!_framingLandmarks.contains(landmarkIndex[name]!)) landmarkIndex[name]!,
];

class MotionPoseSample {
  const MotionPoseSample({
    required this.detection,
    required this.frameWidth,
    required this.frameHeight,
  });

  final MotionPoseDetection detection;
  final int frameWidth;
  final int frameHeight;
}

/// Convert a platform detection into the engine's pose frame.
///
/// Anything short of exactly one complete pose becomes a landmark-less frame
/// rather than a partially populated one: the engine treats missing data as
/// missing and abstains, which is only sound if the adapter never
/// substitutes a plausible-looking value for an absent measurement.
PoseFrame poseFrameFromDetection(
  MotionPoseDetection detection, {
  int? timestampMs,
  bool inFrame = true,
}) {
  final int frameTime = timestampMs ?? detection.timestampMs;
  if (!inFrame || detection.poseCount != 1 || !detection.hasCompletePose) {
    return PoseFrame(timestampMs: frameTime, landmarks: null);
  }
  final List<MotionPoseLandmark> normalized = detection.normalizedLandmarks!;
  final List<MotionPoseLandmark> world = detection.worldLandmarks!;
  return PoseFrame(
    timestampMs: frameTime,
    landmarks: List<PoseLandmark>.generate(
      33,
      (int index) => PoseLandmark(
        position: Vector3(world[index].x, world[index].y, world[index].z),
        visibility: math.min(
          normalized[index].visibility,
          normalized[index].presence,
        ),
      ),
      growable: false,
    ),
  );
}

MotionFramingStatus assessFraming(
  MotionPoseDetection detection, {
  List<int> additionalLandmarks = const <int>[],
}) {
  if (detection.poseCount > 1) {
    return MotionFramingStatus.multiplePeople;
  }
  final List<MotionPoseLandmark>? landmarks = detection.normalizedLandmarks;
  if (landmarks == null || landmarks.length != 33) {
    return MotionFramingStatus.lookingForPerson;
  }
  final MotionBodyPart? hidden = hiddenBodyPart(
    detection,
    additionalLandmarks: additionalLandmarks,
  );
  if (hidden != null) {
    // "Show more of your body" reads as an upper-body instruction, so legs
    // out of view have a status of their own.
    return hidden.isLowerBody
        ? MotionFramingStatus.showLowerBody
        : MotionFramingStatus.showMoreBody;
  }
  final double shoulderY = (landmarks[11].y + landmarks[12].y) / 2;
  final double hipY = (landmarks[23].y + landmarks[24].y) / 2;
  if ((hipY - shoulderY).abs() < 0.12) {
    return MotionFramingStatus.moveCloser;
  }
  return MotionFramingStatus.ready;
}

/// Whether [point] is in the picture, which spans 0 to 1. A negative [margin]
/// accepts points slightly outside it.
bool _isInPicture(MotionPoseLandmark point, {required double margin}) =>
    point.x.isFinite &&
    point.y.isFinite &&
    point.x >= margin &&
    point.x <= 1 - margin &&
    point.y >= margin &&
    point.y <= 1 - margin;

/// Index of the first required landmark that cannot be used, or null when
/// all of them can or nobody was found.
int? _hiddenLandmark(
  MotionPoseDetection detection,
  List<int> additionalLandmarks,
) {
  final List<MotionPoseLandmark>? landmarks = detection.normalizedLandmarks;
  if (landmarks == null || landmarks.length != 33) return null;
  for (final int index in _framingLandmarks.followedBy(additionalLandmarks)) {
    final MotionPoseLandmark point = landmarks[index];
    if (!_isInPicture(point, margin: -0.05) ||
        point.visibility < 0.6 ||
        point.presence < 0.6) {
      return index;
    }
  }
  return null;
}

/// The first required part of the body that the camera misses, or null when
/// every one is visible or nobody was found.
MotionBodyPart? hiddenBodyPart(
  MotionPoseDetection detection, {
  List<int> additionalLandmarks = const <int>[],
}) => switch (_hiddenLandmark(detection, additionalLandmarks)) {
  null => null,
  final int index => MotionBodyPart.ofLandmark(index),
};

/// Whether the part from [hiddenBodyPart] is inside the picture. The model is
/// then unsure of it, for example in poor light or behind the other arm, and
/// moving back does not help. A part at the very edge counts as cut off.
bool isBodyPartUnclear(
  MotionPoseDetection detection, {
  List<int> additionalLandmarks = const <int>[],
}) => switch (_hiddenLandmark(detection, additionalLandmarks)) {
  null => false,
  final int index => _isInPicture(
    detection.normalizedLandmarks![index],
    margin: 0.02,
  ),
};
