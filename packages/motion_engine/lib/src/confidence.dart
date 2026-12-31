import 'dart:math' as math;

import 'features.dart';
import 'filtering.dart';
import 'models.dart';

enum ConfidenceLevel {
  high,
  partial,
  insufficient;

  String get serialized => name;
}

enum ReasonCode {
  lowRequiredLandmarkCoverage('low_required_landmark_coverage'),
  noFrames('no_frames'),
  noCompleteReps('no_complete_reps'),
  singleRep('single_rep'),
  insufficientRepsForSequence('insufficient_reps_for_sequence'),
  lowSamplingRate('low_sampling_rate'),
  incompleteSessionTracking('incomplete_session_tracking'),
  poseDiscontinuity('pose_discontinuity'),
  uncertainExercise('uncertain_exercise');

  const ReasonCode(this.serialized);

  final String serialized;
}

/// Median landmark speed between two poses in torso lengths per second, or
/// null when either pose cannot be normalized.
double? normalizedPoseSpeed(
  PoseFrame previous,
  PoseFrame current,
  List<int> requiredLandmarks,
) {
  final int interval = current.timestampMs - previous.timestampMs;
  final List<Vector3>? before =
      _normalizeRequired(previous.landmarks, requiredLandmarks);
  final List<Vector3>? after =
      _normalizeRequired(current.landmarks, requiredLandmarks);
  if (interval <= 0 || before == null || after == null) {
    return null;
  }
  return median(<double>[
        for (int index = 0; index < before.length; index += 1)
          _norm(after[index] - before[index]),
      ]) /
      (interval / 1000);
}

/// Visibility from which the position of a landmark is used.
const double trustedVisibility = 0.5;

/// Speed above which consecutive poses cannot belong to one moving person.
const double maximumPlausiblePoseSpeed = 8;

List<Vector3>? _normalizeRequired(
  List<PoseLandmark>? landmarks,
  List<int> required,
) {
  if (landmarks == null) {
    return null;
  }
  final Vector3? leftHip = landmarks[landmarkIndex['left_hip']!].position;
  final Vector3? rightHip = landmarks[landmarkIndex['right_hip']!].position;
  final Vector3? leftShoulder =
      landmarks[landmarkIndex['left_shoulder']!].position;
  final Vector3? rightShoulder =
      landmarks[landmarkIndex['right_shoulder']!].position;
  if (leftHip == null ||
      rightHip == null ||
      leftShoulder == null ||
      rightShoulder == null) {
    return null;
  }
  final Vector3 midHip = (leftHip + rightHip) / 2;
  final Vector3 midShoulder = (leftShoulder + rightShoulder) / 2;
  final double torsoScale = _norm(midShoulder - midHip);
  if (!torsoScale.isFinite || torsoScale <= 1e-8) {
    return null;
  }
  final List<Vector3> normalized = <Vector3>[];
  for (final int index in required) {
    final Vector3? position = landmarks[index].position;
    if (position == null || !position.isFinite) {
      return null;
    }
    normalized.add((position - midHip) / torsoScale);
  }
  return normalized;
}

double _norm(Vector3 value) =>
    math.sqrt(value.x * value.x + value.y * value.y + value.z * value.z);
