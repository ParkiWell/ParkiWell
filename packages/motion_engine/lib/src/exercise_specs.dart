/// Declarative exercise specifications and per-frame feature computation.
///
/// Every exercise is data: angles over the 33-landmark topology, the sides they
/// belong to, and the smallest range that counts. The live coach and the report
/// read the same definitions.
library;

import 'dart:math' as math;

import 'features.dart';
import 'models.dart';

part 'expanded_exercise_specs.dart';
part 'directional_exercise_features.dart';

const String midHipPoint = 'mid_hip';
const String midShoulderPoint = 'mid_shoulder';
const String worldVerticalUpPoint = 'world_vertical_up';

enum ExerciseLaterality { bilateralSync, alternating, none }

enum ExercisePosture { seated, standing }

enum PairCombine { mean, max }

sealed class FeatureDefinition {
  const FeatureDefinition();
}

final class AngleFeatureDefinition extends FeatureDefinition {
  const AngleFeatureDefinition(
    this.first,
    this.vertex,
    this.last, {
    this.invert = false,
  });

  final String first;
  final String vertex;
  final String last;
  final bool invert;
}

final class PairFeatureDefinition extends FeatureDefinition {
  const PairFeatureDefinition(this.combine, this.firstInput, this.secondInput);

  final PairCombine combine;
  final String firstInput;
  final String secondInput;
}

final class ExerciseCueTexts {
  const ExerciseCueTexts({
    required this.amplitude,
    this.smoothness = 'Try one smooth, easy movement.',
    this.positive = 'Repetition counted.',
  });

  final String amplitude;
  final String smoothness;
  final String positive;
}

final class ExerciseSpec {
  ExerciseSpec({
    required this.exerciseId,
    required this.displayName,
    required this.instruction,
    required this.posture,
    required this.features,
    required this.primarySignal,
    required this.laterality,
    required this.requiredLandmarks,
    required this.minimumExcursionDeg,
    required this.cues,
    this.sideFeatures,
    this.directionSignal,
    this.restIsLowest = true,
    this.comparesTop = true,
  }) {
    if (!features.containsKey(primarySignal)) {
      throw ArgumentError('primary signal $primarySignal is not defined');
    }
    if (laterality == ExerciseLaterality.none) {
      if (sideFeatures != null) {
        throw ArgumentError('side features require a sided laterality');
      }
      if (!features.containsKey(directionSignal)) {
        throw ArgumentError('laterality none requires a direction signal');
      }
    } else if (sideFeatures == null || sideFeatures!.length != 2) {
      throw ArgumentError('laterality $laterality requires two side features');
    }
  }

  final String exerciseId;
  final String displayName;
  final String instruction;
  final ExercisePosture posture;
  final Map<String, FeatureDefinition> features;
  final String primarySignal;
  final ExerciseLaterality laterality;
  final List<String> requiredLandmarks;

  /// Smallest range that counts as a repetition, in degrees of the main angle.
  ///
  /// It stays above what the pose model reports for a person who keeps still,
  /// and does not depend on the range of the reference.
  final double minimumExcursionDeg;
  final ExerciseCueTexts cues;
  final List<String>? sideFeatures;

  /// The main angle with a sign, for exercises that go to one side and then to
  /// the other. Positive is toward the person's left.
  final String? directionSignal;

  /// Whether no part of the exercise is lower than its resting position. A foot
  /// or a thigh can also move the opposite way.
  final bool restIsLowest;

  /// Whether the farthest angle can be compared with the reference. The angle of
  /// a foot depends on the shoe, so only its change can.
  final bool comparesTop;
}

/// Evaluate every feature of [spec] for one frame.
///
/// A missing landmark gives NaN, and a pair is known only when both of its
/// sides are.
Map<String, double> computeFrameFeatures(
  List<PoseLandmark>? points,
  ExerciseSpec spec,
) {
  final Map<String, double> computed = <String, double>{};
  for (final MapEntry<String, FeatureDefinition> entry
      in spec.features.entries) {
    final FeatureDefinition definition = entry.value;
    switch (definition) {
      case AngleFeatureDefinition():
        final Vector3? vertex = _resolvePoint(definition.vertex, points, null);
        final double angle = jointAngle(
          _resolvePoint(definition.first, points, vertex),
          vertex,
          _resolvePoint(definition.last, points, vertex),
        );
        computed[entry.key] = definition.invert ? 180.0 - angle : angle;
      case PairFeatureDefinition():
        final double first = computed[definition.firstInput] ?? double.nan;
        final double second = computed[definition.secondInput] ?? double.nan;
        if (!first.isFinite || !second.isFinite) {
          computed[entry.key] = double.nan;
        } else if (definition.combine == PairCombine.mean) {
          computed[entry.key] = (first + second) / 2;
        } else {
          computed[entry.key] = first >= second ? first : second;
        }
      case _PlanarAngleFeature():
        computed[entry.key] = _planarAngle(points, definition);
      case _AnkleLiftFeature():
        computed[entry.key] = definition.evaluate(points);
      case _TorsoTurnFeature():
        computed[entry.key] = definition.evaluate(points);
      case _TorsoLeanFeature():
        computed[entry.key] = definition.evaluate(points);
      case _BackwardThighFeature(:final side):
        final Vector3? hip = _resolvePoint('${side}_hip', points, null);
        final Vector3? knee = _resolvePoint('${side}_knee', points, null);
        final Vector3? axis = _horizontalAxis(points, 'hip');
        if (hip == null || knee == null || axis == null) {
          computed[entry.key] = double.nan;
        } else {
          final double width = math.sqrt(axis.x * axis.x + axis.z * axis.z);
          final Vector3 thigh = knee - hip;
          // The configured view faces the camera. Orient the hip-normal
          // away from the lens so forward movements cannot count as reaches.
          final double depth = (thigh.z * axis.x - thigh.x * axis.z) *
              (axis.x < 0 ? -1 : 1) /
              width;
          computed[entry.key] = width < 1e-5 || thigh.y <= 0
              ? double.nan
              : math.atan2(depth, thigh.y) * 180 / math.pi;
        }
    }
  }
  return computed;
}

Vector3? _resolvePoint(
  String name,
  List<PoseLandmark>? points,
  Vector3? vertex,
) {
  if (points == null || points.length != 33) {
    return null;
  }
  switch (name) {
    case midHipPoint:
      final Vector3? left = points[landmarkIndex['left_hip']!].position;
      final Vector3? right = points[landmarkIndex['right_hip']!].position;
      if (left == null || right == null) {
        return null;
      }
      return (left + right) / 2;
    case midShoulderPoint:
      final Vector3? left = points[landmarkIndex['left_shoulder']!].position;
      final Vector3? right = points[landmarkIndex['right_shoulder']!].position;
      if (left == null || right == null) {
        return null;
      }
      return (left + right) / 2;
    case worldVerticalUpPoint:
      if (vertex == null) {
        return null;
      }
      return vertex + const Vector3(0, -1, 0);
    default:
      return points[landmarkIndex[name]!].position;
  }
}

Map<String, FeatureDefinition> _armFeatures(_MovementPlane plane) =>
    <String, FeatureDefinition>{
      'arm_elevation_l': _PlanarAngleFeature(
        'left_hip',
        'left_shoulder',
        'left_wrist',
        axisLandmark: 'shoulder',
        plane: plane,
      ),
      'arm_elevation_r': _PlanarAngleFeature(
        'right_hip',
        'right_shoulder',
        'right_wrist',
        axisLandmark: 'shoulder',
        plane: plane,
      ),
      'arm_elevation_mean': const PairFeatureDefinition(
        PairCombine.mean,
        'arm_elevation_l',
        'arm_elevation_r',
      ),
      'elbow_angle_l': const AngleFeatureDefinition(
        'left_shoulder',
        'left_elbow',
        'left_wrist',
      ),
      'elbow_angle_r': const AngleFeatureDefinition(
        'right_shoulder',
        'right_elbow',
        'right_wrist',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    };

final Map<String, ExerciseSpec> exerciseRegistry = <String, ExerciseSpec>{
  'seated_bilateral_lateral_arm_raise': ExerciseSpec(
    exerciseId: 'seated_bilateral_lateral_arm_raise',
    displayName: 'Seated bilateral lateral arm raise',
    instruction:
        'Sitting tall, raise both arms out to the sides, then lower them '
        'slowly.',
    posture: ExercisePosture.seated,
    features: _armFeatures(_MovementPlane.frontal),
    primarySignal: 'arm_elevation_mean',
    laterality: ExerciseLaterality.bilateralSync,
    sideFeatures: const <String>['arm_elevation_l', 'arm_elevation_r'],
    requiredLandmarks: const <String>[
      'left_shoulder',
      'right_shoulder',
      'left_wrist',
      'right_wrist',
      'left_hip',
      'right_hip',
    ],
    minimumExcursionDeg: 10,
    cues: const ExerciseCueTexts(
      amplitude: 'Raise your arms a little higher, if comfortable.',
    ),
  ),
  'seated_bilateral_forward_reach': ExerciseSpec(
    exerciseId: 'seated_bilateral_forward_reach',
    displayName: 'Seated bilateral forward reach',
    instruction:
        'Sitting tall, reach both arms forward and up, then bring them back '
        'down.',
    posture: ExercisePosture.seated,
    features: _armFeatures(_MovementPlane.sagittal),
    primarySignal: 'arm_elevation_mean',
    laterality: ExerciseLaterality.bilateralSync,
    sideFeatures: const <String>['arm_elevation_l', 'arm_elevation_r'],
    requiredLandmarks: const <String>[
      'left_shoulder',
      'right_shoulder',
      'left_wrist',
      'right_wrist',
      'left_hip',
      'right_hip',
    ],
    minimumExcursionDeg: 12,
    cues: const ExerciseCueTexts(
      amplitude: 'Reach a little farther, if comfortable.',
    ),
  ),
  'seated_bilateral_elbow_flexion': ExerciseSpec(
    exerciseId: 'seated_bilateral_elbow_flexion',
    displayName: 'Seated bilateral elbow bends',
    instruction:
        'With arms at your sides, bend both elbows to bring your hands up, '
        'then lower.',
    posture: ExercisePosture.seated,
    features: <String, FeatureDefinition>{
      'elbow_flexion_l': const AngleFeatureDefinition(
        'left_shoulder',
        'left_elbow',
        'left_wrist',
        invert: true,
      ),
      'elbow_flexion_r': const AngleFeatureDefinition(
        'right_shoulder',
        'right_elbow',
        'right_wrist',
        invert: true,
      ),
      'elbow_flexion_mean': const PairFeatureDefinition(
        PairCombine.mean,
        'elbow_flexion_l',
        'elbow_flexion_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'elbow_flexion_mean',
    laterality: ExerciseLaterality.bilateralSync,
    sideFeatures: const <String>['elbow_flexion_l', 'elbow_flexion_r'],
    requiredLandmarks: const <String>[
      'left_shoulder',
      'right_shoulder',
      'left_elbow',
      'right_elbow',
      'left_wrist',
      'right_wrist',
    ],
    minimumExcursionDeg: 12,
    cues: const ExerciseCueTexts(
      amplitude: 'Bring your hands a little higher, if comfortable.',
    ),
  ),
  'seated_alternating_march': ExerciseSpec(
    exerciseId: 'seated_alternating_march',
    displayName: 'Seated alternating march',
    instruction:
        'Sitting tall, lift one knee at a time as if marching, alternating '
        'sides.',
    posture: ExercisePosture.seated,
    features: <String, FeatureDefinition>{
      'hip_flexion_l': const _PlanarAngleFeature(
        'left_shoulder',
        'left_hip',
        'left_knee',
        axisLandmark: 'hip',
        plane: _MovementPlane.sagittal,
        invert: true,
      ),
      'hip_flexion_r': const _PlanarAngleFeature(
        'right_shoulder',
        'right_hip',
        'right_knee',
        axisLandmark: 'hip',
        plane: _MovementPlane.sagittal,
        invert: true,
      ),
      'hip_flexion_peak': const PairFeatureDefinition(
        PairCombine.max,
        'hip_flexion_l',
        'hip_flexion_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'hip_flexion_peak',
    laterality: ExerciseLaterality.alternating,
    sideFeatures: const <String>['hip_flexion_l', 'hip_flexion_r'],
    requiredLandmarks: const <String>[
      'left_shoulder',
      'right_shoulder',
      'left_hip',
      'right_hip',
      'left_knee',
      'right_knee',
    ],
    minimumExcursionDeg: 14,
    cues: const ExerciseCueTexts(
      amplitude: 'Lift your knees a little higher, if comfortable.',
    ),
  ),
  'sit_to_stand': ExerciseSpec(
    exerciseId: 'sit_to_stand',
    displayName: 'Sit to stand',
    instruction:
        'From sitting, stand up fully, then lower yourself back down with '
        'control.',
    posture: ExercisePosture.standing,
    features: <String, FeatureDefinition>{
      'knee_extension_l': const AngleFeatureDefinition(
        'left_hip',
        'left_knee',
        'left_ankle',
      ),
      'knee_extension_r': const AngleFeatureDefinition(
        'right_hip',
        'right_knee',
        'right_ankle',
      ),
      'knee_extension_mean': const PairFeatureDefinition(
        PairCombine.mean,
        'knee_extension_l',
        'knee_extension_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'knee_extension_mean',
    laterality: ExerciseLaterality.bilateralSync,
    sideFeatures: const <String>['knee_extension_l', 'knee_extension_r'],
    requiredLandmarks: const <String>[
      'left_hip',
      'right_hip',
      'left_knee',
      'right_knee',
      'left_ankle',
      'right_ankle',
    ],
    minimumExcursionDeg: 17,
    cues: const ExerciseCueTexts(
      amplitude: 'Stand up a little taller, if comfortable.',
    ),
  ),
  'seated_lateral_trunk_lean': ExerciseSpec(
    exerciseId: 'seated_lateral_trunk_lean',
    displayName: 'Seated side lean',
    instruction:
        'Sitting tall, lean gently to one side, return upright, then lean to '
        'the other.',
    posture: ExercisePosture.seated,
    features: <String, FeatureDefinition>{
      'trunk_lean': const _PlanarAngleFeature(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
        axisLandmark: 'hip',
        plane: _MovementPlane.frontal,
      ),
      'lean_left': const _TorsoLeanFeature(),
    },
    primarySignal: 'trunk_lean',
    directionSignal: 'lean_left',
    laterality: ExerciseLaterality.none,
    requiredLandmarks: const <String>[
      'left_shoulder',
      'right_shoulder',
      'left_hip',
      'right_hip',
    ],
    minimumExcursionDeg: 5,
    restIsLowest: false,
    cues: const ExerciseCueTexts(
      amplitude: 'Lean a little farther, if comfortable.',
    ),
  ),
  'standing_hip_flexion': ExerciseSpec(
    exerciseId: 'standing_hip_flexion',
    displayName: 'Standing knee raise',
    instruction:
        'Holding a stable chair, lift one knee toward hip height, lower it, '
        'then lift the other.',
    posture: ExercisePosture.standing,
    features: <String, FeatureDefinition>{
      'hip_flexion_l': const _PlanarAngleFeature(
        'left_shoulder',
        'left_hip',
        'left_knee',
        axisLandmark: 'hip',
        plane: _MovementPlane.sagittal,
        invert: true,
      ),
      'hip_flexion_r': const _PlanarAngleFeature(
        'right_shoulder',
        'right_hip',
        'right_knee',
        axisLandmark: 'hip',
        plane: _MovementPlane.sagittal,
        invert: true,
      ),
      'hip_flexion_peak': const PairFeatureDefinition(
        PairCombine.max,
        'hip_flexion_l',
        'hip_flexion_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'hip_flexion_peak',
    laterality: ExerciseLaterality.alternating,
    sideFeatures: const <String>['hip_flexion_l', 'hip_flexion_r'],
    requiredLandmarks: const <String>[
      'left_shoulder',
      'right_shoulder',
      'left_hip',
      'right_hip',
      'left_knee',
      'right_knee',
    ],
    minimumExcursionDeg: 14,
    cues: const ExerciseCueTexts(
      amplitude: 'Lift your knee a little higher, if comfortable.',
    ),
  ),
  'standing_knee_flexion': ExerciseSpec(
    exerciseId: 'standing_knee_flexion',
    displayName: 'Standing leg curl',
    instruction:
        'Holding a stable chair, bend one knee to bring your heel toward '
        'your seat, lower it, then switch legs.',
    posture: ExercisePosture.standing,
    features: <String, FeatureDefinition>{
      'knee_flexion_l': const AngleFeatureDefinition(
        'left_hip',
        'left_knee',
        'left_ankle',
        invert: true,
      ),
      'knee_flexion_r': const AngleFeatureDefinition(
        'right_hip',
        'right_knee',
        'right_ankle',
        invert: true,
      ),
      'knee_flexion_peak': const PairFeatureDefinition(
        PairCombine.max,
        'knee_flexion_l',
        'knee_flexion_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'knee_flexion_peak',
    laterality: ExerciseLaterality.alternating,
    sideFeatures: const <String>['knee_flexion_l', 'knee_flexion_r'],
    requiredLandmarks: const <String>[
      'left_hip',
      'right_hip',
      'left_knee',
      'right_knee',
      'left_ankle',
      'right_ankle',
    ],
    minimumExcursionDeg: 14,
    cues: const ExerciseCueTexts(
      amplitude: 'Bring your heel a little higher, if comfortable.',
    ),
  ),
  'standing_side_leg_raise': ExerciseSpec(
    exerciseId: 'standing_side_leg_raise',
    displayName: 'Standing side leg raise',
    instruction:
        'Holding a stable chair, lift one leg out to the side with the knee '
        'straight, lower it, then switch legs.',
    posture: ExercisePosture.standing,
    features: <String, FeatureDefinition>{
      'hip_abduction_l': const _PlanarAngleFeature(
        worldVerticalUpPoint,
        'left_hip',
        'left_ankle',
        axisLandmark: 'hip',
        plane: _MovementPlane.frontal,
        invert: true,
      ),
      'hip_abduction_r': const _PlanarAngleFeature(
        worldVerticalUpPoint,
        'right_hip',
        'right_ankle',
        axisLandmark: 'hip',
        plane: _MovementPlane.frontal,
        invert: true,
      ),
      'hip_abduction_peak': const PairFeatureDefinition(
        PairCombine.max,
        'hip_abduction_l',
        'hip_abduction_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'hip_abduction_peak',
    laterality: ExerciseLaterality.alternating,
    sideFeatures: const <String>['hip_abduction_l', 'hip_abduction_r'],
    requiredLandmarks: const <String>[
      'left_hip',
      'right_hip',
      'left_knee',
      'right_knee',
      'left_ankle',
      'right_ankle',
    ],
    minimumExcursionDeg: 6,
    cues: const ExerciseCueTexts(
      amplitude: 'Lift your leg a little farther out, if comfortable.',
    ),
  ),
  'standing_heel_raise': ExerciseSpec(
    exerciseId: 'standing_heel_raise',
    displayName: 'Standing heel raises',
    instruction:
        'Holding a stable chair, rise slowly onto the balls of both feet, '
        'then lower your heels with control.',
    posture: ExercisePosture.standing,
    features: <String, FeatureDefinition>{
      'plantar_flexion_l': const AngleFeatureDefinition(
        'left_knee',
        'left_ankle',
        'left_foot_index',
      ),
      'plantar_flexion_r': const AngleFeatureDefinition(
        'right_knee',
        'right_ankle',
        'right_foot_index',
      ),
      'plantar_flexion_mean': const PairFeatureDefinition(
        PairCombine.mean,
        'plantar_flexion_l',
        'plantar_flexion_r',
      ),
      'trunk_lean': const AngleFeatureDefinition(
        worldVerticalUpPoint,
        midHipPoint,
        midShoulderPoint,
      ),
    },
    primarySignal: 'plantar_flexion_mean',
    laterality: ExerciseLaterality.bilateralSync,
    sideFeatures: const <String>['plantar_flexion_l', 'plantar_flexion_r'],
    requiredLandmarks: const <String>[
      'left_knee',
      'right_knee',
      'left_ankle',
      'right_ankle',
      'left_foot_index',
      'right_foot_index',
    ],
    minimumExcursionDeg: 6,
    restIsLowest: false,
    comparesTop: false,
    cues: const ExerciseCueTexts(
      amplitude: 'Rise a little higher on your toes, if comfortable.',
    ),
  ),
  ..._expandedExercises,
};

ExerciseSpec exerciseSpecById(String exerciseId) {
  final ExerciseSpec? spec = exerciseRegistry[exerciseId];
  if (spec == null) {
    throw ArgumentError('unknown exercise: $exerciseId');
  }
  return spec;
}
