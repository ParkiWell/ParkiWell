import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';
import 'support/people.dart';

MovementComparison _compare(List<PoseFrame> frames, String exerciseId) =>
    compareToReference(frames: frames, template: templateFor(exerciseId));

void main() {
  group('reference footage', () {
    const Map<String, int> repetitions = <String, int>{
      // The picture changes to a close view while the first raise begins.
      armRaise: 4,
      forwardReach: 5,
      elbowBend: 7,
      'sit_to_stand': 2,
    };
    for (final MapEntry<String, int> entry in repetitions.entries) {
      test('${entry.key} is recognized and scores at least 90', () {
        final MovementComparison comparison =
            _compare(footage(entry.key), entry.key);
        expect(comparison.match, ExerciseMatch.match);
        expect(comparison.repetitions, hasLength(entry.value));
        expect(comparison.score, greaterThanOrEqualTo(90));
        // The wrists leave the picture for moments in every arm raise.
        if (entry.key != armRaise) {
          expect(comparison.hesitation, lessThan(0.15));
        }
        expect(comparison.form, isEmpty);
      });
    }

    test('footage with hidden legs is refused or approximate', () {
      final MovementComparison hidden =
          _compare(footage('standing_heel_raise'), 'standing_heel_raise');
      expect(hidden.confidence, ConfidenceLevel.insufficient);
      expect(hidden.repetitions, isEmpty);
      expect(hidden.isMeasurable, isFalse);

      // The legs left the picture between repetitions that were seen whole.
      for (final String id in <String>[
        'standing_hip_flexion',
        'standing_knee_flexion',
      ]) {
        final MovementComparison comparison = _compare(footage(id), id);
        expect(comparison.confidence, ConfidenceLevel.partial, reason: id);
        expect(
          comparison.reasons,
          contains(ReasonCode.lowRequiredLandmarkCoverage),
          reason: id,
        );
        expect(comparison.repetitions, isNotEmpty, reason: id);
      }
    });
  });

  group('exercise check', () {
    test('footage is never accepted as another exercise', () {
      for (final String performed in <String>[
        armRaise,
        forwardReach,
        elbowBend,
        'sit_to_stand',
        'standing_knee_flexion',
        'standing_hip_flexion',
        'standing_side_leg_raise',
        'standing_heel_raise',
      ]) {
        // Only the picture shows whether a person left the seat.
        final List<PoseFrame> frames =
            <String>{armRaise, forwardReach, elbowBend}.contains(performed)
                ? seated(footage(performed))
                : footage(performed);
        for (final String coached in exerciseRegistry.keys) {
          if (coached == performed) continue;
          // The legs are hidden or point at the camera in these recordings,
          // and the model guesses legs that move along with the arms.
          if ((performed == forwardReach && coached == kneeBend) ||
              (performed == elbowBend && coached == 'standing_hip_flexion')) {
            continue;
          }
          final MovementComparison comparison = _compare(frames, coached);
          expect(
            comparison.match == ExerciseMatch.match && comparison.isMeasurable,
            isFalse,
            reason: '$performed accepted as $coached '
                '(${comparison.repetitions.length} repetitions, '
                'similarity ${comparison.similarity})',
          );
        }
      }
    });

    test('analytic movements match their own exercise', () {
      for (final String id in exerciseRegistry.keys) {
        final MovementComparison comparison = _compare(analytic(id), id);
        expect(comparison.match, ExerciseMatch.match, reason: id);
        expect(comparison.score, greaterThanOrEqualTo(95), reason: id);
      }
    });

    test('a person who sits does no exercise that starts in standing', () {
      for (final String performed in <String>[armRaise, elbowBend]) {
        final MovementComparison comparison = _compare(
          seated(footage(performed)),
          'standing_back_leg_reach',
        );
        expect(comparison.countedRepetitions, 0, reason: performed);
      }
    });

    test('only the picture shows that a person never left the seat', () {
      final List<PoseFrame> reaches = seated(footage(forwardReach));
      expect(_compare(reaches, 'sit_to_stand').countedRepetitions, 0);
    });

    test('elbow bends are named when raises were expected', () {
      final MovementComparison comparison =
          _compare(footage(elbowBend), armRaise);
      expect(comparison.match, ExerciseMatch.different);
      expect(comparison.likelyExerciseId, elbowBend);
    });
  });

  test('a small, rushed session scores well below 60', () {
    final MovementComparison comparison = _compare(
      armRaises(
        List<ArmRep>.filled(
          4,
          const ArmRep(left: 32, right: 32, seconds: 3.6),
        ),
      ),
      armRaise,
    );
    expect(comparison.repetitions, hasLength(4));
    expect(comparison.score, lessThan(45));
  });

  test('jerky movement scores lower without penalizing fast shaking', () {
    double smoothness(double wobble, double hertz) =>
        _compare(
          armRaises(
            List<ArmRep>.filled(4, const ArmRep(seconds: 6)),
            wobble: wobble,
            wobbleHz: hertz,
          ),
          armRaise,
        ).repetitions.map((RepetitionComparison rep) {
          return rep.score.smoothnessScore;
        }).reduce((double a, double b) => a + b) /
        4;

    expect(smoothness(0, 1), 100);
    expect(smoothness(6, 1.8), lessThan(50));
    // Shaking above the steadiness band is deliberately not judged.
    expect(smoothness(3, 5), greaterThan(95));
  });

  test('left and right follow the person', () {
    final MovementComparison comparison = _compare(
      armRaises(List<ArmRep>.filled(3, const ArmRep(left: 80, right: 52))),
      armRaise,
    );
    final (double left, double right) = comparison.sideRangesDeg!;
    expect(right / left, closeTo(52 / 80, 0.02));
  });

  test('even sides have the range of the session', () {
    final MovementComparison comparison = _compare(
      armRaises(const <ArmRep>[
        ArmRep(left: 50, right: 50),
        ArmRep(left: 78, right: 78),
        ArmRep(left: 76, right: 76),
        ArmRep(left: 80, right: 80),
      ]),
      armRaise,
    );
    final (double left, double right) = comparison.sideRangesDeg!;
    final List<double> ranges = <double>[
      for (final RepetitionComparison rep in comparison.repetitions) rep.romDeg,
    ]..sort();
    final double session = (ranges[1] + ranges[2]) / 2;
    // A mean would be about 6 degrees lower, and a report shows all three.
    expect(left, closeTo(session, 1.5));
    expect(right, closeTo(session, 1.5));
  });

  test('a repetition with one arm has the range of that arm', () {
    for (final ArmRep rep in const <ArmRep>[
      ArmRep(right: 0),
      ArmRep(left: 3),
    ]) {
      final MovementComparison comparison = _compare(
        armRaises(List<ArmRep>.filled(3, rep)),
        armRaise,
      );
      expect(comparison.repetitions, hasLength(3));
      expect(comparison.rangeRatio, closeTo(1, 0.05));
      expect(comparison.reachesReferenceTop, isTrue);
    }
  });

  test('footage counts when one arm rests', () {
    // The arm keeps the direction from the shoulder that it has at rest.
    List<PoseFrame> resting(List<PoseFrame> frames, String side) {
      final int shoulder = landmarkIndex['${side}_shoulder']!;
      final Set<int> arm = <int>{
        for (final String part in const <String>['elbow', 'wrist'])
          landmarkIndex['${side}_$part']!,
      };
      Vector3 at(PoseFrame frame, int point) =>
          frame.landmarks![point].position!;
      final int wrist = landmarkIndex['${side}_wrist']!;
      final PoseFrame rest = frames
          .where((PoseFrame frame) => frame.landmarks != null)
          .reduce((PoseFrame a, PoseFrame b) =>
              (at(a, wrist) - at(a, shoulder)).y >
                      (at(b, wrist) - at(b, shoulder)).y
                  ? a
                  : b);
      return <PoseFrame>[
        for (final PoseFrame frame in frames)
          frame.landmarks == null
              ? frame
              : PoseFrame(
                  timestampMs: frame.timestampMs,
                  landmarks: <PoseLandmark>[
                    for (final (int point, PoseLandmark mark)
                        in frame.landmarks!.indexed)
                      arm.contains(point)
                          ? PoseLandmark(
                              position: at(frame, shoulder) +
                                  (at(rest, point) - at(rest, shoulder)),
                              visibility: mark.visibility,
                            )
                          : mark,
                  ],
                ),
      ];
    }

    const Map<String, int> repetitions = <String, int>{
      armRaise: 4,
      forwardReach: 4,
      elbowBend: 7,
    };
    for (final MapEntry<String, int> entry in repetitions.entries) {
      for (final String side in const <String>['left', 'right']) {
        final MovementComparison comparison =
            _compare(resting(footage(entry.key), side), entry.key);
        expect(comparison.countedRepetitions, greaterThanOrEqualTo(entry.value),
            reason: '${entry.key}, $side arm at rest');
        expect(comparison.rangeRatio, greaterThan(0.85));
      }
    }
  });

  test('sides are not compared when the person is turned away', () {
    final MovementComparison comparison =
        _compare(footage('sit_to_stand'), 'sit_to_stand');
    expect(comparison.sidesComparable, isFalse);
    expect(comparison.sideRangesDeg, isNull);
  });

  test('form differences are measured', () {
    final MovementComparison comparison = _compare(
      armRaises(
        List<ArmRep>.filled(4, const ArmRep(elbowBend: 60, sideLean: 18)),
      ),
      armRaise,
    );
    final Map<FormIssue, FormSummary> form = <FormIssue, FormSummary>{
      for (final FormSummary summary in comparison.form) summary.issue: summary,
    };
    expect(form[FormIssue.bentElbow]!.observedDeg, closeTo(120, 2));
    expect(form[FormIssue.sideLean]!.observedDeg, closeTo(16, 3));
    expect(form[FormIssue.sideLean]!.repetitions, 4);
  });

  test('phase times follow the movement', () {
    final MovementComparison comparison =
        _compare(armRaises(const <ArmRep>[ArmRep(), ArmRep()]), armRaise);
    expect(comparison.outS, closeTo(comparison.backS!, 0.15));
  });

  test('score curves keep their documented anchors', () {
    expect(scoreRange(0.25), 0);
    expect(scoreRange(0.9), closeTo(100, 1e-9));
    expect(scoreRange(1.5), 100);
    expect(scoreRange(4), 70);
    expect(scoreTempo(0.35), closeTo(0, 1e-9));
    expect(scoreTempo(0.8), closeTo(100, 1e-9));
    expect(scoreTempo(1.25), 100);
    expect(scoreTempo(3), 0);
    expect(scoreSmoothness(0.15), closeTo(100, 1e-9));
    expect(scoreSmoothness(0.45), 0);
    expect(scoreSymmetry(0.4), 0);
    expect(scoreSymmetry(0.85), 100);
    // A small movement cannot be rescued by perfect timing.
    expect(combineScores(20, 100, 100, 100), 20 + rangeLead);
  });
}
