import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';

import 'motion_framing.dart';
import 'motion_pose_bridge.dart';

export 'motion_framing.dart';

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
/// Without exactly one complete pose, the frame has no landmarks. A point that
/// the model places outside the picture is a guess, so it counts as not seen.
/// The engine leaves out what is missing and never estimates it.
PoseFrame poseFrameFromDetection(
  MotionPoseDetection detection, {
  int? timestampMs,
}) {
  final int frameTime = timestampMs ?? detection.timestampMs;
  if (detection.poseCount != 1 || !detection.hasCompletePose) {
    return PoseFrame(timestampMs: frameTime, landmarks: null);
  }
  final List<MotionPoseLandmark> normalized = detection.normalizedLandmarks!;
  final List<MotionPoseLandmark> world = detection.worldLandmarks!;
  return PoseFrame(
    timestampMs: frameTime,
    landmarks: List<PoseLandmark>.generate(33, (int index) {
      final MotionPoseLandmark mark = normalized[index];
      return PoseLandmark(
        position: Vector3(world[index].x, world[index].y, world[index].z),
        visibility: isInPicture(mark)
            ? math.min(mark.visibility, mark.presence)
            : 0,
      );
    }, growable: false),
    trunkInPicture: _trunkInPicture(normalized),
  );
}

/// Height of the shoulders and the hips in the picture, or null when one of the
/// four is outside it.
TrunkInPicture? _trunkInPicture(List<MotionPoseLandmark> points) {
  final MotionPoseLandmark leftShoulder =
      points[landmarkIndex['left_shoulder']!];
  final MotionPoseLandmark rightShoulder =
      points[landmarkIndex['right_shoulder']!];
  final MotionPoseLandmark leftHip = points[landmarkIndex['left_hip']!];
  final MotionPoseLandmark rightHip = points[landmarkIndex['right_hip']!];
  return <MotionPoseLandmark>[
        leftShoulder,
        rightShoulder,
        leftHip,
        rightHip,
      ].every(isInPicture)
      ? TrunkInPicture(
          shoulderY: (leftShoulder.y + rightShoulder.y) / 2,
          hipY: (leftHip.y + rightHip.y) / 2,
        )
      : null;
}
