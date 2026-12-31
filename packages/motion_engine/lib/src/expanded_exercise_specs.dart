part of 'exercise_specs.dart';

/// Turn of the shoulders against the hips in degrees.
final class _TorsoTurnFeature extends FeatureDefinition {
  const _TorsoTurnFeature({this.signed = false});

  /// Whether a turn toward the person's right is negative.
  final bool signed;

  double evaluate(List<PoseLandmark>? points) {
    final Vector3? hips = _horizontalAxis(points, 'hip');
    final Vector3? shoulders = _horizontalAxis(points, 'shoulder');
    if (hips == null || shoulders == null) return double.nan;
    final double turn = math.atan2(
          hips.x * shoulders.z - hips.z * shoulders.x,
          hips.x * shoulders.x + hips.z * shoulders.z,
        ) *
        180 /
        math.pi;
    return signed ? turn : turn.abs();
  }
}

/// Sideways lean of the trunk in degrees, positive toward the person's left.
final class _TorsoLeanFeature extends FeatureDefinition {
  const _TorsoLeanFeature();

  double evaluate(List<PoseLandmark>? points) {
    final Vector3? hips = _horizontalAxis(points, 'hip');
    final Vector3? low = _resolvePoint(midHipPoint, points, null);
    final Vector3? high = _resolvePoint(midShoulderPoint, points, null);
    if (hips == null || low == null || high == null) return double.nan;
    final double width = math.sqrt(hips.x * hips.x + hips.z * hips.z);
    if (width < 1e-5) return double.nan;
    final Vector3 trunk = high - low;
    final double right = (trunk.x * hips.x + trunk.z * hips.z) / width;
    return -math.atan2(right, -trunk.y) * 180 / math.pi;
  }
}

/// Tilt of a foot in degrees. It is below zero when the foot rests with the
/// lifted end lower than the other one, and only the change counts.
final class _AnkleLiftFeature extends FeatureDefinition {
  const _AnkleLiftFeature(this.side, {required this.toes});

  final String side;
  final bool toes;

  double evaluate(List<PoseLandmark>? points) {
    final Vector3? ankle = _resolvePoint('${side}_ankle', points, null);
    final Vector3? toe = _resolvePoint('${side}_foot_index', points, null);
    if (ankle == null || toe == null) return double.nan;
    final Vector3 foot = toe - ankle;
    final double length = math.sqrt(foot.x * foot.x + foot.z * foot.z);
    if (length < 1e-5) return double.nan;
    return math.atan2(toes ? -foot.y : foot.y, length) * 180 / math.pi;
  }
}

final class _BackwardThighFeature extends FeatureDefinition {
  const _BackwardThighFeature(this.side);

  final String side;
}

Vector3? _horizontalAxis(List<PoseLandmark>? points, String landmark) {
  final Vector3? left = _resolvePoint('left_$landmark', points, null);
  final Vector3? right = _resolvePoint('right_$landmark', points, null);
  if (left == null || right == null) return null;
  final Vector3 delta = right - left;
  return Vector3(delta.x, 0, delta.z);
}

final Map<String, ExerciseSpec> _expandedExercises = {
  'seated_knee_extension': _pairedAngle(
    id: 'seated_knee_extension',
    title: 'Seated knee extensions',
    instruction: 'Straighten one leg comfortably, lower it, then switch legs.',
    landmarks: const ['hip', 'knee', 'ankle'],
    alternating: true,
    minimumExcursionDeg: 18,
    amplitude: 'Straighten your leg a little more, if comfortable.',
  ),
  'seated_heel_raise': _seatedAnkleLift(
    id: 'seated_heel_raise',
    title: 'Seated heel raises',
    instruction: 'Keep your toes down. Lift both heels, then lower them.',
    amplitude: 'Lift your heels a little higher, if comfortable.',
  ),
  'seated_toe_lift': _seatedAnkleLift(
    id: 'seated_toe_lift',
    title: 'Seated toe lifts',
    instruction:
        'Keep your heels down. Lift the toes of both feet, then lower them.',
    toes: true,
    amplitude: 'Lift your toes a little higher, if comfortable.',
  ),
  'seated_upper_body_turn': ExerciseSpec(
    exerciseId: 'seated_upper_body_turn',
    displayName: 'Seated upper-body turns',
    instruction:
        'Turn your shoulders gently, come back to center, then try the other side.',
    posture: ExercisePosture.seated,
    features: const {
      'turn': _TorsoTurnFeature(),
      'turn_left': _TorsoTurnFeature(signed: true),
    },
    primarySignal: 'turn',
    directionSignal: 'turn_left',
    restIsLowest: false,
    laterality: ExerciseLaterality.none,
    requiredLandmarks: const [
      'left_shoulder',
      'right_shoulder',
      'left_hip',
      'right_hip',
    ],
    minimumExcursionDeg: 7,
    cues: const ExerciseCueTexts(
      amplitude: 'Turn a little farther, if comfortable.',
    ),
  ),
  'seated_chest_press': _pairedAngle(
    id: 'seated_chest_press',
    title: 'Seated chest presses',
    instruction:
        'Start with bent elbows. Reach both hands forward, then bring them back.',
    landmarks: const ['shoulder', 'elbow', 'wrist'],
    minimumExcursionDeg: 15,
    amplitude: 'Push your hands a little farther out, if comfortable.',
  ),
  'standing_back_leg_reach': ExerciseSpec(
    exerciseId: 'standing_back_leg_reach',
    displayName: 'Supported backward leg reaches',
    instruction:
        'Hold a stable support. Reach one leg slightly behind you, return, then switch.',
    posture: ExercisePosture.standing,
    features: const {
      'movement_l': _BackwardThighFeature('left'),
      'movement_r': _BackwardThighFeature('right'),
      'movement':
          PairFeatureDefinition(PairCombine.max, 'movement_l', 'movement_r'),
    },
    primarySignal: 'movement',
    laterality: ExerciseLaterality.alternating,
    sideFeatures: const ['movement_l', 'movement_r'],
    requiredLandmarks: const [
      'left_hip',
      'right_hip',
      'left_knee',
      'right_knee',
    ],
    minimumExcursionDeg: 8,
    restIsLowest: false,
    cues: const ExerciseCueTexts(
      amplitude: 'Reach your leg a little farther back, if comfortable.',
    ),
  ),
  'supported_shallow_knee_bend': _pairedAngle(
    id: 'supported_shallow_knee_bend',
    title: 'Supported shallow knee bends',
    instruction:
        'Hold a stable support. Bend both knees a little, then straighten.',
    landmarks: const ['hip', 'knee', 'ankle'],
    posture: ExercisePosture.standing,
    invert: true,
    minimumExcursionDeg: 13,
    amplitude: 'Bend your knees a little more, if comfortable.',
  ),
};

ExerciseSpec _seatedAnkleLift({
  required String id,
  required String title,
  required String instruction,
  required String amplitude,
  bool toes = false,
}) =>
    ExerciseSpec(
      exerciseId: id,
      displayName: title,
      instruction: instruction,
      posture: ExercisePosture.seated,
      features: {
        'movement_l': _AnkleLiftFeature('left', toes: toes),
        'movement_r': _AnkleLiftFeature('right', toes: toes),
        'movement': const PairFeatureDefinition(
            PairCombine.mean, 'movement_l', 'movement_r'),
      },
      primarySignal: 'movement',
      laterality: ExerciseLaterality.bilateralSync,
      sideFeatures: const ['movement_l', 'movement_r'],
      requiredLandmarks: const [
        'left_ankle',
        'right_ankle',
        'left_foot_index',
        'right_foot_index',
      ],
      minimumExcursionDeg: 8,
      restIsLowest: false,
      comparesTop: false,
      cues: ExerciseCueTexts(amplitude: amplitude),
    );

ExerciseSpec _pairedAngle({
  required String id,
  required String title,
  required String instruction,
  required List<String> landmarks,
  required double minimumExcursionDeg,
  required String amplitude,
  ExercisePosture posture = ExercisePosture.seated,
  bool alternating = false,
  bool invert = false,
}) {
  AngleFeatureDefinition angle(String side) => AngleFeatureDefinition(
        '${side}_${landmarks[0]}',
        '${side}_${landmarks[1]}',
        '${side}_${landmarks[2]}',
        invert: invert,
      );

  return ExerciseSpec(
    exerciseId: id,
    displayName: title,
    instruction: instruction,
    posture: posture,
    features: {
      'movement_l': angle('left'),
      'movement_r': angle('right'),
      'movement': PairFeatureDefinition(
        alternating ? PairCombine.max : PairCombine.mean,
        'movement_l',
        'movement_r',
      ),
    },
    primarySignal: 'movement',
    laterality: alternating
        ? ExerciseLaterality.alternating
        : ExerciseLaterality.bilateralSync,
    sideFeatures: const ['movement_l', 'movement_r'],
    requiredLandmarks: [
      for (final landmark in landmarks) ...[
        'left_$landmark',
        'right_$landmark'
      ],
    ],
    minimumExcursionDeg: minimumExcursionDeg,
    cues: ExerciseCueTexts(amplitude: amplitude),
  );
}
