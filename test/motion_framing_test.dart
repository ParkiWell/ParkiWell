import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_framing.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';

const String _armRaise = 'seated_bilateral_lateral_arm_raise';
const String _kneeRaise = 'standing_hip_flexion';
const String _legCurl = 'standing_knee_flexion';
const String _heelRaise = 'seated_heel_raise';

/// Where a person who stands in the middle of the picture has each landmark.
/// Left landmarks have odd numbers and are on the right of the picture.
(double, double) _place(int index) {
  final double side = index.isOdd ? 1 : -1;
  return switch (index) {
    <= 10 => (0.5, 0.1),
    11 || 12 => (0.5 + 0.10 * side, 0.22),
    13 || 14 => (0.5 + 0.14 * side, 0.36),
    <= 22 => (0.5 + 0.16 * side, 0.48),
    23 || 24 => (0.5 + 0.07 * side, 0.50),
    25 || 26 => (0.5 + 0.08 * side, 0.70),
    27 || 28 => (0.5 + 0.08 * side, 0.88),
    _ => (0.5 + 0.09 * side, 0.92),
  };
}

/// One frame of that person. [unclear] landmarks are inside the picture and
/// barely visible, and [outside] ones are below its edge.
MotionPoseDetection _frame({
  int ms = 0,
  Set<int> unclear = const <int>{},
  Set<int> outside = const <int>{},
  double visibility = 1,
  double scale = 1,
  int people = 1,
}) {
  final List<MotionPoseLandmark> marks = <MotionPoseLandmark>[
    for (int index = 0; index < 33; index += 1)
      () {
        final (double x, double y) = _place(index);
        final double seen = unclear.contains(index) || outside.contains(index)
            ? 0.1
            : visibility;
        return MotionPoseLandmark(
          x: 0.5 + (x - 0.5) * scale,
          y: outside.contains(index) ? 1.2 : 0.5 + (y - 0.5) * scale,
          z: 0,
          visibility: seen,
          presence: seen,
        );
      }(),
  ];
  return MotionPoseDetection(
    timestampMs: ms,
    normalizedLandmarks: marks,
    worldLandmarks: marks,
    inferenceMs: 8,
    poseCount: people,
  );
}

MotionFraming _judge(MotionPoseDetection frame, String exerciseId) =>
    assessFraming(frame, exerciseSpecById(exerciseId));

const Set<int> _head = <int>{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10};

void main() {
  group('one frame', () {
    test('no exercise needs the face', () {
      for (final ExerciseSpec spec in exerciseRegistry.values) {
        expect(
          assessFraming(_frame(outside: _head), spec).isReady,
          isTrue,
          reason: spec.exerciseId,
        );
      }
    });

    test('names the part that is missing', () {
      expect(
        _judge(_frame(outside: <int>{23, 24}), _armRaise),
        const MotionFraming(
          MotionFramingStatus.showMoreBody,
          part: MotionBodyPart.hips,
        ),
      );
      expect(
        _judge(_frame(unclear: <int>{25, 26}), _kneeRaise),
        const MotionFraming(
          MotionFramingStatus.showLowerBody,
          part: MotionBodyPart.knees,
          isUnclear: true,
        ),
      );
    });

    test('ignores parts that the exercise does not use', () {
      const Set<int> legs = <int>{25, 26, 27, 28, 29, 30, 31, 32};
      expect(_judge(_frame(outside: legs), _armRaise).isReady, isTrue);
      expect(
        _judge(_frame(outside: legs), _kneeRaise).part,
        MotionBodyPart.knees,
      );
      // The knees do not matter for the angle of the feet.
      expect(
        _judge(_frame(unclear: <int>{23, 24, 25, 26}), _heelRaise).isReady,
        isTrue,
      );
    });

    test('one hand is enough when both arms move together', () {
      expect(_judge(_frame(outside: <int>{15}), _armRaise).isReady, isTrue);
      expect(
        _judge(_frame(outside: <int>{15, 16}), _armRaise).part,
        MotionBodyPart.hands,
      );
    });

    test('legs that take turns have to be in the picture, and one may be '
        'behind the other', () {
      expect(_judge(_frame(unclear: <int>{27}), _legCurl).isReady, isTrue);
      expect(
        _judge(_frame(outside: <int>{27}), _legCurl).part,
        MotionBodyPart.feet,
      );
    });

    test(
      'tells an empty picture, a second person, and a distant one apart',
      () {
        expect(
          _judge(MotionPoseDetection.empty(timestampMs: 0), _armRaise).status,
          MotionFramingStatus.lookingForPerson,
        );
        expect(
          _judge(_frame(people: 2), _armRaise).status,
          MotionFramingStatus.multiplePeople,
        );
        for (final String id in <String>[_armRaise, _heelRaise]) {
          expect(
            _judge(_frame(scale: 0.3), id).status,
            MotionFramingStatus.moveCloser,
            reason: id,
          );
        }
      },
    );
  });

  group('guidance over time', () {
    late MotionFramingTracker tracker;
    late int ms;
    setUp(() {
      tracker = MotionFramingTracker();
      ms = 0;
    });

    /// Feeds [seconds] of frames and returns how often the guidance changed.
    int watch(
      double seconds,
      MotionPoseDetection Function(int ms) frame, {
      String exerciseId = _kneeRaise,
      bool isMoving = false,
    }) {
      int changes = 0;
      final int end = ms + (seconds * 1000).round();
      for (; ms < end; ms += 50) {
        final MotionFraming before = tracker.framing;
        tracker.add(
          frame(ms),
          exerciseSpecById(exerciseId),
          isMoving: isMoving,
        );
        if (tracker.framing != before) changes += 1;
      }
      return changes;
    }

    MotionPoseDetection whole(int ms) => _frame(ms: ms);
    MotionPoseDetection noKnees(int ms) =>
        _frame(ms: ms, outside: <int>{25, 26});

    test('is ready soon after the person is in place', () {
      watch(0.6, whole);
      expect(tracker.framing.isReady, isFalse);
      watch(0.3, whole);
      expect(tracker.framing.isReady, isTrue);
    });

    test('says nothing about a part that is gone for less than a second', () {
      watch(1, whole);
      expect(watch(0.9, noKnees), 0);
      expect(tracker.missingMs, greaterThan(800));
      expect(watch(1, whole), 0);
      expect(tracker.missingMs, 0);
      watch(1.1, noKnees);
      expect(tracker.framing.part, MotionBodyPart.knees);
    });

    test('waits longer during a movement', () {
      watch(1, whole);
      expect(watch(2.9, noKnees, isMoving: true), 0);
      watch(0.3, noKnees, isMoving: true);
      expect(tracker.framing.part, MotionBodyPart.knees);
    });

    test('a message can be read before it goes', () {
      watch(1, whole);
      watch(1.1, noKnees);
      expect(watch(1.5, whole), 0);
      watch(1.2, whole);
      expect(tracker.framing.isReady, isTrue);
    });

    test('keeps naming the same part until it is back', () {
      watch(1, whole);
      watch(1.1, noKnees);
      // The hips come first in the order and are lost later.
      expect(
        watch(4, (int ms) => _frame(ms: ms, outside: <int>{23, 24, 25, 26})),
        0,
      );
      watch(1, (int ms) => _frame(ms: ms, outside: <int>{23, 24}));
      expect(tracker.framing.part, MotionBodyPart.hips);
    });

    test('does not flicker while a part is just visible enough', () {
      watch(1, whole);
      // The visibility wanders around the limit, as in a dim room.
      final int changes = watch(60, (int ms) {
        final bool dim = (ms ~/ 350).isEven;
        return _frame(ms: ms, visibility: dim ? 0.47 : 0.56);
      });
      expect(changes, lessThanOrEqualTo(1));
    });
  });
}
