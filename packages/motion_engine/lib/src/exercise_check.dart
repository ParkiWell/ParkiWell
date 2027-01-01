/// Checks whether a completed movement was the coached exercise.
library;

import 'dart:math' as math;

import 'exercise_specs.dart';
import 'features.dart';
import 'filtering.dart';
import 'models.dart';
import 'motion_sample.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'reference_patterns.dart';

/// Rise of the hips in the picture from which a person has left the seat, as a
/// share of the trunk length. In recordings, the first 40% of standing up
/// raises them by 12 to 18%, and a movement of the arms or legs by up to 8%.
const double _leftSeatRise = 0.10;

/// Rise and fall of the shoulders that no other exercise causes. The person
/// stood up or sat down in between.
const double _stoodUpRise = 0.25;
const double _satDownFall = 0.5;

/// Compare the [samples] of one movement with the exercise of [spec].
///
/// [rangeShare] is the range of the movement as a share of the reference. A
/// small movement gives less evidence, so it needs less similarity.
PatternVerdict checkExercise(
  ExerciseSpec spec,
  List<MotionSample> samples, {
  required double rangeShare,
}) {
  final List<double> levels = <double>[
    for (final MotionSample sample in samples) sample.angle(spec.primarySignal),
  ];
  final PatternVerdict verdict = _classify(
    MovementPattern.observe(
      <PoseFrame>[for (final MotionSample sample in samples) sample.frame],
      levels,
    ),
    spec.exerciseId,
    frames: <PoseFrame>[
      for (final MotionSample sample in samples) sample.frame
    ],
    idleSide: _idleSide(spec, samples),
    // A hand or foot that was out of view leaves as little evidence as a small
    // movement.
    rangeShare: isPoorlySeen(samples)
        ? math.min(rangeShare, _leastEvidenceShare)
        : rangeShare,
  );
  final ({double shoulders, double hips})? rise = _riseOf(samples, levels);
  if (rise == null) return verdict;
  final bool contradicts = spec.exerciseId == 'sit_to_stand'
      ? rise.hips < _leftSeatRise
      : rise.shoulders > _stoodUpRise || rise.shoulders < -_satDownFall;
  return contradicts ? verdict.asDifferent : verdict;
}

/// The side that stayed still in an exercise that moves both together.
String? _idleSide(ExerciseSpec spec, List<MotionSample> samples) {
  if (spec.laterality != ExerciseLaterality.bilateralSync) return null;
  final List<double> ranges = <double>[
    for (final String name in spec.sideFeatures!)
      rangeOf(<double>[
        for (final MotionSample sample in samples) sample.angle(name),
      ]),
  ];
  if (ranges[0] < idleSideRatio * ranges[1]) return 'left';
  return ranges[1] < idleSideRatio * ranges[0] ? 'right' : null;
}

/// Difference between the largest and the smallest finite value, or 0.
double rangeOf(Iterable<double> values) {
  double low = double.infinity;
  double high = double.negativeInfinity;
  for (final double value in values) {
    if (!value.isFinite) continue;
    low = math.min(low, value);
    high = math.max(high, value);
  }
  return high < low ? 0 : high - low;
}

/// How far the trunk rose in the picture between rest and the top, as shares of
/// its length. Null when its position is not known.
///
/// World landmarks are centered on the hips, so they cannot show this.
({double shoulders, double hips})? _riseOf(
  List<MotionSample> samples,
  List<double> levels,
) {
  final double range = rangeOf(levels);
  if (range <= 0) return null;
  final double low =
      levels.where((double level) => level.isFinite).reduce(math.min);
  final List<TrunkInPicture> rest = <TrunkInPicture>[];
  final List<TrunkInPicture> top = <TrunkInPicture>[];
  for (int index = 0; index < samples.length; index += 1) {
    final TrunkInPicture? trunk = samples[index].frame.trunkInPicture;
    if (trunk == null) continue;
    if (levels[index] <= low + 0.2 * range) rest.add(trunk);
    if (levels[index] >= low + 0.85 * range) top.add(trunk);
  }
  if (rest.isEmpty || top.isEmpty) return null;
  double mean(List<TrunkInPicture> trunks, double Function(TrunkInPicture) y) =>
      trunks.map(y).reduce((double a, double b) => a + b) / trunks.length;
  double shoulderY(TrunkInPicture trunk) => trunk.shoulderY;
  double hipY(TrunkInPicture trunk) => trunk.hipY;
  final double length = mean(rest, hipY) - mean(rest, shoulderY);
  return length <= 0
      ? null
      : (
          shoulders: (mean(rest, shoulderY) - mean(top, shoulderY)) / length,
          hips: (mean(rest, hipY) - mean(top, hipY)) / length,
        );
}

/// Exercises led by the legs, and whether they start in standing.
const Map<String, bool> _legExerciseStartsStanding = <String, bool>{
  'seated_alternating_march': false,
  'seated_knee_extension': false,
  'seated_heel_raise': false,
  'seated_toe_lift': false,
  'sit_to_stand': false,
  'standing_hip_flexion': true,
  'standing_knee_flexion': true,
  'standing_side_leg_raise': true,
  'standing_heel_raise': true,
  'standing_back_leg_reach': true,
  'supported_shallow_knee_bend': true,
};

/// Angle of the steeper thigh from straight down that separates standing from
/// sitting. The trunk is left out, because people with a stooped posture stand
/// with bent hips.
const double _standingThighDeg = 33;

bool _startsInWrongPosture(MovementPattern observed, String exerciseId) {
  final bool? standing = _legExerciseStartsStanding[exerciseId];
  final double? left = observed.restFromDownDeg(leftThighSegment);
  final double? right = observed.restFromDownDeg(rightThighSegment);
  // A rise can come into view when it is already under way, so its first pose
  // does not show whether the person sat.
  if (standing == null ||
      exerciseId == 'sit_to_stand' ||
      left == null ||
      right == null) {
    return false;
  }
  return (math.min(left, right) < _standingThighDeg) != standing;
}

/// Similarity from which a repetition is reported as the coached exercise.
const double matchThreshold = 0.72;

/// Similarity below which a movement of the full range counts as a different
/// one.
///
/// The limits follow how well real footage separates each exercise. Seated
/// arm exercises and sit-to-stands score at least 0.76 against a reference
/// from another body. Standing leg movements drop to 0.65 when the support
/// chair hides part of a leg.
const Map<String, double> _largeThresholds = <String, double>{
  'seated_bilateral_lateral_arm_raise': 0.70,
  'seated_bilateral_forward_reach': 0.70,
  'seated_bilateral_elbow_flexion': 0.70,
  'sit_to_stand': 0.70,
  'standing_hip_flexion': 0.55,
  'standing_side_leg_raise': 0.55,
};

/// The same limit for the smallest movements that count. The first part of a
/// movement looks different from the whole, and noise is a larger share of it.
/// Recordings replayed at 15 to 40% of their range score at least this much.
const Map<String, double> _smallThresholds = <String, double>{
  'seated_bilateral_lateral_arm_raise': 0.40,
  'seated_bilateral_forward_reach': 0.40,
  'seated_bilateral_elbow_flexion': 0.33,
  'sit_to_stand': 0.45,
  'standing_hip_flexion': 0.40,
  'standing_knee_flexion': 0.33,
};

/// Limit for references that come from an idealized body. No footage has
/// verified them, so the evidence against a movement has to be stronger.
const double _draftThreshold = 0.45;

/// Share of the reference range from which a movement gives full evidence, and
/// share at which it gives none beyond its smallest limit.
const double _fullEvidenceShare = 0.7;
const double _leastEvidenceShare = 0.25;

/// Lead another exercise needs before the movement counts as that exercise.
const double _measuredMargin = 0.06;
const double _draftMargin = 0.20;
const double _smallMovementMargin = 0.20;

/// A reach begins with a bend of the elbows, so the camera cannot tell a small
/// reach from a small elbow bend.
const Set<String> _alikeWhenSmall = <String>{
  'seated_bilateral_forward_reach',
  'seated_bilateral_elbow_flexion',
};

/// Similarity of the whole body to an exercise of another body part that rules
/// out the coached one. Estimated legs follow the arms a little when they are
/// poorly seen, so the compared part alone cannot rule it out.
const double _elsewhereThreshold = 0.80;

/// Exercises that move only the feet. Their pose change is comparable to
/// landmark noise, so similarity cannot rule them out. A thigh or a knee that
/// moves clearly still can.
const Set<String> _footExercises = <String>{
  'seated_heel_raise',
  'seated_toe_lift',
  'standing_heel_raise',
};

bool _movesLegs(MovementPattern observed) =>
    math.max(
          observed.turnDeg(leftThighSegment) ?? 0,
          observed.turnDeg(rightThighSegment) ?? 0,
        ) >
        20 ||
    math.max(
          (observed.kneeBendChange('left') ?? 0).abs(),
          (observed.kneeBendChange('right') ?? 0).abs(),
        ) >
        25;

/// Whether [segment] belongs to the part of the body that [exerciseId] moves.
///
/// The other part is free. People reach forward to stand up, and move their
/// feet while they raise their arms.
bool _belongs(String exerciseId, int segment) =>
    _legExerciseStartsStanding.containsKey(exerciseId) ==
    segment >= leftThighSegment;

/// Whether two exercises move the same part of the body.
bool _movesSamePart(String exerciseId, String other) {
  double inside = 0;
  double total = 0;
  for (final MovementPattern reference in _references[other]!) {
    for (int segment = 0; segment < segmentCount; segment += 1) {
      final double energy = reference.energyOf(segment);
      total += energy;
      if (_belongs(exerciseId, segment)) inside += energy;
    }
  }
  return inside > 0.5 * total;
}

final Map<String, List<MovementPattern>> _references =
    <String, List<MovementPattern>>{
  for (final MapEntry<String, List<String>> entry
      in referencePatternTable.entries)
    entry.key: <MovementPattern>[
      for (final String row in entry.value) ...<MovementPattern>[
        MovementPattern.fromTable(row),
        MovementPattern.fromTable(row).mirrored,
      ],
    ],
};

double? _similarityTo(
  String exerciseId,
  MovementPattern observed, [
  bool Function(int segment)? compare,
]) {
  double? best;
  for (final MovementPattern reference in _references[exerciseId]!) {
    final double? similarity =
        patternSimilarity(observed, reference, compare: compare);
    if (similarity != null && similarity > (best ?? -1)) best = similarity;
  }
  return best;
}

/// The most similar exercise other than [exerciseId] that moves the same part
/// of the body, or another part.
(String, double)? _nearest(
  String exerciseId,
  MovementPattern observed, {
  required bool samePart,
  bool Function(int segment)? compare,
}) {
  (String, double)? nearest;
  for (final String other in _references.keys) {
    if (other == exerciseId || _movesSamePart(exerciseId, other) != samePart) {
      continue;
    }
    final double? similarity = _similarityTo(other, observed, compare);
    if (similarity != null && similarity > (nearest?.$2 ?? -1)) {
      nearest = (other, similarity);
    }
  }
  return nearest;
}

/// Compare one movement with [exerciseId] and with every other exercise.
///
/// When [idleSide] names a side that stayed still in a two-sided exercise,
/// only the moving side is compared. The caller reports the idle side.
PatternVerdict _classify(
  MovementPattern? observed,
  String exerciseId, {
  required List<PoseFrame> frames,
  required String? idleSide,
  required double rangeShare,
}) {
  if (observed == null) return PatternVerdict.unseen;
  final bool isMisplaced = _startsInWrongPosture(observed, exerciseId) ||
      _raisesInWrongDirection(exerciseId, observed);
  bool compare(int segment) =>
      _belongs(exerciseId, segment) &&
      (idleSide == null ||
          segment < 2 ||
          segment.isEven != (idleSide == 'left'));
  final double? similarity = _similarityTo(exerciseId, observed, compare);
  if (similarity == null) {
    return isMisplaced
        ? PatternVerdict.unseen.asDifferent
        : PatternVerdict.unseen;
  }
  final (String, double)? alike =
      _nearest(exerciseId, observed, samePart: true, compare: compare);
  final (String, double)? elsewhere =
      _nearest(exerciseId, observed, samePart: false);
  final bool isElsewhere = (elsewhere?.$2 ?? 0) >= _elsewhereThreshold;
  final (String, double)? nearest = isElsewhere ? elsewhere : alike;
  final bool isDifferent = isElsewhere ||
      (_footExercises.contains(exerciseId)
          ? _movesLegs(observed)
          : _looksDifferent(
                  exerciseId, observed, similarity, alike, rangeShare) ||
              isMisplaced ||
              (exerciseId == 'seated_bilateral_elbow_flexion' &&
                  _shoulderOutworksElbow(frames, idleSide)));
  return PatternVerdict(
    match: isDifferent
        ? ExerciseMatch.different
        : similarity >= matchThreshold
            ? ExerciseMatch.match
            : ExerciseMatch.unsure,
    similarity: similarity,
    nearestExerciseId: nearest?.$1,
    nearestSimilarity: nearest?.$2,
  );
}

/// Whether the movement is too unlike [exerciseId], or clearly closer to
/// [alike].
bool _looksDifferent(
  String exerciseId,
  MovementPattern observed,
  double similarity,
  (String, double)? alike,
  double rangeShare,
) {
  final double evidence = ((rangeShare - _leastEvidenceShare) /
          (_fullEvidenceShare - _leastEvidenceShare))
      .clamp(0.0, 1.0);
  final double large = _largeThresholds[exerciseId] ?? _draftThreshold;
  final double small = _smallThresholds[exerciseId] ?? large;
  if (_isRaiseWithBentElbows(exerciseId, observed)) return false;
  if (similarity < small + evidence * (large - small)) return true;
  if (alike == null ||
      similarity >= 0.85 ||
      (evidence < 1 &&
          _alikeWhenSmall.containsAll(<String>{exerciseId, alike.$1}))) {
    return false;
  }
  final double margin = (measuredPatternIds.contains(exerciseId)
          ? _measuredMargin
          : _draftMargin) +
      (1 - evidence) * _smallMovementMargin;
  return alike.$2 - similarity >= margin;
}

/// Whether the arms rose to the side in a forward reach, or forward in a side
/// raise. At the top, the two differ by more than 0.4 in every reference.
bool _raisesInWrongDirection(String exerciseId, MovementPattern observed) {
  final bool? forward = switch (exerciseId) {
    'seated_bilateral_forward_reach' => true,
    'seated_bilateral_lateral_arm_raise' => false,
    _ => null,
  };
  if (forward == null) return false;
  double lead = 0;
  int visible = 0;
  for (final int arm in const <int>[2, 3]) {
    if (observed.peak[arm] case final Vector3 direction) {
      lead += direction.z - direction.x.abs();
      visible += 1;
    }
  }
  return visible > 0 && (forward ? -lead : lead) / visible > 0.15;
}

/// Whether the upper arms follow [exerciseId] while the elbows keep an
/// unusual but constant bend. That is the coached exercise with a form
/// difference.
bool _isRaiseWithBentElbows(String exerciseId, MovementPattern observed) {
  if (exerciseId != 'seated_bilateral_lateral_arm_raise' &&
      exerciseId != 'seated_bilateral_forward_reach') {
    return false;
  }
  final double? upperArms = _similarityTo(
    exerciseId,
    observed,
    (int segment) => segment >= 1 && segment <= 3,
  );
  return (upperArms ?? 0) >= 0.9 &&
      observed.elbowChange < 0.35 * observed.shoulderChange;
}

/// Whether the upper arms travel further than the elbows bend. An arm that
/// stayed still is left out.
///
/// Reaching forward bends the elbows along the way, so its pose change
/// resembles a small elbow bend. The two differ in which joint does most of
/// the work. In recordings, the upper arm travels at least 1.2 times as far as
/// the elbow in a reach, and a single arm up to 1.07 times as far in a bend.
bool _shoulderOutworksElbow(List<PoseFrame> frames, String? idleSide) {
  double travel(String first, String vertex, String last) {
    double total = 0;
    for (final String side in const <String>['left', 'right']) {
      if (side == idleSide) continue;
      final List<double> angles = <double>[
        for (final PoseFrame frame in frames)
          if (frame.landmarks case final List<PoseLandmark> points)
            jointAngle(
              visiblePosition(points, '${side}_$first'),
              visiblePosition(points, '${side}_$vertex'),
              visiblePosition(points, '${side}_$last'),
            ),
      ].where((double angle) => angle.isFinite).toList();
      if (angles.length < 3) return double.nan;
      total += percentile(angles, 95) - percentile(angles, 5);
    }
    return total;
  }

  final double shoulder = travel('hip', 'shoulder', 'elbow');
  final double elbow = travel('shoulder', 'elbow', 'wrist');
  return shoulder.isFinite && elbow.isFinite && shoulder > 1.1 * elbow;
}
