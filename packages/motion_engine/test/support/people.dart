/// Synthetic people who perform an exercise in front of the camera.
///
/// Every pose lies on the way of the analytic reference body, so a smaller
/// movement is the first part of the real one. The landmarks move like those
/// of the shipped pose model on real pictures of a person who keeps still.
/// These people show how the counting rules behave. They do not show how
/// accurate the app is for real people.
library;

import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';

import 'motion_fixtures.dart';

const String march = 'seated_alternating_march';
const String toeLift = 'seated_toe_lift';
const String kneeBend = 'supported_shallow_knee_bend';

/// The exercises that the coach offers with the camera.
const List<String> measuredExercises = <String>[
  armRaise,
  forwardReach,
  elbowBend,
  'seated_chest_press',
  'seated_lateral_trunk_lean',
  'seated_upper_body_turn',
  'seated_knee_extension',
  'seated_heel_raise',
  toeLift,
  'sit_to_stand',
  'standing_hip_flexion',
  'standing_knee_flexion',
  'standing_back_leg_reach',
  kneeBend,
];

/// How one person performs an exercise.
final class Person {
  const Person({
    this.repetitions = 5,
    this.range = 1,
    this.rightShare = 1,
    this.pace = 1,
    this.holdS = 0,
    this.restS = 1.5,
    this.waitS = 1.5,
    this.restsAt = 0,
    this.tremorDeg = 0,
    this.tremorHz = 5,
    this.noise = 1,
    this.hiddenShare = 0,
    this.hiddenMs = 500,
    this.shakeDeg = 0,
    this.framesPerSecond = 20,
    this.isStepwise = false,
    this.seed = 1,
  });

  final int repetitions;

  /// Share of the reference range that this person reaches.
  final double range;

  /// Range of the right side as a share of [range].
  final double rightShare;

  /// Duration of a repetition as a multiple of the reference.
  final double pace;

  /// Pause at the top.
  final double holdS;
  final double restS;

  /// Rest before the first repetition.
  final double waitS;

  /// Height of the rest after the first repetition, as a share of [range].
  final double restsAt;

  /// Half of the peak-to-peak size of a tremor in the main angle.
  final double tremorDeg;
  final double tremorHz;

  /// Scale of the landmark noise of the model.
  final double noise;

  /// Share of the time without a person in the picture, in pieces of
  /// [hiddenMs].
  final double hiddenShare;
  final int hiddenMs;

  /// Rocking of the phone, in degrees.
  final double shakeDeg;
  final double framesPerSecond;

  /// Stops several times on the way, as in a movement with rigidity.
  final bool isStepwise;
  final int seed;

  Person withSeed(int seed) => Person(
        repetitions: repetitions,
        range: range,
        rightShare: rightShare,
        pace: pace,
        holdS: holdS,
        restS: restS,
        waitS: waitS,
        restsAt: restsAt,
        tremorDeg: tremorDeg,
        tremorHz: tremorHz,
        noise: noise,
        hiddenShare: hiddenShare,
        hiddenMs: hiddenMs,
        shakeDeg: shakeDeg,
        framesPerSecond: framesPerSecond,
        isStepwise: isStepwise,
        seed: seed,
      );
}

/// Seconds of one repetition of the reference.
double referenceSeconds(String exerciseId) =>
    (((templateFor(exerciseId)['rep']! as Map<String, Object?>)['tempo_s']!
            as Map<String, Object?>)['median']! as num)
        .toDouble();

/// The frames that the camera sees of [person].
List<PoseFrame> perform(String exerciseId, Person person) {
  final double halfS = person.pace * referenceSeconds(exerciseId) / 2;
  final double everyS = 2 * halfS + person.holdS + person.restS;
  double height(double s) {
    final double t = s - person.waitS;
    if (t < 0) return 0;
    final int repetition = math.min(t ~/ everyS, person.repetitions - 1);
    final double inside = t - repetition * everyS;
    final double from = repetition == 0 ? 0 : person.restsAt;
    if (inside < halfS) {
      return from + (1 - from) * _ease(inside / halfS, person.isStepwise);
    }
    final double back = (inside - halfS - person.holdS) / halfS;
    return person.restsAt +
        (1 - person.restsAt) * (1 - _ease(back, person.isStepwise));
  }

  final bool isAlternating = exerciseSpecById(exerciseId).laterality !=
      ExerciseLaterality.bilateralSync;
  return move(
    exerciseId,
    seconds: person.waitS + person.repetitions * everyS + 0.5,
    person: person,
    height: (double s) {
      final double now = person.repetitions == 0 ? 0 : person.range * height(s);
      if (!isAlternating) return (now, now * person.rightShare);
      final bool isRight = math.max(0, s - person.waitS) ~/ everyS % 2 == 1;
      return isRight ? (0, now * person.rightShare) : (now, 0);
    },
  );
}

/// The frames of a person whose left and right side follow [height], from 0 at
/// rest to 1 at the top of the reference.
///
/// In a lean or a turn, the two sides are the two directions of the trunk.
/// Only the camera and the noise of [person] have a part in it.
List<PoseFrame> move(
  String exerciseId, {
  required double seconds,
  required (double, double) Function(double s) height,
  Person person = const Person(),
}) {
  final ExerciseLaterality laterality = exerciseSpecById(exerciseId).laterality;
  final List<_Way> ways = _waysOf(exerciseId);
  final _Way leftWay = ways.first;
  final _Way rightWay = ways.last;
  final ({double landmarks, double angleDeg}) still = _still[exerciseId]!;
  final math.Random random = math.Random(person.seed);
  final double frameS = 1 / person.framesPerSecond;
  final double phase = 2 * math.pi * random.nextDouble();
  final _Drift leftDrift = _Drift(random, holdS: 0.35);
  final _Drift rightDrift = _Drift(random, holdS: 0.35);
  final List<_Drift> landmarkDrift =
      List<_Drift>.generate(99, (_) => _Drift(random, holdS: 0.072));
  int hiddenUntilMs = -1;

  final List<PoseFrame> frames = <PoseFrame>[];
  for (int index = 0; index * frameS < seconds; index += 1) {
    final double s = index * frameS;
    final int ms = (1000 * s).round();
    final double wobble = person.noise * still.angleDeg / leftWay.degrees;
    final double tremor = person.tremorDeg /
        leftWay.degrees *
        math.sin(2 * math.pi * person.tremorHz * s + phase);
    final double driftNow = wobble * leftDrift.next(frameS) + tremor;
    final double otherDrift = laterality == ExerciseLaterality.alternating
        ? wobble * rightDrift.next(frameS) - tremor
        : driftNow;
    final (double left, double right) = height(s);
    final List<Vector3> pose;
    if (laterality == ExerciseLaterality.none) {
      pose = right > left
          ? rightWay.at(right + driftNow)
          : leftWay.at(left + driftNow);
    } else {
      final List<Vector3> l = leftWay.at(left + driftNow);
      final List<Vector3> r = rightWay.at(right + otherDrift);
      pose = <Vector3>[
        // The model numbers the head up to 10, then left before right.
        for (int point = 0; point < 33; point += 1)
          point < 11
              ? (l[point] + r[point]) / 2
              : (point.isOdd ? l[point] : r[point]),
      ];
    }

    final double tenths = person.noise * still.landmarks / 10000;
    final double angle = person.shakeDeg *
        math.pi /
        180 *
        (0.7 * math.sin(2 * math.pi * 0.7 * s) +
            0.3 * math.sin(2 * math.pi * 1.6 * s + 1));
    final List<PoseLandmark> landmarks = <PoseLandmark>[];
    for (int point = 0; point < 33; point += 1) {
      double shifted(int axis, double value) =>
          value +
          tenths *
              _noise[point][axis] *
              landmarkDrift[3 * point + axis].next(frameS);
      final double x = shifted(0, pose[point].x);
      final double y = shifted(1, pose[point].y);
      landmarks.add(PoseLandmark(
        // A phone that rocks turns the picture around the lens.
        position: Vector3(
          x * math.cos(angle) - y * math.sin(angle),
          x * math.sin(angle) + y * math.cos(angle),
          shifted(2, pose[point].z),
        ),
        visibility: 0.98,
      ));
    }

    if (ms > hiddenUntilMs &&
        random.nextDouble() <
            person.hiddenShare *
                1000 *
                frameS /
                person.hiddenMs /
                (1 - person.hiddenShare)) {
      hiddenUntilMs = ms + person.hiddenMs;
    }
    frames.add(PoseFrame(
      timestampMs: ms,
      landmarks: ms <= hiddenUntilMs ? null : landmarks,
    ));
  }
  return frames;
}

/// From 0 to 1 with a gentle start and stop, or in four steps with stops.
double _ease(double share, bool isStepwise) {
  double gentle(double x) => (1 - math.cos(math.pi * x.clamp(0.0, 1.0))) / 2;
  if (!isStepwise) return gentle(share);
  final double steps = 4 * share.clamp(0.0, 1.0);
  return math.min(1, (steps.floor() + gentle((steps % 1) / 0.4)) / 4);
}

/// Random movement with a standard deviation of 1 that fades within [holdS].
final class _Drift {
  _Drift(this._random, {required this.holdS});

  final math.Random _random;
  final double holdS;
  double? _value;

  double next(double afterS) {
    final double fresh = math.sqrt(-2 * math.log(1 - _random.nextDouble())) *
        math.cos(2 * math.pi * _random.nextDouble());
    final double keep = math.exp(-afterS / holdS);
    final double? last = _value;
    return _value =
        last == null ? fresh : keep * last + math.sqrt(1 - keep * keep) * fresh;
  }
}

/// The way of the analytic body from rest to the top of one repetition.
final class _Way {
  _Way(this._poses, this._heights, this.degrees);

  final List<List<Vector3>> _poses;
  final List<double> _heights;

  /// Range of the main angle.
  final double degrees;

  List<Vector3> at(double height) {
    if (height < 0) {
      // A little below rest is the same small step in the other direction.
      final List<Vector3> above = at(math.min(-height, 0.5));
      return <Vector3>[
        for (final (int point, Vector3 rest) in _poses.first.indexed)
          rest + (rest - above[point]),
      ];
    }
    int index = 0;
    while (index < _heights.length - 2 && _heights[index + 1] < height) {
      index += 1;
    }
    final double span = _heights[index + 1] - _heights[index];
    final double share =
        span <= 0 ? 1 : ((height - _heights[index]) / span).clamp(0.0, 1.0);
    return <Vector3>[
      for (int point = 0; point < 33; point += 1)
        _between(_poses[index][point], _poses[index + 1][point], share),
    ];
  }
}

Vector3 _between(Vector3 from, Vector3 to, double share) => Vector3(
      from.x + share * (to.x - from.x),
      from.y + share * (to.y - from.y),
      from.z + share * (to.z - from.z),
    );

final Map<String, List<_Way>> _ways = <String, List<_Way>>{};

/// One way for exercises that move both sides together, and otherwise one for
/// each side.
List<_Way> _waysOf(String exerciseId) => _ways.putIfAbsent(exerciseId, () {
      final ExerciseSpec spec = exerciseSpecById(exerciseId);
      final List<PoseFrame> frames = analytic(exerciseId, repetitions: 2);
      final List<double> angles = <double>[
        for (final PoseFrame frame in frames)
          computeFrameFeatures(frame.landmarks, spec)[spec.primarySignal]!,
      ];
      final double low = angles.reduce(math.min);
      final double high = angles.reduce(math.max);
      double level(double share) => low + share * (high - low);
      final int sides =
          spec.laterality == ExerciseLaterality.bilateralSync ? 1 : 2;
      final List<_Way> ways = <_Way>[];
      int index = 0;
      while (ways.length < sides) {
        while (angles[index] < level(0.9)) {
          index += 1;
        }
        int top = index;
        while (index < angles.length && angles[index] > level(0.5)) {
          if (angles[index] > angles[top]) top = index;
          index += 1;
        }
        int rest = top;
        while (rest > 0 && angles[rest - 1] < angles[rest] - 1e-6) {
          rest -= 1;
        }
        final double degrees = angles[top] - angles[rest];
        ways.add(_Way(
          <List<Vector3>>[
            for (int at = rest; at <= top; at += 1)
              <Vector3>[
                for (final PoseLandmark point in frames[at].landmarks!)
                  point.position!,
              ],
          ],
          <double>[
            for (int at = rest; at <= top; at += 1)
              (angles[at] - angles[rest]) / degrees,
          ],
          degrees,
        ));
      }
      return ways;
    });

/// How the main angle moves while a real person keeps still.
///
/// Independent noise of the landmarks explains one part of it, and
/// [angleDeg] is the slower remainder. Both were set so that the angle covers
/// the range within three seconds that the shipped model shows on real
/// pictures.
const Map<String, ({double landmarks, double angleDeg})> _still =
    <String, ({double landmarks, double angleDeg})>{
  armRaise: (landmarks: 1, angleDeg: 0.97),
  forwardReach: (landmarks: 1, angleDeg: 1.48),
  elbowBend: (landmarks: 0.56, angleDeg: 0),
  'seated_chest_press': (landmarks: 0.47, angleDeg: 0),
  'seated_lateral_trunk_lean': (landmarks: 1, angleDeg: 0.61),
  'seated_upper_body_turn': (landmarks: 1, angleDeg: 0.71),
  march: (landmarks: 1, angleDeg: 5.38),
  'seated_knee_extension': (landmarks: 1, angleDeg: 4.61),
  'seated_heel_raise': (landmarks: 0.49, angleDeg: 0),
  toeLift: (landmarks: 0.49, angleDeg: 0),
  'sit_to_stand': (landmarks: 1, angleDeg: 4.88),
  'standing_hip_flexion': (landmarks: 1, angleDeg: 0.77),
  'standing_knee_flexion': (landmarks: 0.99, angleDeg: 0),
  'standing_back_leg_reach': (landmarks: 1, angleDeg: 1.09),
  kneeBend: (landmarks: 1, angleDeg: 2.91),
  'standing_side_leg_raise': (landmarks: 1, angleDeg: 0.98),
  'standing_heel_raise': (landmarks: 0.19, angleDeg: 0),
};

/// Standard deviation of each landmark of the shipped model along x, y, and z
/// for a person who keeps still, in tenths of a millimetre.
const List<List<int>> _noise = <List<int>>[
  <int>[42, 50, 99],
  <int>[43, 47, 98],
  <int>[43, 47, 98],
  <int>[43, 47, 98],
  <int>[44, 47, 97],
  <int>[44, 47, 97],
  <int>[44, 47, 97],
  <int>[38, 36, 89],
  <int>[42, 36, 96],
  <int>[37, 45, 96],
  <int>[39, 45, 97],
  <int>[36, 34, 81],
  <int>[36, 36, 98],
  <int>[54, 62, 114],
  <int>[61, 60, 99],
  <int>[74, 76, 175],
  <int>[77, 63, 141],
  <int>[81, 85, 184],
  <int>[84, 71, 142],
  <int>[88, 88, 179],
  <int>[88, 70, 144],
  <int>[65, 77, 155],
  <int>[78, 62, 138],
  <int>[10, 12, 24],
  <int>[10, 11, 24],
  <int>[82, 111, 124],
  <int>[63, 104, 131],
  <int>[121, 131, 208],
  <int>[100, 96, 182],
  <int>[95, 114, 230],
  <int>[103, 92, 189],
  <int>[151, 137, 261],
  <int>[108, 110, 221],
];
