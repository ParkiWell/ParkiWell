import 'dart:math' as math;

import 'models.dart';

const Map<String, int> landmarkIndex = <String, int>{
  'nose': 0,
  'left_shoulder': 11,
  'right_shoulder': 12,
  'left_elbow': 13,
  'right_elbow': 14,
  'left_wrist': 15,
  'right_wrist': 16,
  'left_hip': 23,
  'right_hip': 24,
  'left_knee': 25,
  'right_knee': 26,
  'left_ankle': 27,
  'right_ankle': 28,
  'left_foot_index': 31,
  'right_foot_index': 32,
};

double jointAngle(
  Vector3? first,
  Vector3? vertex,
  Vector3? last, {
  double epsilon = 1e-8,
}) {
  if (first == null ||
      vertex == null ||
      last == null ||
      !first.isFinite ||
      !vertex.isFinite ||
      !last.isFinite) {
    return double.nan;
  }
  final Vector3 firstRay = first - vertex;
  final Vector3 lastRay = last - vertex;
  final double firstNorm = _norm(firstRay);
  final double lastNorm = _norm(lastRay);
  final double denominator = firstNorm * lastNorm;
  if (!denominator.isFinite || denominator <= epsilon) {
    return double.nan;
  }
  final double cosine = _dot(firstRay, lastRay) / denominator;
  return math.acos(cosine.clamp(-1.0, 1.0)) * 180 / math.pi;
}

double _dot(Vector3 first, Vector3 second) =>
    first.x * second.x + first.y * second.y + first.z * second.z;

double _norm(Vector3 value) =>
    math.sqrt(value.x * value.x + value.y * value.y + value.z * value.z);
