import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_controller.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';

const Map<String, int> _originalExercises = <String, int>{
  'seated_bilateral_lateral_arm_raise': 3,
  'seated_bilateral_forward_reach': 3,
  'seated_bilateral_elbow_flexion': 3,
  'seated_alternating_march': 4,
  'sit_to_stand': 3,
  'seated_lateral_trunk_lean': 4,
  'standing_hip_flexion': 4,
  'standing_knee_flexion': 4,
  'standing_side_leg_raise': 4,
  'standing_heel_raise': 4,
};

// The counts follow what the video shows, from the moment when the person is in
// place. The first repetition of the sit-to-stands, the knee raises, and the
// side leg raises is under way by then. The last one of the knee raises and the
// side leg raises is cut off at its top. The leg curls count once more than the
// person did, because the model takes one leg for the other in the middle of a
// repetition. The legs are hidden during the heel raises.
//
// A repetition that was poorly seen counts and is not measured. Coverage is a
// share of the exercise time, which stops while the person is out of view for
// longer than a moment.
const _niaExpected = <String, ({int counted, int measured, double coverage})>{
  'seated_bilateral_lateral_arm_raise': (
    counted: 4,
    measured: 4,
    coverage: 0.87,
  ),
  'seated_bilateral_forward_reach': (counted: 5, measured: 5, coverage: 1),
  'seated_bilateral_elbow_flexion': (counted: 7, measured: 7, coverage: 1),
  'sit_to_stand': (counted: 1, measured: 1, coverage: 1),
  'standing_hip_flexion': (counted: 2, measured: 1, coverage: 0.7),
  'standing_knee_flexion': (counted: 4, measured: 2, coverage: 0.75),
  'standing_side_leg_raise': (counted: 1, measured: 1, coverage: 0.81),
  'standing_heel_raise': (counted: 0, measured: 0, coverage: 0.54),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();
  final exercises =
      _fixture('motion-replays.v1.json.gz')['exercises']!
          as Map<String, Object?>;

  _PoseReplay load(String exerciseId, String source) {
    final variants = exercises[exerciseId]! as Map<String, Object?>;
    return _PoseReplay(
      variants[source]! as Map<String, Object?>,
      standsUp: exerciseId == 'sit_to_stand',
    );
  }

  for (final MapEntry<String, int> exercise in _originalExercises.entries) {
    test(
      '${exercise.key} counts all ${exercise.value} analytic movements',
      () async {
        final _PoseReplay replay = load(exercise.key, 'synthetic');
        final MotionRoutineController controller = await _controller(
          library,
          exercise.key,
          exercise.value + 1,
        );
        addTearDown(controller.dispose);
        final int startIndex = _start(controller, replay);
        expect(startIndex, greaterThanOrEqualTo(0));
        _feed(controller, replay, startIndex + 1);
        expect(controller.repSerial, exercise.value);
        expect(controller.finishEarly(), isTrue);
        final MotionSessionRecord record = _record(controller);
        expect(
          record.overallScore,
          hasMeasuredReference(exercise.key)
              ? inInclusiveRange(1, 100)
              : isNull,
        );
        _verifyEvidence(record.steps.single, exercise.value);
        if (exerciseSpecById(exercise.key).laterality ==
            ExerciseLaterality.alternating) {
          expect(record.steps.single.repetitions.map((rep) => rep.side), [
            'left',
            'right',
            'left',
            'right',
          ]);
        }
      },
    );
  }

  for (final String exerciseId in _niaExpected.keys) {
    test('$exerciseId NIA replay respects tracking coverage', () async {
      final _PoseReplay replay = load(exerciseId, 'nia');
      final MotionRoutineController controller = await _controller(
        library,
        exerciseId,
        20,
      );
      addTearDown(controller.dispose);
      final int startIndex = _start(controller, replay);
      expect(startIndex, greaterThanOrEqualTo(0));
      _feed(controller, replay, startIndex + 1);
      controller.skipCurrentStep();
      final MotionSessionRecord record = _record(controller);
      final MotionSessionStep step = record.steps.single;
      final expected = _niaExpected[exerciseId]!;
      expect(step.completedRepetitions, expected.counted);
      expect(step.coverage, closeTo(expected.coverage, 0.03));
      if (expected.measured > 0) {
        _verifyEvidence(
          step,
          expected.counted,
          measuredRepetitions: expected.measured,
        );
      } else {
        expect(step.assessed, isFalse);
      }
      expect(
        step.reasonCodes.contains(reasonLowCoverage),
        expected.coverage < 0.8,
      );
      final Matcher score = expected.measured >= minimumScoredRepetitions
          ? inInclusiveRange(1, 100)
          : isNull;
      expect(step.overallScore, score);
      expect(record.overallScore, score);
    });
  }

  for (final String assetId in <String>[
    'seated_foundation_v1',
    'full_body_v1',
  ]) {
    test(
      '$assetId follows the bundled sequence through rests to the summary',
      () async {
        final RoutineDefinition routine = await library.loadRoutine(assetId);
        final MotionRoutineController controller = MotionRoutineController(
          routine: routine,
          library: library,
        );
        addTearDown(controller.dispose);
        int timestamp = 0;
        for (int stepIndex = 0; stepIndex < routine.steps.length; stepIndex++) {
          final String exerciseId = routine.steps[stepIndex].exerciseId;
          final _PoseReplay replay = exercises.containsKey(exerciseId)
              ? load(exerciseId, 'synthetic')
              : _PoseReplay.ofCycles(exerciseId);
          int firstMovementFrame = 1;
          if (stepIndex == 0) {
            final int startIndex = _start(controller, replay);
            expect(startIndex, greaterThanOrEqualTo(0));
            timestamp = replay.timestampAt(startIndex);
            firstMovementFrame = startIndex + 1;
          } else {
            expect(controller.phase, MotionRoutinePhase.rest);
            expect(
              controller.upcomingExercise?.exerciseId,
              routine.steps[stepIndex].exerciseId,
            );
            // In position, and then the five seconds of the countdown.
            for (int tick = 0; tick < 250; tick++) {
              timestamp += 33;
              controller.handleSample(replay.sample(0, timestampMs: timestamp));
            }
            expect(controller.isSettled, isTrue);
            controller.startNextStep();
          }
          expect(controller.phase, MotionRoutinePhase.active);
          expect(controller.stepIndex, stepIndex);
          for (
            int index = firstMovementFrame;
            index < replay.frames.length &&
                controller.phase == MotionRoutinePhase.active;
            index++
          ) {
            timestamp +=
                replay.timestampAt(index) - replay.timestampAt(index - 1);
            controller.handleSample(
              replay.sample(index, timestampMs: timestamp),
            );
          }
        }
        expect(controller.phase, MotionRoutinePhase.complete);
        final MotionSessionRecord record = _record(controller);
        expect(record.assessedSteps, routine.steps.length);
        expect(record.overallScore, inInclusiveRange(1, 100));
        for (int index = 0; index < routine.steps.length; index++) {
          expect(
            record.steps[index].exerciseId,
            routine.steps[index].exerciseId,
          );
          _verifyEvidence(
            record.steps[index],
            routine.steps[index].targetRepetitions,
          );
        }
      },
    );
  }

  test('a second detected person suppresses pose evidence and cues', () async {
    final String exerciseId = _originalExercises.keys.first;
    final _PoseReplay replay = load(exerciseId, 'synthetic');
    final MotionRoutineController controller = await _controller(
      library,
      exerciseId,
      3,
    );
    addTearDown(controller.dispose);
    final int startIndex = _start(controller, replay);
    expect(startIndex, greaterThanOrEqualTo(0));
    _feed(controller, replay, startIndex + 1, poseCount: 2);
    expect(controller.framingStatus, MotionFramingStatus.multiplePeople);
    expect(controller.repSerial, 0);
    expect(controller.promptSerial, 0);
    controller.skipCurrentStep();
    final MotionSessionStep step = _record(controller).steps.single;
    expect(step.assessed, isFalse);
    expect(step.coverage, 0);
    expect(step.repetitions, isEmpty);
    expect(step.reasonCodes, contains(reasonLowCoverage));
  });

  const wrongPlanePairs = <(String, String)>[
    ('seated_bilateral_forward_reach', 'seated_bilateral_lateral_arm_raise'),
    ('seated_bilateral_lateral_arm_raise', 'seated_bilateral_forward_reach'),
    ('standing_side_leg_raise', 'standing_hip_flexion'),
    ('standing_hip_flexion', 'standing_side_leg_raise'),
  ];
  for (final (observedId, coachedId) in wrongPlanePairs) {
    test('$observedId does not count as $coachedId', () async {
      final _PoseReplay replay = load(observedId, 'synthetic');
      final MotionRoutineController controller = await _controller(
        library,
        coachedId,
        5,
      );
      addTearDown(controller.dispose);
      final int startIndex = _start(controller, replay);
      expect(startIndex, greaterThanOrEqualTo(0));
      _feed(controller, replay, startIndex + 1);
      expect(controller.repSerial, 0);
    });
  }

  test(
    'out-of-frame wrists cannot earn reps despite high landmark confidence',
    () async {
      final String exerciseId = _originalExercises.keys.first;
      final _PoseReplay replay = load(exerciseId, 'synthetic');
      final MotionRoutineController controller = await _controller(
        library,
        exerciseId,
        3,
      );
      addTearDown(controller.dispose);
      final int startIndex = _start(controller, replay);
      expect(startIndex, greaterThanOrEqualTo(0));
      for (int index = startIndex + 1; index < replay.frames.length; index++) {
        controller.handleSample(replay.sample(index, clippedWrists: true));
      }
      expect(controller.framingStatus, MotionFramingStatus.showMoreBody);
      expect(controller.repSerial, 0);
      expect(controller.promptSerial, 0);
      controller.skipCurrentStep();
      final MotionSessionStep step = _record(controller).steps.single;
      expect(step.overallScore, isNull);
      expect(step.coverage, 0);
    },
  );
}

MotionSessionRecord _record(MotionRoutineController controller) =>
    MotionSessionRecord.fromEvaluation(
      controller.evaluation!,
      completedAt: DateTime.utc(2026),
    );

Future<MotionRoutineController> _controller(
  MotionReferenceLibrary library,
  String exerciseId,
  int repetitions,
) async {
  await library.templateFor(exerciseId);
  return MotionRoutineController(
    routine: RoutineDefinition(
      routineId: 'catalog_replay',
      routineVersion: 1,
      displayName: 'Catalog replay',
      steps: <RoutineStepDefinition>[
        RoutineStepDefinition(
          exerciseId: exerciseId,
          targetRepetitions: repetitions,
          maximumDurationS: 90,
          restDurationS: 0,
        ),
      ],
    ),
    library: library,
  );
}

int _start(MotionRoutineController controller, _PoseReplay replay) {
  for (int index = 0; index < replay.frames.length; index++) {
    controller.handleSample(replay.sample(index));
    if (controller.isFramingReady) {
      controller.start();
      return index;
    }
  }
  return -1;
}

void _feed(
  MotionRoutineController controller,
  _PoseReplay replay,
  int start, {
  int poseCount = 1,
}) {
  for (
    int index = start;
    index < replay.frames.length &&
        controller.phase != MotionRoutinePhase.complete;
    index++
  ) {
    controller.handleSample(replay.sample(index, poseCount: poseCount));
  }
}

void _verifyEvidence(
  MotionSessionStep step,
  int expectedRepetitions, {
  int? measuredRepetitions,
}) {
  expect(step.assessed, isTrue);
  expect(step.completedRepetitions, expectedRepetitions);
  expect(
    step.repetitions,
    hasLength(measuredRepetitions ?? expectedRepetitions),
  );
  expect(step.medianRomPctOfReference, greaterThan(0));
  for (final MotionSessionRep rep in step.repetitions) {
    expect(rep.romDeg, greaterThan(0));
    expect(rep.tempoSeconds, greaterThan(0));
    expect(rep.overallScore, inInclusiveRange(1, 100));
  }
}

Map<String, Object?> _fixture(String name) =>
    jsonDecode(
          utf8.decode(
            gzip.decode(File('test/fixtures/$name').readAsBytesSync()),
          ),
        )
        as Map<String, Object?>;

/// Frames of the camera from recorded world landmarks.
///
/// The recordings hold no positions in the picture, so this projects the world
/// landmarks into a portrait picture. World landmarks are centered on the hips.
/// In a picture, the feet of a person who stands up stay in their place, and
/// the shoulders of everyone else do.
class _PoseReplay {
  /// Four repetitions of one of the later exercises, whose fixture has one
  /// repetition for each side.
  factory _PoseReplay.ofCycles(String exerciseId) {
    final exercise =
        _fixture('expanded_motion_exercises.v1.json.gz')[exerciseId]!
            as Map<String, Object?>;
    final cycles = (exercise['cycles']! as List<Object?>).cast<List<Object?>>();
    final moments = <List<Object?>>[
      for (int index = 0; index < 4; index++)
        ...cycles[index % cycles.length].cast<List<Object?>>(),
    ];
    return _PoseReplay(<String, Object?>{
      'frames': <Object?>[
        for (final (int index, List<Object?> point) in moments.indexed)
          <Object?>[
            index * 50,
            <Object?>[
              for (int at = 0; at < point.length; at += 3) ...<int>[
                for (int axis = 0; axis < 3; axis++)
                  ((point[at + axis]! as num) * 10000).round(),
                1000,
              ],
            ],
          ],
      ],
    });
  }

  _PoseReplay(Map<String, Object?> json, {bool standsUp = false})
    : frames = (json['frames']! as List<Object?>).cast<List<Object?>>(),
      _fixed = <int>[
        for (final String side in <String>['left', 'right'])
          landmarkIndex['${side}_${standsUp ? 'ankle' : 'shoulder'}']!,
      ] {
    double left = double.infinity;
    double right = double.negativeInfinity;
    double top = double.infinity;
    double bottom = double.negativeInfinity;
    for (final List<Object?> frame in frames) {
      final points = (frame[1] as List<Object?>?)?.cast<int>();
      if (points == null) continue;
      for (int offset = 0; offset < points.length; offset += 4) {
        if (points[offset + 3] < 600) continue;
        final double x = points[offset] / 10000;
        final double y = points[offset + 1] / 10000 - _fixedY(points);
        left = math.min(left, x);
        right = math.max(right, x);
        top = math.min(top, y);
        bottom = math.max(bottom, y);
      }
    }
    _centerX = (left + right) / 2;
    _centerY = (top + bottom) / 2;
    _scaleY = 0.86 / math.max((right - left) * 4 / 3, bottom - top);
  }

  final List<List<Object?>> frames;

  /// The landmarks whose height in the picture does not change.
  final List<int> _fixed;
  late final double _centerX;
  late final double _centerY;
  late final double _scaleY;

  int timestampAt(int index) => frames[index][0]! as int;

  double _fixedY(List<int> points) =>
      (points[4 * _fixed[0] + 1] + points[4 * _fixed[1] + 1]) / 20000;

  MotionPoseSample sample(
    int index, {
    int poseCount = 1,
    int? timestampMs,
    bool clippedWrists = false,
  }) {
    final List<Object?> frame = frames[index];
    final int time = timestampMs ?? timestampAt(index);
    final points = (frame[1] as List<Object?>?)?.cast<int>();
    final MotionPoseDetection detection;
    if (points == null) {
      detection = MotionPoseDetection.empty(timestampMs: time);
    } else {
      final world = <Map<String, double>>[];
      final normalized = <Map<String, double>>[];
      for (int offset = 0; offset < points.length; offset += 4) {
        final double x = points[offset] / 10000;
        final double y = points[offset + 1] / 10000;
        final double z = points[offset + 2] / 10000;
        final double confidence = points[offset + 3] / 1000;
        world.add(_point(x, y, z, confidence));
        final bool clipped =
            clippedWrists && (offset == 15 * 4 || offset == 16 * 4);
        normalized.add(
          _point(
            clipped ? 1.15 : 0.5 + (x - _centerX) * _scaleY * 4 / 3,
            0.5 + (y - _fixedY(points) - _centerY) * _scaleY,
            0,
            confidence,
          ),
        );
      }
      detection = MotionPoseDetection.fromMap(<String, Object?>{
        'timestampMs': time,
        'poseCount': poseCount,
        'landmarks': normalized,
        'worldLandmarks': world,
      });
    }
    return MotionPoseSample(
      detection: detection,
      frameWidth: 480,
      frameHeight: 640,
    );
  }
}

Map<String, double> _point(double x, double y, double z, double confidence) =>
    <String, double>{
      'x': x,
      'y': y,
      'z': z,
      'visibility': confidence,
      'presence': confidence,
    };
