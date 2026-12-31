import 'dart:convert';
import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';
import 'support/people.dart';

RoutineSession sessionOf(
  List<(String, int)> steps, {
  double limitS = 60,
  double? longestStepS,
}) =>
    RoutineSession(
      RoutineDefinition(
        routineId: 'test',
        routineVersion: 1,
        displayName: 'Test',
        steps: <RoutineStepDefinition>[
          for (final (String id, int target) in steps)
            RoutineStepDefinition(
              exerciseId: id,
              targetRepetitions: target,
              maximumDurationS: limitS,
            ),
        ],
      ),
      engineVersion: 'test',
      templateLoader: templateFor,
      longestStepS: longestStepS,
    );

List<PoseFrame> later(List<PoseFrame> frames, int ms) => <PoseFrame>[
      for (final PoseFrame frame in frames)
        PoseFrame(
          timestampMs: frame.timestampMs + ms,
          landmarks: frame.landmarks,
        ),
    ];

Map<String, Object?> stepOf(Map<String, Object?> evaluation, int index) =>
    (evaluation['steps']! as List<Object?>)[index]! as Map<String, Object?>;

void main() {
  test('an evaluation in between leaves the session unchanged', () {
    final List<PoseFrame> raises = perform(armRaise, const Person());
    final List<PoseFrame> bends = later(
      perform(elbowBend, const Person(range: 0.5)),
      raises.last.timestampMs + 6000,
    );
    Map<String, Object?> run({required bool asks}) {
      final RoutineSession session = sessionOf(
        <(String, int)>[(armRaise, 5), (elbowBend, 5)],
      )..start(-1);
      for (final PoseFrame frame in raises) {
        session.addFrame(frame);
        if (asks && (frame.timestampMs == 9000 || frame.timestampMs == 15000)) {
          final Map<String, Object?> soFar = session.evaluationSoFar();
          expect(stepOf(soFar, 0)['status'], stepEndedEarly);
          expect(
            stepOf(soFar, 0)['completed_repetitions'],
            session.currentCoach.completedRepetitions.length,
          );
          expect(stepOf(soFar, 1)['status'], stepNotStarted);
        }
      }
      expect(session.phase, RoutineSessionPhase.rest);
      if (asks) {
        final Map<String, Object?> soFar = session.evaluationSoFar();
        expect(stepOf(soFar, 0)['status'], stepCompleted);
        expect(stepOf(soFar, 1)['status'], stepNotStarted);
      }
      // Neither time nor a movement ends the rest.
      for (final PoseFrame frame in raises) {
        expect(
          session.addFrame(PoseFrame(
            timestampMs: frame.timestampMs + 600000,
            landmarks: frame.landmarks,
          )),
          isEmpty,
        );
      }
      expect(session.phase, RoutineSessionPhase.rest);
      session.startNextStep(bends.first.timestampMs - 1);
      bends.forEach(session.addFrame);
      expect(session.phase, RoutineSessionPhase.complete);
      expect(session.evaluationSoFar(), same(session.evaluation));
      return session.evaluation!;
    }

    expect(jsonEncode(run(asks: true)), jsonEncode(run(asks: false)));
  });

  test('a prompt is an event, and the result counts it', () {
    final RoutineSession session = sessionOf(<(String, int)>[(armRaise, 1)])
      ..start(-1);
    final List<RoutineSessionEvent> events = <RoutineSessionEvent>[
      for (final PoseFrame frame in perform(
        armRaise,
        const Person(repetitions: 1, holdS: 18, noise: 0),
      ))
        ...session.addFrame(frame),
    ];
    final RoutineCueIssued issued = events.whereType<RoutineCueIssued>().single;
    expect(issued.cue.kind, ExerciseCueKind.returnToStart);
    expect(
      events.indexOf(issued),
      lessThan(events.indexWhere(
          (RoutineSessionEvent event) => event is RoutineRepetitionScored)),
    );
    final Map<String, Object?> step = stepOf(session.evaluation!, 0);
    expect(step['completed_repetitions'], 1);
    expect(
      step['cues'],
      <Object?>[
        <String, Object?>{'code': 'return_to_start', 'count': 1},
      ],
    );
  });

  group('the time of a step', () {
    /// A repetition every five seconds up to [untilS], and then a rest.
    List<PoseFrame> moving(double untilS) => move(
          armRaise,
          seconds: 200,
          person: const Person(framesPerSecond: 10),
          height: (double s) {
            final double height =
                s > untilS ? 0 : (1 - math.cos(2 * math.pi * s / 5)) / 2;
            return (height, height);
          },
        );

    (int, String, List<int>) run(List<PoseFrame> frames) {
      final RoutineSession session = sessionOf(
        <(String, int)>[(armRaise, 99)],
        limitS: 60,
        longestStepS: 120,
      )..start(-1);
      final List<int> announced = <int>[];
      for (final PoseFrame frame in frames) {
        session.addFrame(frame);
        if (session.phase == RoutineSessionPhase.complete) {
          return (
            frame.timestampMs ~/ 1000,
            stepOf(session.evaluation!, 0)['status']! as String,
            announced,
          );
        }
        if (session.isEndingAt(frame.timestampMs)) {
          announced.add(frame.timestampMs ~/ 1000);
        }
      }
      fail('the step never ended');
    }

    test('ends for a person who has stopped, after an announcement', () {
      final (int endS, String status, List<int> announced) = run(moving(30));
      expect(endS, inInclusiveRange(63, 67));
      expect(status, stepTimeLimit);
      expect(announced.first, inInclusiveRange(48, 52));
    });

    test('goes on for a person who keeps moving, up to the longest time', () {
      final (int endS, _, List<int> announced) = run(moving(200));
      expect(endS, inInclusiveRange(120, 126));
      // Nobody can go on from here, so the end is announced to them as well.
      expect(announced.first, inInclusiveRange(105, 106));
    });
  });
}
