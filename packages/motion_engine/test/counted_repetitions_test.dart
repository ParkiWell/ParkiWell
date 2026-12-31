import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';

/// [frames] with nobody in view for [before] seconds ahead of them and
/// [after] seconds behind them, as when someone films alone.
List<PoseFrame> walking(
  List<PoseFrame> frames, {
  int before = 0,
  int after = 0,
}) {
  final int offset = before * 1000;
  final int end = offset + frames.last.timestampMs;
  return <PoseFrame>[
    for (int t = 0; t < offset; t += 33)
      PoseFrame(timestampMs: t, landmarks: null),
    for (final PoseFrame frame in frames)
      PoseFrame(
        timestampMs: offset + frame.timestampMs,
        landmarks: frame.landmarks,
      ),
    for (int t = end + 33; t < end + after * 1000; t += 33)
      PoseFrame(timestampMs: t, landmarks: null),
  ];
}

List<PoseFrame> raises(int count) =>
    armRaises(List<ArmRep>.filled(count, const ArmRep()));

SessionReport reportOn(List<PoseFrame> frames, {String id = armRaise}) =>
    buildSessionReport(
      compareToReference(frames: frames, template: templateFor(id)),
    );

RoutineSession routineOf(List<(String, int)> steps, {double limit = 60}) =>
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
              maximumDurationS: limit,
            ),
        ],
      ),
      engineVersion: 'test',
      templateLoader: templateFor,
    )..start(-1);

List<Map<String, Object?>> stepsOf(RoutineSession session) =>
    (session.evaluation!['steps']! as List<Object?>)
        .cast<Map<String, Object?>>();

Map<String, Object?> overallOf(RoutineSession session) =>
    session.evaluation!['overall']! as Map<String, Object?>;

List<Object?> focusOf(RoutineSession session) =>
    (session.evaluation!['summary']! as Map<String, Object?>)['focus_areas']!
        as List<Object?>;

void main() {
  group('A walk to and from the phone', () {
    for (final (int count, int seconds) in <(int, int)>[
      (1, 6),
      (2, 4),
      (3, 6),
      (4, 8),
    ]) {
      test('does not remove $count repetitions', () {
        final List<PoseFrame> frames =
            walking(raises(count), before: seconds, after: seconds);
        final SessionReport report = reportOn(frames);
        expect(report.repetitions, hasLength(count));
      });
    }

    test('leaves the confidence of the exercise itself alone', () {
      final MovementComparison comparison = compareToReference(
        frames: walking(raises(4), before: 6, after: 6),
        template: templateFor(armRaise),
      );
      expect(comparison.coverage, greaterThan(0.99));
      expect(comparison.confidence, ConfidenceLevel.high);
    });

    test('does not count someone who only passes the camera', () {
      final List<PoseFrame> frames = walking(raises(1).take(8).toList());
      final SessionReport report = reportOn(frames);
      expect(report.hasMeasurements, isFalse);
    });
  });

  group('a stop of the session', () {
    MovementComparison compare(
      List<PoseFrame> frames, [
      List<RecordingBreak> breaks = const <RecordingBreak>[],
    ]) =>
        compareToReference(
          frames: frames,
          template: templateFor(armRaise),
          breaks: breaks,
        );
    final List<PoseFrame> whole = raises(3);
    final List<RepetitionComparison> all = compare(whole).repetitions;

    test('ends the movement under way, although no frame is missing', () {
      // The recording is held at the top of the second repetition and goes on
      // when the person is back at rest.
      final int topMs = all[1].peakMs;
      final int restMs = all[1].endMs + 400;
      final List<PoseFrame> held = <PoseFrame>[
        for (final PoseFrame frame in whole)
          if (frame.timestampMs <= topMs)
            frame
          else if (frame.timestampMs > restMs)
            PoseFrame(
              timestampMs: frame.timestampMs - restMs + topMs,
              landmarks: frame.landmarks,
            ),
      ];
      expect(compare(held).countedRepetitions, 3);
      for (final int lengthMs in <int>[1, 40, 400]) {
        expect(
          compare(held, <RecordingBreak>[
            (afterMs: topMs, untilMs: topMs + lengthMs),
          ]).countedRepetitions,
          2,
          reason: 'a stop of $lengthMs ms',
        );
      }
    });

    test('between two repetitions takes nothing away', () {
      final int restMs = all[1].endMs + 600;
      expect(
        compare(whole, <RecordingBreak>[
          (afterMs: restMs, untilMs: restMs + 40),
        ]).countedRepetitions,
        3,
      );
    });

    test('at the end does not count a movement that was nearly back', () {
      final int stopMs = all.last.endMs - 100;
      final List<PoseFrame> cut = <PoseFrame>[
        for (final PoseFrame frame in whole)
          if (frame.timestampMs <= stopMs) frame,
      ];
      expect(compare(cut).countedRepetitions, 3);
      expect(
        compare(cut, <RecordingBreak>[
          (afterMs: stopMs, untilMs: stopMs + 60000),
        ]).countedRepetitions,
        2,
      );
    });
  });

  test('a long absence between repetitions gives an approximate result', () {
    final SessionReport report = reportOn(
      armRaises(
        List<ArmRep>.filled(5, const ArmRep()),
        visibleAt: (int t) => t < 13000 || t > 25800,
      ),
    );
    expect(report.repetitions, hasLength(3));
    expect(report.confidence, ConfidenceLevel.partial);
    expect(report.confidenceReason,
        contains("couldn't follow all of your movements"));
  });

  test('a camera that is too slow still gives no result', () {
    final SessionReport report = reportOn(
      armRaises(
        List<ArmRep>.filled(5, const ArmRep()),
        framesPerSecond: 6,
      ),
    );
    expect(report.confidence, ConfidenceLevel.insufficient);
    expect(report.hasMeasurements, isFalse);
  });

  group('A routine exercise', () {
    test('keeps its repetitions when the start was out of view', () {
      final RoutineSession session = routineOf(<(String, int)>[(armRaise, 3)]);
      for (final PoseFrame frame in walking(raises(3), before: 6)) {
        session.addFrame(frame);
      }
      final Map<String, Object?> step = stepsOf(session).single;
      expect(step['completed_repetitions'], 3);
      expect(step['assessed'], isTrue);
      expect(step['status'], 'completed');
      expect(step['reason_codes'], contains(reasonLowCoverage));
      expect(step['score'], isNotNull);
      expect(focusOf(session), contains(focusVisibility));
    });

    test('scores the mean of its repetitions, as a report does', () {
      final List<PoseFrame> frames = armRaises(
        List<ArmRep>.filled(3, const ArmRep(sideLean: 16)),
      );
      final RoutineSession session = routineOf(<(String, int)>[(armRaise, 3)]);
      frames.forEach(session.addFrame);
      final Map<String, Object?> step = stepsOf(session).single;
      final List<double> scores = <double>[
        for (final Object? rep in step['repetitions']! as List<Object?>)
          ((rep! as Map<String, Object?>)['score']!
              as Map<String, Object?>)['overall']! as double,
      ];
      final double mean =
          scores.reduce((double a, double b) => a + b) / scores.length;
      expect(
        (step['score']! as Map<String, Object?>)['overall'],
        closeTo(mean, 1e-9),
      );
      expect(overallOf(session)['score'], closeTo(mean, 1e-9));
      expect(mean, lessThan(90));
    });

    test('is not marked down for stopping early', () {
      final RoutineSession session = routineOf(<(String, int)>[(armRaise, 5)]);
      raises(3).forEach(session.addFrame);
      session.finishEarly();
      final Map<String, Object?> step = stepsOf(session).single;
      expect(step['status'], 'ended_early');
      expect(
        (step['score']! as Map<String, Object?>)['overall'],
        greaterThan(95),
      );
    });
  });

  test('a score needs three repetitions and a measured reference', () {
    expect(movementMatchScore(<double>[90, 100], isMeasured: true), isNull);
    expect(movementMatchScore(<double>[90, 100, 80], isMeasured: true), 90);
    expect(movementMatchScore(<double>[90, 100, 80], isMeasured: false), null);

    expect(reportOn(raises(2)).score, isNull);
    expect(reportOn(raises(3)).score, greaterThan(95));
    const String march = 'seated_alternating_march';
    expect(reportOn(analytic(march), id: march).score, isNull);
    expect(reportOn(analytic(march), id: march).hasMeasurements, isTrue);
  });

  group('A routine that ends early', () {
    RoutineSession session() {
      final RoutineSession session = routineOf(<(String, int)>[
        (armRaise, 3),
        (forwardReach, 3),
        (elbowBend, 3),
        ('seated_alternating_march', 4),
      ]);
      int last = 0;
      for (final PoseFrame frame in raises(3)) {
        last = frame.timestampMs;
        session.addFrame(frame);
        if (session.phase == RoutineSessionPhase.rest) break;
      }
      session.startNextStep(last);
      for (int index = 1; index < 10; index += 1) {
        session.addFrame(
          PoseFrame(
            timestampMs: last + 33 * index,
            landmarks: raises(1).first.landmarks,
          ),
        );
      }
      session
        ..skipStep()
        ..startNextStep(last + 401)
        ..addFrame(
          PoseFrame(
            timestampMs: last + 433,
            landmarks: raises(1).first.landmarks,
          ),
        )
        ..finishEarly();
      return session;
    }

    test('tells every planned exercise apart', () {
      expect(
        stepsOf(session()).map((Map<String, Object?> step) => step['status']),
        <String>['completed', 'skipped', 'ended_early', 'not_started'],
      );
      expect(overallOf(session())['total_steps'], 4);
      expect(overallOf(session())['assessed_steps'], 1);
      expect(stepsOf(session()).last['reason_codes'], isEmpty);
    });

    test('gives no camera advice to someone who was in view', () {
      expect(focusOf(session()), isNot(contains(focusVisibility)));
    });
  });

  test('an exercise that runs out of time says so', () {
    final RoutineSession session =
        routineOf(<(String, int)>[(armRaise, 5)], limit: 14);
    raises(3).forEach(session.addFrame);
    expect(stepsOf(session).single['status'], 'time_limit');
  });

  group('Advice stays within the measurement', () {
    List<String> codes(SessionReport report) => <String>[
          for (final ReportFocus focus in report.focusPoints) focus.code
        ];
    SessionReport arms(int count, double left, double right) => reportOn(
          armRaises(
            List<ArmRep>.filled(count, ArmRep(left: left, right: right)),
          ),
        );

    test('about sides only with four repetitions and a clear difference', () {
      expect(codes(arms(4, 80, 60)), isNot(contains('sides')));
      expect(codes(arms(3, 90, 50)), isNot(contains('sides')));
      final SessionReport clear = arms(4, 90, 50);
      expect(codes(clear), contains('sides'));
      final String text = clear.focusPoints
          .singleWhere((ReportFocus focus) => focus.code == 'sides')
          .suggestion;
      expect(text, contains('In this session'));
      expect(text, contains('try moving both arms about the same amount'));
      expect(text, isNot(contains('suits your')));
    });

    test('says nothing about a small difference between sides', () {
      final SessionReport report = arms(3, 80, 60);
      expect(
        report.sections.where(
          (ReportSection section) => section.kind == ReportSectionKind.sides,
        ),
        isEmpty,
      );
    });

    List<ArmRep> fading(List<double> sizes) => <ArmRep>[
          for (final double size in sizes) ArmRep(left: size, right: size),
        ];

    test('about a fading range only when it is clear', () {
      expect(
        codes(reportOn(armRaises(fading(<double>[90, 88, 78, 76])))),
        isNot(contains('sequence')),
      );
      expect(
        codes(reportOn(armRaises(fading(<double>[110, 100, 64])))),
        isNot(contains('sequence')),
      );
      expect(
        codes(reportOn(armRaises(fading(<double>[110, 108, 66, 62])))),
        contains('sequence'),
      );
    });

    test('asks for no more range than the person usually reaches', () {
      final MovementComparison comparison = compareToReference(
        frames: armRaises(fading(<double>[45, 45, 45, 45])),
        template: templateFor(armRaise),
      );
      final double usual = comparison.rangeRatio! * comparison.reference.romDeg;
      expect(codes(buildSessionReport(comparison)), contains('range'));
      expect(
        codes(
          buildSessionReport(
            comparison,
            usualRomDeg: usual * 1.08,
          ),
        ),
        isNot(contains('range')),
      );
      expect(
        codes(
          buildSessionReport(
            comparison,
            usualRomDeg: usual * 1.3,
          ),
        ),
        contains('range'),
      );
    });
  });
}
