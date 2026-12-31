import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';
import 'support/people.dart';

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
  double? usualRomDeg,
}) {
  final LiveExerciseCoach coach = LiveExerciseCoach(
    exerciseSpecById(exerciseId),
    LiveExerciseCoachConfig.fromTemplateJson(
      templateFor(exerciseId),
      usualRomDeg: usualRomDeg,
    ),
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

/// Tilts everything above the hips sideways around them.
List<PoseLandmark> _leaned(List<PoseLandmark> points, double degrees) {
  final double angle = degrees * math.pi / 180;
  final Vector3 hips = (points[23].position! + points[24].position!) / 2;
  return <PoseLandmark>[
    for (final (int index, PoseLandmark point) in points.indexed)
      if (index >= 23)
        point
      else
        PoseLandmark(
          position: Vector3(
            hips.x +
                (point.position!.x - hips.x) * math.cos(angle) -
                (point.position!.y - hips.y) * math.sin(angle),
            hips.y +
                (point.position!.x - hips.x) * math.sin(angle) +
                (point.position!.y - hips.y) * math.cos(angle),
            point.position!.z,
          ),
          visibility: point.visibility,
        ),
  ];
}

List<ArmRep> _reps(int count, ArmRep rep) => List<ArmRep>.filled(count, rep);

void main() {
  test('a hidden repetition is not praised as smoother', () {
    // Every repetition is unsteady, and some have a tracking gap. A gap only
    // keeps the correction back, so none of them has become smoother.
    for (final int gapAt in <int>[9000, 9500, 10000, 15500, 16000, 22000]) {
      final _Run run = _coach(
        armRaises(
          _reps(6, const ArmRep()),
          wobble: 6,
          wobbleHz: 1.5,
          visibleAt: (int t) => !(t > gapAt && t < gapAt + 200),
        ),
        armRaise,
      );
      expect(run.kinds, contains(ExerciseCueKind.smoothness));
      expect(run.texts, isNot(contains('That repetition was smoother.')));
    }
  });

  group('an improvement that was not measured is not praised', () {
    /// Changes every frame from [fromMs] on.
    List<PoseFrame> after(
      int fromMs,
      List<PoseFrame> frames, {
      double turnDeg = 0,
      Set<String> hidden = const <String>{},
    }) {
      final double angle = turnDeg * math.pi / 180;
      final Set<int> unseen = <int>{
        for (final String name in hidden) landmarkIndex[name]!,
      };
      return <PoseFrame>[
        for (final PoseFrame frame in frames)
          if (frame.timestampMs < fromMs)
            frame
          else
            PoseFrame(
              timestampMs: frame.timestampMs,
              landmarks: <PoseLandmark>[
                for (final (int index, PoseLandmark point)
                    in frame.landmarks!.indexed)
                  PoseLandmark(
                    position: Vector3(
                      point.position!.x * math.cos(angle) -
                          point.position!.z * math.sin(angle),
                      point.position!.y,
                      point.position!.x * math.sin(angle) +
                          point.position!.z * math.cos(angle),
                    ),
                    visibility: unseen.contains(index) ? 0.1 : 1,
                  ),
              ],
            ),
      ];
    }

    // Two repetitions with a problem take about 14 seconds.
    const int changeMs = 14000;
    List<PoseFrame> session(ArmRep problem, ArmRep later) => armRaises(
          <ArmRep>[..._reps(2, problem), ..._reps(4, later)],
        );

    test('both sides, because their timing is not compared', () {
      const ArmRep uneven = ArmRep(left: 90, right: 40);
      final _Run turned = _coach(
        after(changeMs, session(uneven, uneven), turnDeg: 25),
        armRaise,
      );
      expect(turned.repetitions.last.score.symmetryScore, isNull);
      final _Run even = _coach(session(uneven, const ArmRep()), armRaise);
      for (final _Run run in <_Run>[turned, even]) {
        expect(run.kinds, contains(ExerciseCueKind.symmetry));
        expect(run.kinds, contains(ExerciseCueKind.positive));
        expect(run.texts, isNot(contains(matches('[Bb]oth sides moved'))));
      }
    });

    test('straighter arms, with the elbows out of view', () {
      const ArmRep bent = ArmRep(elbowBend: 70);
      const String praise = 'Your arms were straighter this time.';
      final _Run covered = _coach(
        after(
          changeMs,
          session(bent, const ArmRep()),
          hidden: const <String>{'left_elbow', 'right_elbow'},
        ),
        armRaise,
      );
      expect(covered.kinds, contains(ExerciseCueKind.straighterElbows));
      expect(covered.kinds, contains(ExerciseCueKind.positive));
      expect(covered.texts, isNot(contains(praise)));

      final _Run seen = _coach(session(bent, const ArmRep()), armRaise);
      expect(seen.texts, contains(praise));
    });

    test('an upright body, with the hips out of view', () {
      const String praise = 'Your upper body stayed upright.';
      // The arms bend while the body leans the whole time.
      final List<PoseFrame> frames = analytic(elbowBend, repetitions: 6);
      List<PoseFrame> leaning(int untilMs) => <PoseFrame>[
            for (final PoseFrame frame in frames)
              frame.timestampMs >= untilMs
                  ? frame
                  : PoseFrame(
                      timestampMs: frame.timestampMs,
                      landmarks: _leaned(frame.landmarks!, 28),
                    ),
          ];
      final int change = frames.last.timestampMs ~/ 3;
      final _Run covered = _coach(
        after(
          change,
          leaning(change),
          hidden: const <String>{'left_hip', 'right_hip'},
        ),
        elbowBend,
      );
      expect(covered.kinds, contains(ExerciseCueKind.sideLean));
      expect(covered.kinds, contains(ExerciseCueKind.positive));
      expect(covered.texts, isNot(contains(praise)));

      final _Run seen = _coach(leaning(change), elbowBend);
      expect(seen.texts, contains(praise));
    });
  });

  group('a gap in the picture', () {
    _Run hidden(int fromMs, int gapMs) => _coach(
          armRaises(
            _reps(3, const ArmRep()),
            visibleAt: (int t) => t < fromMs || t >= fromMs + gapMs,
          ),
          armRaise,
        );

    test('keeps the repetition for up to three seconds', () {
      for (final int gapMs in <int>[0, 250, 700, 2500]) {
        expect(hidden(2600, gapMs).repetitions, hasLength(3),
            reason: '$gapMs ms');
      }
    });

    test('ends the repetition after that', () {
      final _Run run = hidden(2600, 3600);
      expect(run.repetitions, hasLength(2));
      for (final LiveExerciseRepetition rep in run.repetitions) {
        expect(rep.romPctOfReference, greaterThan(95));
      }
    });

    test('leaves a repetition without its top out of the measurements', () {
      final _Run run = hidden(2600, 2500);
      expect(
        run.repetitions.map((LiveExerciseRepetition rep) => rep.isMeasured),
        <bool>[false, true, true],
      );
      expect(run.repetitions.first.hiddenLandmarks, contains('left_wrist'));
      expect(run.coach.measuredRepetitions, hasLength(2));
    });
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
    // The person lowers the hands to the thighs before the first repetition.
    final _Run run = _coach(footage(elbowBend), elbowBend);
    expect(run.coach.withheldRepetitions, 1);
    expect(run.kinds, isNot(contains(ExerciseCueKind.differentMovement)));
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
    expect(run.repetitions.first.score.overall, lessThan(90));
  });

  test('the ring fills for a person who uses one arm', () {
    double highest = 0;
    _coach(
      armRaises(_reps(4, const ArmRep(right: 0))),
      armRaise,
      onFrame: (LiveMotionState state) =>
          highest = state.isMoving ? math.max(highest, state.fill) : highest,
    );
    expect(highest, 1);
  });

  group('more range is suggested', () {
    const ArmRep small = ArmRep(left: 36, right: 36);
    _Run run(
      List<ArmRep> repetitions, {
      double? usualRomDeg,
      double restDeg = 12,
    }) =>
        _coach(
          armRaises(repetitions, restDeg: restDeg),
          armRaise,
          usualRomDeg: usualRomDeg,
        );

    test('from the third repetition, compared with the usual range', () {
      final _Run asked = run(_reps(6, small), usualRomDeg: 60);
      final int time = asked.cues
          .singleWhere(((int, LiveExerciseCue) cue) =>
              cue.$2.kind == ExerciseCueKind.amplitude)
          .$1;
      expect(
          time,
          inInclusiveRange(
            asked.repetitions[2].endTimestampMs,
            asked.repetitions[3].startTimestampMs,
          ));
    });

    test('only when the usual range is known and clearly larger', () {
      for (final double? usual in <double?>[null, 34, 42]) {
        expect(
          run(_reps(6, small), usualRomDeg: usual).kinds,
          isNot(contains(ExerciseCueKind.amplitude)),
          reason: '$usual',
        );
      }
    });

    test('never when the arms already reach the height of the guide', () {
      // The arms rest on an armrest, so the way to the top is shorter.
      final _Run high = run(
        _reps(6, const ArmRep(left: 42, right: 42)),
        usualRomDeg: 75,
        restDeg: 50,
      );
      expect(high.repetitions, hasLength(6));
      expect(high.kinds, isNot(contains(ExerciseCueKind.amplitude)));
    });

    test('and an improvement is praised for what changed', () {
      final _Run better = run(
        <ArmRep>[..._reps(3, small), ..._reps(2, const ArmRep())],
        usualRomDeg: 60,
      );
      expect(better.kinds, contains(ExerciseCueKind.amplitude));
      expect(better.texts.last, 'Your range of motion increased.');
    });

    test('once, and no improvement is claimed when there was none', () {
      final _Run same = run(_reps(9, small), usualRomDeg: 60);
      final int asked = same.kinds.indexOf(ExerciseCueKind.amplitude);
      expect(same.texts[asked + 1], 'Repetition counted.');
      expect(
        same.kinds.where((ExerciseCueKind k) => k == ExerciseCueKind.amplitude),
        hasLength(1),
      );
    });
  });

  test('a correction that did not help is followed by an encouragement', () {
    final _Run run = _coach(
      armRaises(_reps(6, const ArmRep(sideLean: 25))),
      armRaise,
    );
    expect(run.kinds.first, ExerciseCueKind.sideLean);
    expect(run.texts[1], 'Keep going at your own pace.');
  });

  test('a correction waits for the rest when the person moves on at once', () {
    // The arms turn around before they are all the way down, so a repetition
    // is counted when the next one is already under way.
    final List<PoseFrame> frames = move(
      armRaise,
      seconds: 34,
      person: const Person(noise: 0),
      height: (double s) {
        double turns(double t) => (1 - math.cos(math.pi * t / 2)) / 2;
        final double height = s < 3
            ? turns(math.max(0, s - 1))
            : s < 27
                ? 0.26 + 0.74 * turns(s - 1)
                : 1 - turns(math.min(2, s - 27));
        return (height, 0.45 * height);
      },
    );
    final LiveExerciseCoach coach = LiveExerciseCoach(
      exerciseSpecById(armRaise),
      LiveExerciseCoachConfig.fromTemplateJson(templateFor(armRaise)),
    );
    final List<(int, bool)> corrections = <(int, bool)>[];
    for (final PoseFrame frame in frames) {
      final LiveExerciseDecision? decision = coach.addFrame(frame);
      if (decision?.cue?.isCorrective ?? false) {
        corrections.add((decision!.repetition.index, coach.isMoving));
      }
    }
    expect(coach.completedRepetitions, hasLength(7));
    expect(corrections, <(int, bool)>[(7, false)]);
  });

  test('the biggest repetition so far is recognized', () {
    final _Run run = _coach(
      armRaises(<ArmRep>[
        for (final double size in <double>[58, 59, 60, 59, 60, 74])
          ArmRep(left: size, right: size),
      ]),
      armRaise,
    );
    expect(run.texts.last, 'Your largest range of motion this session.');
  });

  test('standing still gets an invitation after twelve seconds', () {
    final List<PoseFrame> still = <PoseFrame>[
      for (int t = 0; t < 45000; t += 33)
        PoseFrame(timestampMs: t, landmarks: seatedPose()),
    ];
    final _Run run = _coach(still, armRaise);
    expect(run.repetitions, isEmpty);
    expect(run.cues.first.$1, inInclusiveRange(12000, 12100));
    expect(run.kinds.toSet(), <ExerciseCueKind>{ExerciseCueKind.readyToStart});
    expect(run.cues, hasLength(2));
  });

  test('a rest after a correction gets no faster invitations', () {
    // Bent elbows cause a correction, and no repetition follows it.
    final List<PoseFrame> once = armRaises(
      _reps(1, const ArmRep(elbowBend: 70)),
    );
    final int endMs = once.last.timestampMs;
    final _Run run = _coach(<PoseFrame>[
      ...once,
      for (int t = 33; t < 80000; t += 33)
        PoseFrame(timestampMs: endMs + t, landmarks: once.last.landmarks),
    ], armRaise);
    expect(run.kinds.first, ExerciseCueKind.straighterElbows);
    final List<int> invitedMs = <int>[
      for (final (int ms, LiveExerciseCue cue) in run.cues)
        if (cue.kind == ExerciseCueKind.readyToStart) ms,
    ];
    expect(invitedMs, hasLength(inInclusiveRange(2, 3)));
    expect(invitedMs[1] - invitedMs[0], greaterThanOrEqualTo(30000));
  });

  test('two tiny attempts in a row are answered', () {
    _Run tiny(int count) => _coach(
          armRaises(_reps(count, const ArmRep(left: 8, right: 8, seconds: 3))),
          armRaise,
        );
    expect(tiny(4).repetitions, isEmpty);
    expect(tiny(4).kinds.first, ExerciseCueKind.tooSmall);
    expect(tiny(1).kinds, isNot(contains(ExerciseCueKind.tooSmall)));
  });

  test('quick repetitions count, and a slower pace is suggested', () {
    final _Run quick = _coach(
      armRaises(_reps(6, const ArmRep(seconds: 1.8))),
      armRaise,
    );
    expect(quick.repetitions, hasLength(6));
    expect(quick.kinds, contains(ExerciseCueKind.slowerPace));

    // A small movement takes less time without being hurried.
    final _Run small = _coach(
      armRaises(_reps(6, const ArmRep(left: 36, right: 36, seconds: 1.8))),
      armRaise,
    );
    expect(small.repetitions, hasLength(6));
    expect(small.kinds, isNot(contains(ExerciseCueKind.slowerPace)));
  });

  test('a slow person is never asked to hurry', () {
    final _Run slow = _coach(
      armRaises(_reps(4, const ArmRep(seconds: 20))),
      armRaise,
    );
    expect(slow.repetitions, hasLength(4));
    expect(
      slow.cues.where(((int, LiveExerciseCue) cue) => cue.$2.isCorrective),
      isEmpty,
    );
  });

  group('a pause at the top', () {
    List<PoseFrame> holding(double holdS) => perform(
          armRaise,
          Person(repetitions: 1, holdS: holdS, noise: 0),
        );

    test('is left alone for a deliberate hold', () {
      final _Run run = _coach(holding(6), armRaise);
      expect(run.kinds, isNot(contains(ExerciseCueKind.returnToStart)));
      expect(run.repetitions, hasLength(1));
    });

    test('gets one reminder, and the repetition still counts', () {
      final _Run run = _coach(holding(18), armRaise);
      expect(
        run.kinds
            .where((ExerciseCueKind k) => k == ExerciseCueKind.returnToStart),
        hasLength(1),
      );
      expect(run.repetitions, hasLength(1));
    });

    test('is not assumed while the person is out of view', () {
      final LiveExerciseCoach coach = LiveExerciseCoach(
        exerciseSpecById(armRaise),
        LiveExerciseCoachConfig.fromTemplateJson(templateFor(armRaise)),
      );
      for (final PoseFrame frame in holding(18)) {
        final bool isHidden = frame.timestampMs > 5000;
        coach.addFrame(isHidden
            ? PoseFrame(timestampMs: frame.timestampMs, landmarks: null)
            : frame);
        expect(coach.inProgressCue?.kind, isNot(ExerciseCueKind.returnToStart));
      }
      expect(coach.motion.isTracking, isFalse);
    });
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

  group('the ring', () {
    test('follows every phase of a repetition', () {
      final List<LiveExercisePhase> phases = <LiveExercisePhase>[];
      _coach(
        perform(armRaise, const Person(repetitions: 1, holdS: 2)),
        armRaise,
        onFrame: (LiveMotionState state) {
          expect(state.fill, inInclusiveRange(0, 1));
          if (phases.isEmpty || phases.last != state.phase) {
            phases.add(state.phase);
          }
        },
      );
      expect(phases, <LiveExercisePhase>[
        LiveExercisePhase.rest,
        LiveExercisePhase.goingOut,
        LiveExercisePhase.atTop,
        LiveExercisePhase.comingBack,
        LiveExercisePhase.rest,
      ]);
    });

    test('is empty at rest and full in every repetition of a small range', () {
      for (final double range in <double>[0.3, 0.6, 1]) {
        final List<double> fullest = <double>[];
        double highest = 0;
        final _Run run = _coach(
          perform(armRaise, Person(range: range, restS: 3)),
          armRaise,
          onFrame: (LiveMotionState state) {
            if (state.isMoving) {
              highest = math.max(highest, state.fill);
            } else if (highest > 0) {
              fullest.add(highest);
              highest = 0;
            }
          },
        );
        expect(run.coach.motion.fill, lessThan(0.05));
        expect(fullest, hasLength(5));
        // The person's own range is known after the first two.
        for (final double fill in fullest.skip(2)) {
          expect(fill, greaterThan(0.95), reason: '$range');
        }
      }
    });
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
        // Praise that answers a correction does not wait for this.
        final int? same = cue.isCorrective ? last[cue.kind] : null;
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
