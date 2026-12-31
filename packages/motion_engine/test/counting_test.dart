import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/counting_table.dart';
import 'support/motion_fixtures.dart';
import 'support/people.dart';

/// Share of the real repetitions that count over several people.
double shareCounted(String exerciseId, Iterable<Person> people) {
  int counted = 0;
  int real = 0;
  for (final Person person in people) {
    counted += countedLive(exerciseId, perform(exerciseId, person));
    real += person.repetitions;
  }
  return counted / real;
}

/// [frames] with the points [moved] turned by [degrees] around their joint in
/// the forward direction. [level] scales the turn at each moment.
List<PoseFrame> turnForward(
  List<PoseFrame> frames,
  double degrees,
  Map<int, int> joints, {
  double Function(double s)? level,
}) =>
    <PoseFrame>[
      for (final PoseFrame frame in frames)
        () {
          final double angle = degrees *
              math.pi /
              180 *
              (level?.call(frame.timestampMs / 1000) ?? 1);
          final List<Vector3> points = <Vector3>[
            for (final PoseLandmark point in frame.landmarks!) point.position!,
          ];
          Vector3 turned(int point, Vector3 joint) {
            final Vector3 ray = points[point] - joint;
            return joint +
                Vector3(
                  ray.x,
                  ray.y * math.cos(angle) + ray.z * math.sin(angle),
                  -ray.y * math.sin(angle) + ray.z * math.cos(angle),
                );
          }

          return PoseFrame(
            timestampMs: frame.timestampMs,
            landmarks: <PoseLandmark>[
              for (int point = 0; point < 33; point += 1)
                PoseLandmark(
                  position: joints.containsKey(point)
                      ? turned(point, points[joints[point]!])
                      : points[point],
                  visibility: frame.landmarks![point].visibility,
                ),
            ],
          );
        }(),
    ];

/// Both arms around the shoulders, and both feet around the ankles.
const Map<int, int> arms = <int, int>{
  13: 11, 15: 11, 17: 11, 19: 11, 21: 11, //
  14: 12, 16: 12, 18: 12, 20: 12, 22: 12,
};
const Map<int, int> feet = <int, int>{29: 27, 31: 27, 30: 28, 32: 28};

/// The trunk with the head and the arms around one hip.
final Map<int, int> trunk = <int, int>{
  for (int point = 0; point < 23; point += 1) point: point.isOdd ? 23 : 24,
};

void main() {
  group('a repetition counts from the person\'s own rest', () {
    for (final String id in measuredExercises) {
      test('at any pace from half of the guide\'s range: $id', () {
        for (final double range in <double>[0.5, 0.7, 1, 1.2]) {
          expect(
            shareCounted(id, <Person>[
              for (final double pace in <double>[0.5, 1, 4])
                for (int seed = 1; seed <= 3; seed += 1)
                  Person(range: range, pace: pace, seed: seed),
            ]),
            inInclusiveRange(0.95, 1.05),
            reason: '$range of the range',
          );
        }
      });
    }

    test('mostly at 40 percent, and often at 25 percent', () {
      double share(double range) {
        double total = 0;
        for (final String id in measuredExercises) {
          total += shareCounted(id, <Person>[
            for (int seed = 1; seed <= 4; seed += 1)
              Person(range: range, pace: 2, seed: seed),
          ]);
        }
        return total / measuredExercises.length;
      }

      expect(share(0.4), inInclusiveRange(0.93, 1.02));
      expect(share(0.25), inInclusiveRange(0.55, 1));
    });
  });

  group('the live coach and the report count the same', () {
    const Map<String, Person> people = <String, Person>{
      'full range': Person(),
      'small range': Person(range: 0.4),
      'very small range': Person(range: 0.25),
      'small and slow': Person(range: 0.4, pace: 3),
      'quick': Person(pace: 0.5),
      'one weak side': Person(rightShare: 0.1),
      'a higher rest': Person(restsAt: 0.2),
      'gaps in the picture': Person(hiddenShare: 0.1),
      'a long hold': Person(holdS: 12, repetitions: 3),
      'tremor': Person(range: 0.4, tremorDeg: 5),
      'movement in steps': Person(isStepwise: true, pace: 2),
      'a restless picture': Person(noise: 2, range: 0.6),
    };
    for (final MapEntry<String, Person> entry in people.entries) {
      test('with ${entry.key}', () {
        for (final String id in measuredExercises) {
          final List<PoseFrame> frames =
              perform(id, entry.value.withSeed(id.length));
          expect(
            countedInReport(id, frames),
            countedLive(id, frames),
            reason: id,
          );
        }
      });
    }
  });

  test('gaps, a higher rest, and one weak arm do not lose repetitions', () {
    for (final Person person in const <Person>[
      Person(hiddenShare: 0.1),
      Person(restsAt: 0.2),
      Person(isStepwise: true, pace: 2),
      Person(tremorDeg: 5),
      Person(shakeDeg: 2),
    ]) {
      double total = 0;
      for (final String id in measuredExercises) {
        total += shareCounted(id, <Person>[
          for (int seed = 1; seed <= 3; seed += 1) person.withSeed(seed),
        ]);
      }
      expect(total / measuredExercises.length, inInclusiveRange(0.97, 1.03));
    }
    expect(
      shareCounted(armRaise, const <Person>[Person(rightShare: 0)]),
      1,
    );
  });

  group('nothing counts', () {
    int inOneMinute(String id, Person person, {double height = 0}) =>
        countedLive(
          id,
          move(
            id,
            seconds: 63.5,
            person: person,
            height: (double s) {
              final double sway = s < 3.5
                  ? 0
                  : height * (1 - math.cos(2 * math.pi * s / 2.5)) / 2;
              return (sway, sway);
            },
          ),
          waitMs: 3500,
        );

    test('while a person keeps still, trembles, or fidgets', () {
      // The legs of a person who sits point at the camera, which makes these
      // angles the most restless.
      const Set<String> restless = <String>{
        'seated_knee_extension',
        'seated_heel_raise',
        'sit_to_stand',
      };
      int inRestless = 0;
      for (final String id in measuredExercises) {
        int counted = inOneMinute(id, const Person(seed: 3), height: 0.08);
        for (final Person person in const <Person>[
          Person(seed: 3),
          Person(seed: 3, tremorDeg: 5, tremorHz: 4),
          Person(seed: 3, shakeDeg: 2),
        ]) {
          counted += inOneMinute(id, person);
        }
        if (restless.contains(id)) {
          inRestless += counted;
        } else {
          expect(counted, 0, reason: id);
        }
      }
      expect(inRestless, lessThanOrEqualTo(4), reason: 'in 12 minutes');
    });

    test('for a movement without a way back', () {
      for (final String id in measuredExercises) {
        final List<PoseFrame> frames = move(
          id,
          seconds: 20,
          height: (double s) {
            final double up =
                (1 - math.cos(math.pi * ((s - 2) / 2).clamp(0.0, 1.0))) / 2;
            return (up, 0);
          },
        );
        expect(countedLive(id, frames), 0, reason: id);
      }
    });
  });

  group('half of the way back is no repetition', () {
    // The person goes up once, turns around on the way back five times, and
    // then comes down. That is one repetition.
    int counted(double turnsAt) {
      int total = 0;
      for (final String id in measuredExercises) {
        for (final double periodS in <double>[3, 6]) {
          final double end = 4 + 5 * periodS;
          final List<PoseFrame> frames = move(
            id,
            seconds: end + 4,
            height: (double s) {
              double turn(double share) =>
                  (1 - math.cos(math.pi * share.clamp(0.0, 1.0))) / 2;
              final double height = s < 4
                  ? turn((s - 2) / 2)
                  : s < end
                      ? (1 + turnsAt) / 2 +
                          (1 - turnsAt) /
                              2 *
                              math.cos(2 * math.pi * (s - 4) / periodS)
                      : 1 - turn((s - end) / 2);
              return exerciseSpecById(id).laterality ==
                      ExerciseLaterality.bilateralSync
                  ? (height, height)
                  : (height, 0);
            },
          );
          total += countedLive(id, frames);
        }
      }
      return total;
    }

    test('when the person turns around at half of the way or before', () {
      final int sessions = 2 * measuredExercises.length;
      expect(counted(0.6), sessions);
      expect(counted(0.5), inInclusiveRange(sessions, sessions + 1));
    });
  });

  group('the countdown', () {
    test('teaches the coach how restless the picture is', () {
      const String id = 'seated_knee_extension';
      int without = 0;
      int with_ = 0;
      for (int seed = 1; seed <= 4; seed += 1) {
        final List<PoseFrame> frames = move(
          id,
          seconds: 63.5,
          person: Person(noise: 2, seed: seed),
          height: (_) => (0, 0),
        );
        without += countedLive(id, frames);
        with_ += countedLive(id, frames, waitMs: 3500);
      }
      expect(with_, lessThan(without / 2));
    });

    test('does not cost a repetition', () {
      for (final String id in measuredExercises) {
        final List<PoseFrame> frames =
            perform(id, const Person(range: 0.6, waitS: 4));
        expect(countedLive(id, frames, waitMs: 3500), 5, reason: id);
      }
    });

    test('accepts a person who moves in it', () {
      // The arm that started the exercise is still on its way down.
      final List<PoseFrame> frames = move(
        armRaise,
        seconds: 34,
        height: (double s) {
          final double height = s < 2
              ? 0.6 * (1 + math.cos(math.pi * s / 2)) / 2
              : s < 4
                  ? 0
                  : 0.5 * (1 - math.cos(2 * math.pi * (s - 4) / 6)) / 2;
          return (height, height);
        },
      );
      expect(countedLive(armRaise, frames, waitMs: 3500), 5);
    });
  });

  group('another part of the body may move', () {
    test('when a person bends forward all the time', () {
      for (final String id in <String>[
        armRaise,
        elbowBend,
        'seated_knee_extension',
        'standing_knee_flexion',
      ]) {
        final List<PoseFrame> frames =
            turnForward(perform(id, const Person()), 25, trunk);
        expect(countedLive(id, frames), 5, reason: id);
      }
    });

    test('when the arms swing during a leg exercise', () {
      for (final String id in <String>[
        'seated_knee_extension',
        'standing_hip_flexion',
        'standing_knee_flexion',
      ]) {
        final List<PoseFrame> frames = turnForward(
          perform(id, const Person()),
          40,
          arms,
          level: (double s) => math.sin(2 * math.pi * s / 3).abs(),
        );
        expect(countedLive(id, frames), 5, reason: id);
      }
    });
  });

  test('toe lifts count from feet that point down', () {
    for (final double restDeg in <double>[-40, -20, 0, 15]) {
      final List<PoseFrame> frames =
          turnForward(perform(toeLift, const Person()), restDeg, feet);
      expect(countedLive(toeLift, frames), 5, reason: '$restDeg degrees');
    }
  });

  group('the end of an exercise', () {
    /// One full repetition, and a second one that stops on its way back.
    List<PoseFrame> stoppedAt(double share) => move(
          armRaise,
          seconds: 9 + 2 * share,
          person: const Person(noise: 0),
          height: (double s) {
            final double height =
                s < 1 ? 0 : (1 - math.cos(math.pi * (s - 1) / 2.5)) / 2;
            return (height, height);
          },
        );

    test('keeps a repetition that is nearly back', () {
      // The second top is at 8.5 seconds and the next rest at 11.
      expect(countedLive(armRaise, stoppedAt(0.7)), 2);
      expect(countedInReport(armRaise, stoppedAt(0.7)), 2);
    });

    test('drops a repetition that has only begun its way back', () {
      expect(countedLive(armRaise, stoppedAt(0.1)), 1);
      expect(countedInReport(armRaise, stoppedAt(0.1)), 1);
    });
  });
}
