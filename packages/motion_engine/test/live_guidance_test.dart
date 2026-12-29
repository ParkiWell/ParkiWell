import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';

final class _Run {
  final List<LiveExerciseRepetition> repetitions = <LiveExerciseRepetition>[];

  /// Every cue with the time it was issued.
  final List<(int, LiveExerciseCue)> cues = <(int, LiveExerciseCue)>[];
  late final LiveExerciseCoach coach;

  List<ExerciseCueKind> get kinds => <ExerciseCueKind>[
        for (final (_, LiveExerciseCue cue) in cues) cue.kind,
      ];
  List<String> get texts => <String>[
        for (final (_, LiveExerciseCue cue) in cues) cue.text,
      ];
}

_Run _coach(
  List<PoseFrame> frames,
  String exerciseId, {
  void Function(LiveMotionState)? onFrame,
}) {
  final LiveExerciseCoach coach = LiveExerciseCoach(
    exerciseSpecById(exerciseId),
    LiveExerciseCoachConfig.fromTemplateJson(templateFor(exerciseId)),
  );
  final _Run run = _Run()..coach = coach;
  for (final PoseFrame frame in frames) {
    final LiveExerciseDecision? decision = coach.addFrame(frame);
    if (decision != null) run.repetitions.add(decision.repetition);
    if (decision?.cue ?? coach.inProgressCue case final LiveExerciseCue cue) {
      run.cues.add((frame.timestampMs, cue));
    }
    onFrame?.call(coach.motion);
  }
  return run;
}

List<ArmRep> _reps(int count, ArmRep rep) => List<ArmRep>.filled(count, rep);

void main() {
  test('a short dropout keeps the repetition and a long one ends it', () {
    int counted(int gapMs) => _coach(
          armRaises(
            _reps(2, const ArmRep()),
            visibleAt: (int t) => !(t > 2600 && t < 2600 + gapMs),
          ),
          armRaise,
        ).repetitions.length;

    expect(counted(0), 2);
    expect(counted(250), 2);
    expect(counted(700), 1);
  });

  test('a repetition after a long dropout keeps its full range', () {
    final _Run run = _coach(
      armRaises(
        _reps(3, const ArmRep()),
        visibleAt: (int t) => !(t > 3400 && t < 4400),
      ),
      armRaise,
    );
    expect(run.repetitions, hasLength(2));
    for (final LiveExerciseRepetition rep in run.repetitions) {
      expect(rep.romPctOfReference, greaterThan(95));
    }
  });

  test('one misplaced frame does not end a repetition', () {
    final List<PoseFrame> frames = armRaises(_reps(1, const ArmRep()));
    frames[90] = PoseFrame(
      timestampMs: frames[90].timestampMs,
      landmarks: <PoseLandmark>[
        for (final PoseLandmark point in frames[90].landmarks!)
          PoseLandmark(
            position: point.position! + Vector3(2, point.position!.x * 9, 1),
            visibility: 1,
          ),
      ],
    );
    expect(_coach(frames, armRaise).repetitions, hasLength(1));
  });

  test('a different movement is neither counted nor praised', () {
    for (final (String performed, String coached, bool noticed)
        in <(String, String, bool)>[
      (armRaise, forwardReach, true),
      // These stay below the size that counts, so there is nothing to withhold.
      (elbowBend, armRaise, false),
      (forwardReach, elbowBend, false),
      (forwardReach, 'seated_alternating_march', false),
    ]) {
      final _Run run = _coach(footage(performed), coached);
      expect(run.repetitions, isEmpty, reason: '$performed as $coached');
      expect(run.kinds, isNot(contains(ExerciseCueKind.positive)));
      if (noticed) {
        expect(run.coach.withheldRepetitions, greaterThan(0));
        expect(run.kinds, contains(ExerciseCueKind.differentMovement));
      }
    }
  });

  test('settling into position is not called a different movement', () {
    for (final String exerciseId in <String>[
      elbowBend,
      'standing_side_leg_raise',
    ]) {
      final _Run run = _coach(footage(exerciseId), exerciseId);
      expect(run.coach.withheldRepetitions, 1, reason: exerciseId);
      expect(run.kinds, isNot(contains(ExerciseCueKind.differentMovement)));
    }
  });

  test('leaning and bent elbows are named and lower the score', () {
    final _Run leaning = _coach(
      armRaises(_reps(3, const ArmRep(sideLean: 25))),
      armRaise,
    );
    expect(leaning.kinds.first, ExerciseCueKind.sideLean);
    expect(leaning.repetitions.first.score.overall, lessThan(90));

    final _Run bent = _coach(
      armRaises(_reps(3, const ArmRep(elbowBend: 70))),
      armRaise,
    );
    expect(bent.kinds.first, ExerciseCueKind.straighterElbows);
    expect(bent.repetitions.first.score.overall, lessThan(90));
  });

  test('an idle side outranks the size of the movement', () {
    final _Run run =
        _coach(armRaises(_reps(2, const ArmRep(right: 2))), armRaise);
    expect(run.kinds.first, ExerciseCueKind.bothSides);
    expect(run.repetitions.first.score.overall, lessThan(60));
  });

  test('a correction that has to wait is replaced by silence', () {
    final _Run run = _coach(
      armRaises(_reps(3, const ArmRep(left: 36, right: 36))),
      armRaise,
    );
    expect(run.kinds, <ExerciseCueKind>[ExerciseCueKind.amplitude]);

    // Later on, the coach encourages without claiming that anything was good.
    final _Run longer = _coach(
      armRaises(_reps(6, const ArmRep(left: 36, right: 36))),
      armRaise,
    );
    expect(longer.texts, contains('Keep going at your own pace.'));
    expect(longer.texts, isNot(contains('Repetition counted.')));
  });

  test('improvement is praised for what changed', () {
    final _Run run = _coach(
      armRaises(<ArmRep>[
        const ArmRep(left: 36, right: 36),
        const ArmRep(left: 38, right: 38),
        const ArmRep(),
      ]),
      armRaise,
    );
    expect(run.texts.last, 'Your range of motion increased.');
  });

  test('the biggest repetition so far is recognized', () {
    final _Run run = _coach(
      armRaises(<ArmRep>[
        for (final double size in <double>[58, 59, 60, 59, 60, 74])
          ArmRep(left: size, right: size),
      ]),
      armRaise,
    );
    expect(run.texts.last, 'Your largest range of motion yet.');
  });

  test('standing still gets an invitation after eight seconds', () {
    final List<PoseFrame> still = <PoseFrame>[
      for (int t = 0; t < 45000; t += 33)
        PoseFrame(timestampMs: t, landmarks: seatedPose()),
    ];
    final _Run run = _coach(still, armRaise);
    expect(run.repetitions, isEmpty);
    expect(run.cues.first.$1, inInclusiveRange(8000, 8100));
    expect(run.kinds.toSet(), <ExerciseCueKind>{ExerciseCueKind.readyToStart});
    expect(run.cues, hasLength(2));
  });

  test('tiny and rushed attempts are answered', () {
    final _Run tiny = _coach(
      armRaises(_reps(4, const ArmRep(left: 14, right: 14, seconds: 3))),
      armRaise,
    );
    expect(tiny.repetitions, isEmpty);
    expect(tiny.kinds, contains(ExerciseCueKind.amplitude));

    final _Run rushed = _coach(
      armRaises(_reps(3, const ArmRep(seconds: 1.5))),
      armRaise,
    );
    expect(rushed.repetitions, isEmpty);
    expect(rushed.kinds.first, ExerciseCueKind.slowerPace);
  });

  test('leaning to one side only prompts the other side', () {
    const String lean = 'seated_lateral_trunk_lean';
    // The analytic leans alternate. Two copies of the first one repeat a side.
    final List<PoseFrame> cycle = analytic(lean).take(155).toList();
    final List<PoseFrame> frames = <PoseFrame>[
      for (int copy = 0; copy < 5; copy += 1)
        for (final PoseFrame frame in cycle)
          PoseFrame(
            timestampMs:
                copy * (cycle.last.timestampMs + 33) + frame.timestampMs,
            landmarks: frame.landmarks,
          ),
    ];
    final _Run run = _coach(frames, lean);
    expect(
      run.repetitions.map((LiveExerciseRepetition rep) => rep.side).toSet(),
      hasLength(1),
    );
    expect(run.kinds, contains(ExerciseCueKind.alternation));
  });

  test('progress and the reference target describe the movement', () {
    double highest = 0;
    double highestTarget = 0;
    final List<double> phases = <double>[];
    _coach(
      armRaises(_reps(1, const ArmRep())),
      armRaise,
      onFrame: (LiveMotionState state) {
        expect(state.progress, greaterThanOrEqualTo(0));
        expect(state.referencePhase, inInclusiveRange(0, 1));
        expect(state.referenceProgress, inInclusiveRange(0, 1));
        if (state.progress > highest) highest = state.progress;
        if (state.referenceProgress > highestTarget) {
          highestTarget = state.referenceProgress;
        }
        if (state.phase != LiveExercisePhase.idle) {
          phases.add(state.referencePhase);
        } else {
          expect(state.referenceProgress, 0);
        }
      },
    );
    expect(highest, closeTo(1, 0.05));
    expect(highestTarget, closeTo(1, 0.02));
    expect(phases, orderedEquals(List<double>.of(phases)..sort()));
  });

  test('cadence limits hold in every session', () {
    final Map<String, (List<PoseFrame>, String)> sessions =
        <String, (List<PoseFrame>, String)>{
      for (final String id in exerciseRegistry.keys) id: (analytic(id), id),
      'footage': (footage(elbowBend), elbowBend),
      'wrong': (footage(elbowBend), armRaise),
      'small': (
        armRaises(_reps(12, const ArmRep(left: 36, right: 30))),
        armRaise
      ),
      'mixed': (
        armRaises(<ArmRep>[
          for (int index = 0; index < 14; index += 1)
            ArmRep(
              left: 30.0 + 13 * (index % 4),
              right: 30.0 + 11 * (index % 5),
              seconds: 2.5 + index % 3,
              sideLean: index % 4 == 1 ? 20 : 0,
            ),
        ]),
        armRaise
      ),
    };
    for (final MapEntry<String, (List<PoseFrame>, String)> entry
        in sessions.entries) {
      final _Run run = _coach(entry.value.$1, entry.value.$2);
      final Map<ExerciseCueKind, int> last = <ExerciseCueKind, int>{};
      int? previous;
      for (final (int time, LiveExerciseCue cue) in run.cues) {
        if (previous != null) {
          expect(time - previous, greaterThanOrEqualTo(8000));
        }
        final int? same = last[cue.kind];
        if (same != null) expect(time - same, greaterThanOrEqualTo(30000));
        previous = time;
        last[cue.kind] = time;
      }
    }
  });

  test('every cue is short, plain, and safe', () {
    final Set<String> texts = <String>{
      for (final ExerciseSpec spec in exerciseRegistry.values) ...<String>[
        spec.cues.amplitude,
        spec.cues.tempo,
        spec.cues.smoothness,
        spec.cues.positive,
        wordingFor(spec.exerciseId).expectedCue,
        wordingFor(spec.exerciseId).bothSidesCue,
      ],
      for (final (List<PoseFrame>, String) session
          in <(List<PoseFrame>, String)>[
        (armRaises(_reps(4, const ArmRep(sideLean: 25))), armRaise),
        (armRaises(_reps(4, const ArmRep(elbowBend: 70))), armRaise),
        (armRaises(_reps(4, const ArmRep(seconds: 1.5))), armRaise),
        (armRaises(_reps(4, const ArmRep(left: 80, right: 38))), armRaise),
      ])
        ..._coach(session.$1, session.$2).texts,
    };
    for (final String text in texts) {
      expect(text.split(' ').length, lessThanOrEqualTo(10), reason: text);
      expect(text, isNot(contains(RegExp('[—–;]'))));
      expect(
        text.toLowerCase(),
        isNot(contains(RegExp('tremor|balance on|let go|as far as|harder'))),
      );
    }
  });

  test('a shallow knee bend that is too small asks for slightly more', () {
    final ExerciseSpec spec = exerciseSpecById('supported_shallow_knee_bend');
    expect(spec.cues.amplitude, contains('a little more'));
  });
}
