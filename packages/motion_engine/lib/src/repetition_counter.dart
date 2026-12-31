/// Decides whether a repetition was completed.
///
/// A repetition is a movement away from the person's own resting position, by
/// at least the smallest range that means something in the exercise, and the
/// way back. The pace and the range of the reference play no part in it.
/// Comparing with the reference is a separate step.
///
/// The live coach and the report run this same class over the same frames, so
/// they cannot count differently.
library;

import 'dart:math' as math;

import 'confidence.dart';
import 'decision_signal.dart';
import 'detected_movement.dart';
import 'exercise_check.dart';
import 'exercise_specs.dart';
import 'features.dart';
import 'filtering.dart';
import 'limb_tracker.dart';
import 'models.dart';
import 'motion_sample.dart';
import 'movement_pattern.dart';

/// Visibility from which the position of a landmark is used.
const double trustedVisibility = 0.5;

/// Rest before a movement that belongs to its samples.
const int restBeforeMs = 700;

final class RepetitionCounter {
  RepetitionCounter(this.spec, {required this.referenceRomDeg}) {
    for (final String side in switch (spec.laterality) {
      ExerciseLaterality.bilateralSync => const <String>['both'],
      _ => const <String>['left', 'right'],
    }) {
      _limbs.add(LimbTracker(
        side,
        leastDeg: spec.minimumExcursionDeg,
        restIsLowest: spec.restIsLowest,
      ));
    }
  }

  final ExerciseSpec spec;
  final double referenceRomDeg;
  final List<LimbTracker> _limbs = <LimbTracker>[];
  final List<MotionSample> _samples = <MotionSample>[];
  final List<double> _countedDeg = <double>[];
  final List<DetectedMovement> _movements = <DetectedMovement>[];
  late final List<int> _required = <int>[
    for (final String name in spec.requiredLandmarks) landmarkIndex[name]!,
  ];

  /// Distance between each side and the mean of both, measured at rest.
  final List<double?> _sideOffsets = <double?>[null, null];
  PoseFrame? _lastPlausible;
  int? _lastSeenMs;
  double _restlessDeg = 0;

  /// All movements so far, with what became of them.
  List<DetectedMovement> get movements => _movements;

  /// The latest frame with its angles, or null before the first one.
  MotionSample? get latest => _samples.isEmpty ? null : _samples.last;

  bool get isMoving => _limbs.any((LimbTracker limb) => limb.isMoving);

  /// When the camera last saw enough of a limb to follow it.
  int? get lastSeenMs => _lastSeenMs;

  /// The limb that is farthest from rest.
  LimbTracker get leadingLimb => _limbs.reduce(
        (LimbTracker a, LimbTracker b) =>
            b.excursionDeg > a.excursionDeg ? b : a,
      );

  /// Range that counts for this person now, in degrees.
  ///
  /// Someone who moves farther gets a higher limit, so that fidgeting between
  /// repetitions does not count. It never exceeds a quarter of the reference.
  double get minimumDeg {
    final double leastDeg = math.max(
      spec.minimumExcursionDeg,
      math.min(_restlessDeg, _mostRestlessShare * referenceRomDeg),
    );
    if (_countedDeg.length < 2) return leastDeg;
    final int from = math.max(0, _countedDeg.length - 5);
    return (0.3 * median(_countedDeg.sublist(from)))
        .clamp(leastDeg, math.max(leastDeg, 0.25 * referenceRomDeg));
  }

  /// Learn the resting position, and how restless the picture is, from the
  /// frames before the exercise.
  ///
  /// Poor light, or a leg that points at the camera, moves the angles of a
  /// person who keeps still. The limit has to stay above that. The calmest
  /// part of the wait is used, because people still settle down and lower the
  /// hand that started the exercise.
  void watchRest(Iterable<PoseFrame> waiting) {
    final List<DecisionSignal> signals = <DecisionSignal>[
      for (final LimbTracker _ in _limbs) DecisionSignal(),
    ];
    for (final PoseFrame frame in waiting) {
      final Map<String, double> angles = _anglesOf(frame);
      for (int limb = 0; limb < _limbs.length; limb += 1) {
        final double angle = _read(limb, frame, angles);
        if (angle.isFinite) signals[limb].add(angle, frame.timestampMs);
      }
    }
    for (int limb = 0; limb < _limbs.length; limb += 1) {
      final ({double? levelDeg, double rangeDeg})? calm =
          signals[limb].calmest(_calmMs, spec.minimumExcursionDeg);
      if (calm == null) continue;
      if (calm.levelDeg case final double restDeg?) {
        _limbs[limb].setRest(restDeg);
      }
      _restlessDeg = math.max(_restlessDeg, _restlessFactor * calm.rangeDeg);
    }
  }

  /// Add one frame and return the movement that it completed, if any.
  DetectedMovement? add(PoseFrame frame) {
    final Map<String, double> angles = _anglesOf(frame);
    _samples.add(MotionSample(
      frame,
      angles,
      isClear: angles.isNotEmpty && _sees(frame, _required),
      isJump: angles.isEmpty && frame.landmarks != null,
    ));
    DetectedMovement? completed;
    for (int limb = 0; limb < _limbs.length; limb += 1) {
      final double angle = _read(limb, frame, angles);
      if (angle.isFinite) _lastSeenMs = frame.timestampMs;
      final DetectedMovement? movement = _limbs[limb].add(
        angle,
        frame.timestampMs,
        minimumDeg: minimumDeg,
        // Both directions of the trunk share one resting position.
        mayRest: spec.laterality != ExerciseLaterality.none || !isMoving,
      );
      if (movement != null) completed = _settle(movement) ?? completed;
    }
    if (!isMoving) _dropOldSamples();
    return completed;
  }

  /// End the exercise. A movement that was nearly back counts.
  DetectedMovement? finish() {
    DetectedMovement? completed;
    for (final LimbTracker limb in _limbs) {
      final DetectedMovement? movement = limb.finish();
      if (movement != null) completed = _settle(movement) ?? completed;
    }
    return completed;
  }

  /// Forget the movement under way after a break in the picture.
  void interrupt() {
    for (final LimbTracker limb in _limbs) {
      limb.interrupt();
    }
    _samples.clear();
    _lastPlausible = null;
  }

  /// The samples of [movement] with a short rest before it.
  List<MotionSample> samplesOf(DetectedMovement movement) {
    // The end of the movement before this one belongs to the other side in a
    // lean or a turn.
    final int before = _movements
        .where((DetectedMovement other) =>
            other.outcome == MovementOutcome.counted &&
            other.endMs <= movement.startMs)
        .fold(0, (int ms, DetectedMovement other) => math.max(ms, other.endMs));
    final int fromMs = math.max(movement.startMs - restBeforeMs, before);
    return <MotionSample>[
      for (final MotionSample sample in _samples)
        if (sample.frame.timestampMs >= fromMs) sample,
    ];
  }

  void _dropOldSamples() {
    final int now = _samples.last.frame.timestampMs;
    int old = 0;
    while (now - _samples[old].frame.timestampMs > _keptMs) {
      old += 1;
    }
    _samples.removeRange(0, old);
  }

  /// The angles of [frame], or none when it cannot be trusted.
  ///
  /// A pose that jumps farther than a person can move belongs to someone else
  /// or to a misplaced skeleton. After a second, the new place is accepted.
  Map<String, double> _anglesOf(PoseFrame frame) {
    final List<PoseLandmark>? points = frame.landmarks;
    if (points == null || points.length != 33) return const <String, double>{};
    final PoseFrame? previous = _lastPlausible;
    if (previous != null &&
        frame.timestampMs - previous.timestampMs < 1000 &&
        (normalizedPoseSpeed(previous, frame, _required) ?? 0) >
            maximumPlausiblePoseSpeed) {
      return const <String, double>{};
    }
    _lastPlausible = frame;
    return computeFrameFeatures(points, spec);
  }

  bool _sees(PoseFrame frame, Iterable<int> points) =>
      points.every((int point) {
        final PoseLandmark mark = frame.landmarks![point];
        return mark.position?.isFinite == true &&
            mark.visibility >= trustedVisibility;
      });

  /// The landmarks that one side needs: its own limb and the trunk.
  late final List<List<int>> _sideLandmarks = <List<int>>[
    for (final String other in const <String>['right_', 'left_'])
      <int>[
        for (final String name in spec.requiredLandmarks)
          if (!name.startsWith(other) ||
              name.endsWith('hip') ||
              name.endsWith('shoulder'))
            landmarkIndex[name]!,
      ],
  ];

  /// The angle of one limb, or NaN when the camera does not see enough of it.
  double _read(int limb, PoseFrame frame, Map<String, double> angles) {
    if (angles.isEmpty) return double.nan;
    double side(int index) => _sees(frame, _sideLandmarks[index])
        ? angles[spec.sideFeatures![index]]!
        : double.nan;
    switch (spec.laterality) {
      case ExerciseLaterality.none:
        return _sees(frame, _required)
            ? angles[spec.directionSignal]! * (limb == 0 ? 1 : -1)
            : double.nan;
      case ExerciseLaterality.alternating:
        return side(limb);
      case ExerciseLaterality.bilateralSync:
        return _readPair(side(0), side(1));
    }
  }

  /// The mean of both sides. One visible side is enough, because the distance
  /// between the two is known from rest.
  double _readPair(double left, double right) {
    if (left.isFinite && right.isFinite) {
      final double mean = (left + right) / 2;
      if (!isMoving) {
        for (final (int index, double side) in <double>[left, right].indexed) {
          final double offset = mean - side;
          final double known = _sideOffsets[index] ?? offset;
          _sideOffsets[index] = known + 0.05 * (offset - known);
        }
      }
      return mean;
    }
    return left.isFinite
        ? left + (_sideOffsets[0] ?? 0)
        : right + (_sideOffsets[1] ?? 0);
  }

  /// Decide about a finished movement and keep it. Returns null when it only
  /// accompanied a larger movement of the other limb.
  DetectedMovement? _settle(DetectedMovement movement) {
    DetectedMovement settled = movement;
    if (movement.outcome == MovementOutcome.counted) {
      if (_accompaniesOther(movement)) return null;
      settled = _check(movement);
    }
    _movements.add(settled);
    if (settled.outcome == MovementOutcome.counted) {
      _countedDeg.add(settled.excursionDeg);
    }
    return settled;
  }

  bool _accompaniesOther(DetectedMovement movement) =>
      _limbs.any((LimbTracker limb) =>
          limb.side != movement.side &&
          limb.farthestDeg(movement.startMs, movement.endMs) >
              movement.excursionDeg) ||
      _movements.reversed.take(3).any((DetectedMovement other) {
        final int sharedMs = math.min(other.endMs, movement.endMs) -
            math.max(other.startMs, movement.startMs);
        return other.outcome == MovementOutcome.counted &&
            other.side != movement.side &&
            sharedMs > 0.5 * (movement.endMs - movement.startMs);
      });

  DetectedMovement _check(DetectedMovement movement) {
    final PatternVerdict verdict = checkExercise(
      spec,
      samplesOf(movement),
      rangeShare: movement.excursionDeg / referenceRomDeg,
    );
    return movement.judged(verdict);
  }

  /// Stretch of the wait that has to be calm, and how much more restless a
  /// whole exercise is than that stretch.
  static const int _calmMs = 1500;
  static const double _restlessFactor = 1.8;

  /// A restless picture never asks for more than this share of the reference.
  static const double _mostRestlessShare = 0.4;

  /// The exercise check looks back this far.
  static const int _keptMs = 8000;
}
