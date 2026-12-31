import 'package:flutter/foundation.dart';
import 'package:motion_engine/motion_engine.dart';

import 'motion_pose_bridge.dart';

/// A part of the body that the camera can miss, named the way guidance
/// names it to the person. The order is the order in which guidance asks for
/// them.
enum MotionBodyPart {
  head,
  shoulders,
  hips,
  elbows,
  hands,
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

  bool get _isTrunk => this == shoulders || this == hips;
}

enum MotionFramingStatus {
  lookingForPerson,
  multiplePeople,
  showMoreBody,
  showLowerBody,
  moveCloser,
  ready,
}

/// What the camera misses for one exercise, or that it sees enough.
@immutable
class MotionFraming {
  const MotionFraming(this.status, {this.part, this.isUnclear = false});

  static const MotionFraming ready = MotionFraming(MotionFramingStatus.ready);

  final MotionFramingStatus status;

  /// The part that is missing, for the two statuses that ask for more of the
  /// body.
  final MotionBodyPart? part;

  /// Whether [part] is in the picture and only too unclear to measure, for
  /// example in poor light. Moving the phone does not help then.
  final bool isUnclear;

  bool get isReady => status == MotionFramingStatus.ready;

  @override
  bool operator ==(Object other) =>
      other is MotionFraming &&
      other.status == status &&
      other.part == part &&
      other.isUnclear == isUnclear;

  @override
  int get hashCode => Object.hash(status, part, isUnclear);
}

/// Landmark indices that the count of an exercise depends on.
///
/// The face is never one of them. No exercise measures it, and a phone near the
/// floor cannot see it.
List<int> framingLandmarksFor(ExerciseSpec spec) => <int>[
  for (final String name in spec.requiredLandmarks) landmarkIndex[name]!,
];

/// How sure the model has to be, and how much of the edge of the picture is
/// left out. A part that was lost has to come back more clearly than it needs
/// to stay, so that guidance does not flicker around one limit.
typedef _Limits = ({double visibility, double margin, double height});
const _Limits _toStay = (visibility: 0.5, margin: -0.02, height: 0.11);
const _Limits _toReturn = (visibility: 0.65, margin: 0, height: 0.12);

/// Judges one frame for [spec].
MotionFraming assessFraming(MotionPoseDetection detection, ExerciseSpec spec) =>
    _assess(detection, spec, _toStay).firstOrNull ?? MotionFraming.ready;

/// Everything that is wrong with one frame, the first thing to fix first.
List<MotionFraming> _assess(
  MotionPoseDetection detection,
  ExerciseSpec spec,
  _Limits limits,
) {
  if (detection.poseCount > 1) {
    return const <MotionFraming>[
      MotionFraming(MotionFramingStatus.multiplePeople),
    ];
  }
  final List<MotionPoseLandmark>? marks = detection.normalizedLandmarks;
  if (marks == null || marks.length != 33) {
    return const <MotionFraming>[
      MotionFraming(MotionFramingStatus.lookingForPerson),
    ];
  }
  bool isInside(int index) => isInPicture(marks[index], margin: limits.margin);
  bool isSeen(int index) =>
      isInside(index) &&
      marks[index].visibility >= limits.visibility &&
      marks[index].presence >= limits.visibility;

  final Iterable<int> needed = framingLandmarksFor(spec);
  bool isTrunk(int index) => MotionBodyPart.ofLandmark(index)._isTrunk;
  // Landmarks of the left side have odd numbers.
  List<int> hiddenLimb({required bool left}) => <int>[
    for (final int index in needed)
      if (!isTrunk(index) && index.isOdd == left && !isSeen(index)) index,
  ];
  final List<int> left = hiddenLimb(left: true);
  final List<int> right = hiddenLimb(left: false);
  final Set<int> hidden = <int>{
    for (final int index in needed)
      if (isTrunk(index) && !isSeen(index)) index,
    // One arm or leg is enough to count, because the pair moves together or the
    // resting leg may be behind the moving one.
    if (left.isNotEmpty && right.isNotEmpty)
      ...left.length <= right.length ? left : right,
    // Legs that take turns both have to be in the picture.
    if (spec.laterality == ExerciseLaterality.alternating)
      for (final int index in needed)
        if (!isInside(index)) index,
  };
  final List<int> ordered = hidden.toList()
    ..sort(
      (int a, int b) => MotionBodyPart.ofLandmark(
        a,
      ).index.compareTo(MotionBodyPart.ofLandmark(b).index),
    );
  return <MotionFraming>[
    if (ordered.isEmpty && _isFarAway(marks, spec, limits.height))
      const MotionFraming(MotionFramingStatus.moveCloser),
    for (final int index in ordered)
      if (MotionBodyPart.ofLandmark(index) case final MotionBodyPart part)
        MotionFraming(
          part.isLowerBody
              ? MotionFramingStatus.showLowerBody
              : MotionFramingStatus.showMoreBody,
          part: part,
          isUnclear: isInPicture(marks[index], margin: 0.02),
        ),
  ];
}

/// Whether [point] is in the picture, which spans 0 to 1. A negative [margin]
/// accepts points slightly outside it.
bool isInPicture(MotionPoseLandmark point, {double margin = -0.02}) =>
    point.x.isFinite &&
    point.y.isFinite &&
    point.x >= margin &&
    point.x <= 1 - margin &&
    point.y >= margin &&
    point.y <= 1 - margin;

/// Whether the person is too small in the picture to measure. The trunk shows
/// it, or the lower leg in an exercise of the feet.
bool _isFarAway(
  List<MotionPoseLandmark> marks,
  ExerciseSpec spec,
  double height,
) {
  double between(int top, int bottom) =>
      ((marks[bottom].y + marks[bottom + 1].y) -
              (marks[top].y + marks[top + 1].y))
          .abs() /
      2;
  return spec.requiredLandmarks.contains('left_hip') ||
          spec.requiredLandmarks.contains('left_shoulder')
      ? between(11, 23) < height
      : between(25, 27) < height;
}

/// Turns the readings of single frames into guidance that a person can follow.
///
/// A reading has to last before guidance changes, a message stays long enough
/// to be read, and it keeps naming the same part until that part is back.
class MotionFramingTracker {
  static const int _lostMs = 1000;
  static const int _returnedMs = 700;
  static const int _readMs = 2500;

  /// The engine bridges this much inside a movement.
  static const int bridgedMs = longestHiddenMs;

  MotionFraming _shown = const MotionFraming(
    MotionFramingStatus.lookingForPerson,
  );
  int? _shownMs;
  int? _lostSinceMs;
  int? _returnedSinceMs;
  int _nowMs = 0;

  /// What to show now.
  MotionFraming get framing => _shown;

  /// How long the camera has missed something, in milliseconds. It counts from
  /// the first frame, before [framing] changes.
  int get missingMs => _lostSinceMs == null ? 0 : _nowMs - _lostSinceMs!;

  void reset() {
    _shown = const MotionFraming(MotionFramingStatus.lookingForPerson);
    _shownMs = _lostSinceMs = _returnedSinceMs = null;
  }

  /// Reads one frame. During a movement, a short loss is no reason to speak.
  MotionFraming add(
    MotionPoseDetection detection,
    ExerciseSpec spec, {
    bool isMoving = false,
  }) {
    _nowMs = detection.timestampMs;
    final MotionFraming? problem = _assess(
      detection,
      spec,
      _toStay,
    ).firstOrNull;
    if (problem == null) {
      _lostSinceMs = null;
    } else {
      _lostSinceMs ??= _nowMs;
    }
    if (_shown.isReady) {
      if (problem != null && missingMs >= (isMoving ? bridgedMs : _lostMs)) {
        _show(problem);
      }
      return _shown;
    }
    final List<MotionFraming> left = _assess(detection, spec, _toReturn);
    final bool isSolved = !left.any(
      (MotionFraming other) =>
          other.status == _shown.status && other.part == _shown.part,
    );
    if (!isSolved) {
      _returnedSinceMs = null;
      final MotionFraming? same = left
          .where((MotionFraming other) => other.part == _shown.part)
          .firstOrNull;
      // A part that was outside the picture can turn out to be too dark.
      if (same != null && same != _shown && _wasRead) _show(same);
      return _shown;
    }
    final int since = _returnedSinceMs ??= _nowMs;
    if (_nowMs - since >= _returnedMs && _wasRead) {
      _show(left.firstOrNull ?? MotionFraming.ready);
    }
    return _shown;
  }

  bool get _wasRead => _shownMs == null || _nowMs - _shownMs! >= _readMs;

  void _show(MotionFraming framing) {
    _shown = framing;
    _shownMs = _nowMs;
    _returnedSinceMs = null;
  }
}
