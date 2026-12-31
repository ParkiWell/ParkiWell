import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/figure/figure_body.dart';
import 'package:parkiwell/motion_coach/figure/figure_specs.dart';
import 'package:parkiwell/motion_coach/figure/figure_timing.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();

  test('every exercise has a figure', () {
    expect(figureSpecs.keys.toSet(), <String>{
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
        exercise.exerciseId,
    });
  });

  for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
    final String id = exercise.exerciseId;
    final FigureSpec spec = figureSpecs[id]!;
    group('$id:', () {
      /// The body at 100 moments of each side.
      final List<(FigureBody, bool)> moments = <(FigureBody, bool)>[
        for (final bool other in <bool>[false, if (spec.alternates) true])
          for (int step = 0; step <= 100; step += 1)
            (spec.bodyAt(step / 100, otherSide: other), other),
      ];
      final FigureBody start = moments.first.$1;

      test('still parts stay where they are', () {
        for (final (FigureBody body, bool other) in moments) {
          // The pelvis of someone who sits carries everything else.
          if (spec.base == FigureBase.seat && spec.peak.rise == 0) {
            expect(_distance(body.pelvis, start.pelvis), lessThan(1e-9));
          }
          for (final (int outward, LegPose leg) in <(int, LegPose)>[
            (1, other ? spec.peak.rightLeg : spec.peak.leftLeg),
            (-1, other ? spec.peak.leftLeg : spec.peak.rightLeg),
          ]) {
            if (leg is! Planted) continue;
            final FigureSide side = body.side(outward);
            final FigureSide rest = start.side(outward);
            // A lifted heel turns around the ball of the foot, and lifted toes
            // turn around the heel.
            if (leg.pitch <= 0) {
              expect(_distance(side.ball, rest.ball), lessThan(1e-6));
              expect(_distance(side.toe, rest.toe), lessThan(1e-6));
            }
            if (leg.pitch >= 0) {
              expect(_distance(side.heel, rest.heel), lessThan(1e-6));
            }
          }
          for (final (int outward, ArmPose arm) in <(int, ArmPose)>[
            (1, spec.peak.leftArm),
            (-1, spec.peak.rightArm),
          ]) {
            if (arm is! Resting || arm.onChest) continue;
            expect(
              _distance(body.side(outward).hand, start.side(outward).hand),
              lessThan(1e-6),
              reason: 'A hand on the chair or the thigh does not slide.',
            );
          }
        }
      });

      test('bones keep their length', () {
        for (final (FigureBody body, _) in moments) {
          for (final (Vector3 a, Vector3 b, double length)
              in <(Vector3, Vector3, double)>[
                for (final (FigureSide side, FigureSide rest)
                    in <(FigureSide, FigureSide)>[
                      (body.left, start.left),
                      (body.right, start.right),
                    ]) ...<(Vector3, Vector3, double)>[
                  (
                    side.shoulder,
                    side.elbow,
                    _distance(rest.shoulder, rest.elbow),
                  ),
                  (side.elbow, side.wrist, _distance(rest.elbow, rest.wrist)),
                  (side.hip, side.knee, _distance(rest.hip, rest.knee)),
                  (side.knee, side.ankle, _distance(rest.knee, rest.ankle)),
                  (side.ankle, side.heel, _distance(rest.ankle, rest.heel)),
                  (side.ankle, side.ball, _distance(rest.ankle, rest.ball)),
                ],
                (body.pelvis, body.waist, _distance(start.pelvis, start.waist)),
                (body.waist, body.chest, _distance(start.waist, start.chest)),
                (body.chest, body.head, _distance(start.chest, start.head)),
              ]) {
            expect(_distance(a, b), closeTo(length, 1e-6));
          }
        }
      });

      test('nothing goes below the floor', () {
        for (final (FigureBody body, _) in moments) {
          for (final FigureSide side in <FigureSide>[body.left, body.right]) {
            for (final Vector3 point in <Vector3>[
              side.heel,
              side.ball,
              side.toe,
              side.knee,
              side.hand,
            ]) {
              expect(point.y, greaterThan(-0.001));
            }
          }
        }
      });

      test(
        'the coach counts the demonstration at its own pace',
        () async {
          final ExerciseSpec engine = exercise.engineSpec;
          final LiveExerciseCoach coach = LiveExerciseCoach(
            engine,
            LiveExerciseCoachConfig.fromTemplateJson(
              await library.templateFor(id),
            ),
          );
          final List<LiveExerciseRepetition> counted =
              <LiveExerciseRepetition>[];
          for (int ms = 0; ms < 25000; ms += 50) {
            final FigureMoment now = FigureMoment.at(
              Duration(milliseconds: ms),
              alternates: spec.alternates,
            );
            final feedback = coach.addFrame(
              PoseFrame(
                timestampMs: ms,
                landmarks: _landmarks(
                  spec.bodyAt(now.amount, otherSide: now.otherSide),
                ),
              ),
            );
            if (feedback != null) counted.add(feedback.repetition);
          }
          expect(counted, hasLength(4));
          expect(coach.withheldRepetitions, 0);
          // The figure shows about the range of the reference.
          for (final LiveExerciseRepetition repetition in counted) {
            expect(repetition.romPctOfReference, inInclusiveRange(70, 145));
          }
          if (engine.laterality == ExerciseLaterality.alternating) {
            expect(
              counted.map(
                (LiveExerciseRepetition repetition) => repetition.side,
              ),
              <String>['right', 'left', 'right', 'left'],
            );
          }
        },
        skip: id == 'seated_toe_lift'
            ? 'The engine measures the foot against the horizontal and not '
                  'against its own resting angle. A real ankle is higher than '
                  'the toes, so it counts nothing below 32 degrees.'
            : false,
      );
    });
  }

  test('a repetition holds, moves, holds, and returns', () {
    FigureMoment at(double seconds, {bool alternates = false}) =>
        FigureMoment.at(
          Duration(milliseconds: (seconds * 1000).round()),
          alternates: alternates,
        );
    expect(at(0), FigureMoment.start);
    expect(at(0.9).amount, 0);
    expect(at(2).amount, closeTo(0.5, 1e-9));
    expect(at(3.5).amount, 1);
    expect(at(3.5).isReturning, isFalse);
    expect(at(5).amount, closeTo(0.5, 1e-9));
    expect(at(5).isReturning, isTrue);
    expect(at(5).arrow, 0);
    expect(at(6), FigureMoment.start);
    // The other side follows, and then the first one again.
    expect(at(5, alternates: true).otherSide, isFalse);
    expect(at(7, alternates: true).otherSide, isTrue);
    expect(at(13, alternates: true).otherSide, isFalse);
  });
}

double _distance(Vector3 a, Vector3 b) => (a - b).length;

/// The landmarks that the pose model would return for [body]. It measures from
/// the pelvis, with y down and z away from the camera.
List<PoseLandmark> _landmarks(FigureBody body) {
  PoseLandmark at(Vector3 p) => PoseLandmark(
    position: Vector3(p.x, body.pelvis.y - p.y, body.pelvis.z - p.z),
    visibility: 1,
  );
  final List<PoseLandmark> marks = List<PoseLandmark>.filled(33, at(body.nose));
  for (final (FigureSide side, int offset) in <(FigureSide, int)>[
    (body.left, 0),
    (body.right, 1),
  ]) {
    for (final (int index, Vector3 point) in <(int, Vector3)>[
      (11, side.shoulder),
      (13, side.elbow),
      (15, side.wrist),
      (23, side.hip),
      (25, side.knee),
      (27, side.ankle),
      (29, side.heel),
      (31, side.toe),
    ]) {
      marks[index + offset] = at(point);
    }
  }
  return marks;
}
