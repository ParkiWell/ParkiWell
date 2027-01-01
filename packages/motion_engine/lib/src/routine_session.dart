/// Multi-step routine sessions: step loop, rest, and the final evaluation.
///
/// Every step but the last is followed by a rest, which lasts until
/// [RoutineSession.startNextStep]. No frame can end it, because the person
/// decides when to go on.
///
/// The timestamps of the frames drive everything, and no clock is read. The
/// evaluation follows the `session-evaluation.v1` contract, with a `status` for
/// every planned step. Its scores come from [movementMatchScore].
library;

import 'dart:math' as math;

import 'exercise_cue.dart';
import 'exercise_specs.dart';
import 'live_exercise_coach.dart';
import 'models.dart';
import 'reference_motion.dart';
import 'scoring.dart';

const String reasonNoCompleteReps = 'no_complete_reps';
const String reasonLowCoverage = 'low_coverage';
const String reasonNoAssessedSteps = 'no_assessed_steps';

/// Movements were seen, and none of them looked like the coached exercise.
const String reasonDifferentMovement = 'different_movement';

/// The complete allowlist of summary sentences. The evaluation never
/// contains user-visible text from any other source.
const Map<String, String> strengthTexts = <String, String>{
  'range': 'Your range of motion was similar to the demonstration.',
  'tempo': 'You moved at about the same pace as the demonstration.',
  'smoothness': 'Your repetitions were generally smooth.',
  'symmetry': 'Both sides moved through a similar range.',
};
const Map<String, String> focusTexts = <String, String>{
  'range': 'If it feels comfortable, try making each movement a little larger.',
  'tempo': 'Try keeping a steady, comfortable pace.',
  'smoothness': 'Try making each repetition one continuous movement.',
  'symmetry':
      'If it feels comfortable, try moving both sides about the same amount.',
};
const String focusVisibility =
    'You were out of view for part of the session. Next time, keep your whole '
    'body where the camera can see it.';

/// A stored summary sentence as this version writes it, because results of
/// earlier versions still hold their own. Any other sentence stays as it is.
String presentSummaryText(String stored) => switch (stored) {
      'Movement size stayed close to the guide.' ||
      'Movement size stayed close to the reference.' ||
      'Your range of motion was close to the reference movement.' ||
      "Your range of motion was similar to the guide's." =>
        strengthTexts['range']!,
      'Pacing stayed close to the guide.' ||
      'Pacing stayed close to the reference tempo.' ||
      'Your pace was close to the reference movement.' ||
      "Your pace was similar to the guide's." =>
        strengthTexts['tempo']!,
      'Movements were smooth and controlled.' => strengthTexts['smoothness']!,
      'Both sides moved evenly.' ||
      'Your movement was similar on both sides.' ||
      'Your left and right sides moved about the same amount.' =>
        strengthTexts['symmetry']!,
      'Focus on making each movement a little larger, within comfort.' ||
      'If comfortable, try a slightly larger range of motion.' ||
      'If it feels comfortable, try moving a little farther.' =>
        focusTexts['range']!,
      'Focus on keeping a steady, comfortable pace.' ||
      'Try to keep a steady, comfortable pace.' =>
        focusTexts['tempo']!,
      'Focus on keeping each movement smooth and continuous.' ||
      'Try to make each repetition one continuous movement.' =>
        focusTexts['smoothness']!,
      'Focus on moving both sides evenly.' ||
      'If comfortable, try to move both sides through a similar range.' =>
        focusTexts['symmetry']!,
      'Some steps could not be assessed; keep your whole body visible to the '
          'camera.' ||
      'Some steps could not be assessed. Keep your whole body visible to the '
          'camera.' ||
      'Some exercises could not be measured. Keep your whole body in view of the '
          'camera.' ||
      'You were out of view for part of the session. Keep your whole body in view '
            'of the camera.' =>
        focusVisibility,
      _ => stored,
    };

/// How a planned exercise ended. Whether it was measured is separate.
const String stepCompleted = 'completed';
const String stepEndedEarly = 'ended_early';
const String stepTimeLimit = 'time_limit';
const String stepSkipped = 'skipped';
const String stepNotStarted = 'not_started';
const List<String> _componentOrder = <String>[
  'range',
  'tempo',
  'smoothness',
  'symmetry',
];

final class RoutineStepDefinition {
  RoutineStepDefinition({
    required this.exerciseId,
    required this.targetRepetitions,
    required this.maximumDurationS,
  }) {
    if (exerciseId.isEmpty) {
      throw ArgumentError('exercise_id must not be empty');
    }
    if (targetRepetitions < 1) {
      throw ArgumentError('target_repetitions must be at least 1');
    }
    if (maximumDurationS <= 0) {
      throw ArgumentError('maximum_duration_s must be positive');
    }
  }

  final String exerciseId;
  final int targetRepetitions;
  final double maximumDurationS;
}

final class RoutineDefinition {
  RoutineDefinition({
    required this.routineId,
    required this.routineVersion,
    required this.displayName,
    required this.steps,
  }) {
    if (routineId.isEmpty) {
      throw ArgumentError('routine_id must not be empty');
    }
    if (routineVersion < 1) {
      throw ArgumentError('routine_version must be at least 1');
    }
    if (steps.isEmpty) {
      throw ArgumentError('routine must contain at least one step');
    }
  }

  /// Build a routine from a raw `routine.v1` document, verifying every
  /// referenced exercise is registered. The length of a rest is not read,
  /// because no rest ends by itself.
  factory RoutineDefinition.fromJson(Map<String, Object?> document) {
    if (document['schema_version'] != 'routine.v1') {
      throw const FormatException('unsupported routine schema');
    }
    final List<Object?> steps = document['steps']! as List<Object?>;
    final RoutineDefinition routine = RoutineDefinition(
      routineId: document['routine_id']! as String,
      routineVersion: document['routine_version']! as int,
      displayName: document['display_name']! as String,
      steps: steps.map((Object? value) {
        final Map<String, Object?> step = value! as Map<String, Object?>;
        return RoutineStepDefinition(
          exerciseId: step['exercise_id']! as String,
          targetRepetitions: step['target_repetitions']! as int,
          maximumDurationS: (step['maximum_duration_s']! as num).toDouble(),
        );
      }).toList(growable: false),
    );
    for (final RoutineStepDefinition step in routine.steps) {
      exerciseSpecById(step.exerciseId);
    }
    return routine;
  }

  final String routineId;
  final int routineVersion;
  final String displayName;
  final List<RoutineStepDefinition> steps;
}

/// Time without a movement, in milliseconds, before the end of a step is
/// announced, and between the announcement and the end.
const int _quietMs = 20000;
const int _noticeMs = 15000;

enum RoutineSessionPhase { ready, active, rest, complete }

sealed class RoutineSessionEvent {
  const RoutineSessionEvent();
}

final class RoutineStepStarted extends RoutineSessionEvent {
  const RoutineStepStarted({
    required this.stepIndex,
    required this.exerciseId,
  });

  final int stepIndex;
  final String exerciseId;
}

final class RoutineRepetitionScored extends RoutineSessionEvent {
  const RoutineRepetitionScored({
    required this.stepIndex,
    required this.repetition,
    required this.cue,
  });

  final int stepIndex;
  final LiveExerciseRepetition repetition;
  final LiveExerciseCue? cue;
}

final class RoutineCueIssued extends RoutineSessionEvent {
  const RoutineCueIssued({
    required this.stepIndex,
    required this.timestampMs,
    required this.cue,
  });

  final int stepIndex;
  final int timestampMs;
  final LiveExerciseCue cue;
}

final class RoutineRestStarted extends RoutineSessionEvent {
  const RoutineRestStarted({required this.completedStepIndex});

  final int completedStepIndex;
}

final class RoutineStepCompleted extends RoutineSessionEvent {
  const RoutineStepCompleted({required this.stepIndex, required this.result});

  final int stepIndex;
  final Map<String, Object?> result;
}

final class RoutineSessionCompleted extends RoutineSessionEvent {
  const RoutineSessionCompleted({required this.evaluation});

  final Map<String, Object?> evaluation;
}

/// Drive one user through every step of a routine, frame by frame.
final class RoutineSession {
  RoutineSession(
    this.routine, {
    required String engineVersion,
    required Map<String, Object?> Function(String exerciseId) templateLoader,
    this.longestStepS,
    double? Function(String exerciseId)? usualRomDeg,
  }) : _engineVersion = engineVersion {
    for (final RoutineStepDefinition step in routine.steps) {
      final ExerciseSpec spec = exerciseSpecById(step.exerciseId);
      final Map<String, Object?> template = templateLoader(step.exerciseId);
      _specs.add(spec);
      _templates.add(template);
      _coaches.add(
        LiveExerciseCoach(
          spec,
          LiveExerciseCoachConfig.fromTemplateJson(
            template,
            usualRomDeg: usualRomDeg?.call(step.exerciseId),
          ),
        ),
      );
      _stepCues.add(<String, int>{});
    }
  }

  final RoutineDefinition routine;

  /// How long a step can go on for someone who keeps moving after its time is
  /// over, in seconds. Null ends every step at its own limit. A late break adds
  /// to both, see [interrupt].
  final double? longestStepS;
  final String _engineVersion;
  final List<ExerciseSpec> _specs = <ExerciseSpec>[];
  final List<Map<String, Object?>> _templates = <Map<String, Object?>>[];
  final List<LiveExerciseCoach> _coaches = <LiveExerciseCoach>[];
  final List<Map<String, int>> _stepCues = <Map<String, int>>[];
  final List<Map<String, Object?>> _stepResults = <Map<String, Object?>>[];

  RoutineSessionPhase _phase = RoutineSessionPhase.ready;
  int _stepIndex = 0;
  int? _stepStartedMs;
  int _lastMovedMs = 0;

  /// Whether a break holds the active step, and when it went on after the last
  /// one.
  bool _isInterrupted = false;
  int? _wentOnMs;
  Map<String, Object?>? _evaluation;

  RoutineSessionPhase get phase => _phase;
  int get currentStepIndex => _stepIndex;
  LiveExerciseCoach get currentCoach => _coaches[_stepIndex];
  RoutineStepDefinition get currentStep => routine.steps[_stepIndex];
  Map<String, Object?>? get evaluation => _evaluation;

  /// Whether the step ends within 15 seconds. Someone who is moving is not
  /// rushed by an announcement until the step cannot go on any longer. During a
  /// break it is false, so each break is followed by a new announcement.
  bool isEndingAt(int timestampMs) {
    if (_phase != RoutineSessionPhase.active || _isInterrupted) return false;
    return isAtLongestEndAt(timestampMs) ||
        timestampMs - _lastMovedMs >= _quietMs &&
            timestampMs - _stepStartedMs! >=
                1000 * currentStep.maximumDurationS - _noticeMs;
  }

  /// Whether the step ends within 15 seconds even if the person moves.
  bool isAtLongestEndAt(int timestampMs) =>
      _phase == RoutineSessionPhase.active &&
      !_isInterrupted &&
      timestampMs >= _latestEndMs - _noticeMs;

  /// When the current step ends at the latest, also for someone who moves.
  ///
  /// The samples and the recording are kept until then, so breaks can at most
  /// double the longest time of a step.
  int get _latestEndMs {
    final int longestMs =
        (1000 * math.max(longestStepS ?? 0, currentStep.maximumDurationS))
            .round();
    final int endMs = _stepStartedMs! + longestMs;
    final int? wentOnMs = _wentOnMs;
    return wentOnMs == null
        ? endMs
        : math.min(math.max(endMs, wentOnMs + _noticeMs), endMs + longestMs);
  }

  /// Hold the active step for a break, and drop the movement under way.
  ///
  /// The next frame ends the break. From then on, the step does not end before
  /// the person has had the time to react to a new announcement.
  void interrupt() {
    if (_phase != RoutineSessionPhase.active) return;
    currentCoach.interruptTracking();
    _isInterrupted = true;
  }

  /// Count a frame in which the person is out of view. The time until they are
  /// back is a break.
  void addHiddenFrame() {
    if (_phase != RoutineSessionPhase.active) return;
    currentCoach.addHiddenFrame();
    _isInterrupted = true;
  }

  /// Begin the first step at [timestampMs]. [waiting] holds the frames just
  /// before it, in which the person was in place and still.
  List<RoutineSessionEvent> start(
    int timestampMs, {
    Iterable<PoseFrame> waiting = const <PoseFrame>[],
  }) {
    if (_phase != RoutineSessionPhase.ready) {
      throw StateError('session already started');
    }
    return _beginStep(timestampMs, waiting);
  }

  List<RoutineSessionEvent> _beginStep(
    int timestampMs,
    Iterable<PoseFrame> waiting,
  ) {
    _phase = RoutineSessionPhase.active;
    _stepStartedMs = _lastMovedMs = timestampMs;
    _isInterrupted = false;
    _wentOnMs = null;
    currentCoach.watchRest(waiting);
    return <RoutineSessionEvent>[_stepStartedEvent()];
  }

  /// Advance the session with one camera frame. A rest ignores it.
  List<RoutineSessionEvent> addFrame(PoseFrame frame) {
    if (_phase == RoutineSessionPhase.ready) {
      throw StateError('call start() before addFrame()');
    }
    if (_phase != RoutineSessionPhase.active) {
      return const <RoutineSessionEvent>[];
    }

    if (_isInterrupted) {
      _isInterrupted = false;
      _lastMovedMs = _wentOnMs = frame.timestampMs;
    }
    final List<RoutineSessionEvent> events = <RoutineSessionEvent>[];
    final LiveExerciseCoach coach = _coaches[_stepIndex];
    final LiveExerciseDecision? decision = coach.addFrame(frame);
    if (coach.inProgressCue case final LiveExerciseCue cue) {
      _recordCue(cue);
      events.add(RoutineCueIssued(
        stepIndex: _stepIndex,
        timestampMs: frame.timestampMs,
        cue: cue,
      ));
    }
    if (decision != null) {
      _recordCue(decision.cue);
      events.add(
        RoutineRepetitionScored(
          stepIndex: _stepIndex,
          repetition: decision.repetition,
          cue: decision.cue,
        ),
      );
    }

    final RoutineStepDefinition step = routine.steps[_stepIndex];
    if (coach.isMoving) _lastMovedMs = frame.timestampMs;
    if (coach.completedRepetitions.length >= step.targetRepetitions ||
        _isOver(frame.timestampMs)) {
      events.addAll(_finishStep());
    }
    return events;
  }

  /// Whether the time of the step is over. A movement under way may always end.
  bool _isOver(int timestampMs) {
    if (currentCoach.isMoving) return false;
    return timestampMs >= _latestEndMs ||
        timestampMs - _lastMovedMs >= _quietMs + _noticeMs &&
            timestampMs - _stepStartedMs! >=
                1000 * currentStep.maximumDurationS;
  }

  /// End the rest and start the next step at [timestampMs].
  List<RoutineSessionEvent> startNextStep(
    int timestampMs, {
    Iterable<PoseFrame> waiting = const <PoseFrame>[],
  }) {
    if (_phase != RoutineSessionPhase.rest) {
      throw StateError('startNextStep() requires a rest');
    }
    _stepIndex += 1;
    return _beginStep(timestampMs, waiting);
  }

  /// Leave out the step after the current rest. Its result has no repetitions.
  List<RoutineSessionEvent> skipNextStep(int timestampMs) {
    startNextStep(timestampMs);
    return skipStep();
  }

  /// End the active step now, keeping whatever was measured so far.
  ///
  /// A person who cannot do one exercise today should not have to abandon
  /// the whole routine or wait out the step's maximum duration. The step
  /// result is built by the exact rules a timeout uses: completed
  /// repetitions still count, and a step with none is simply not assessed.
  List<RoutineSessionEvent> skipStep() {
    if (_phase != RoutineSessionPhase.active) {
      throw StateError('skipStep() requires an active step');
    }
    return <RoutineSessionEvent>[
      ..._finishMovement(),
      ..._finishStep(ifShort: stepSkipped),
    ];
  }

  /// Count a repetition of the active step that was nearly back.
  List<RoutineSessionEvent> _finishMovement() {
    final LiveExerciseDecision? decision = currentCoach.finish();
    return <RoutineSessionEvent>[
      if (decision != null)
        RoutineRepetitionScored(
          stepIndex: _stepIndex,
          repetition: decision.repetition,
          cue: null,
        ),
    ];
  }

  /// Evaluate the exercises reached so far, including the active exercise.
  /// Exercises after a rest or an active step are listed as not started.
  List<RoutineSessionEvent> finishEarly() {
    if (_phase != RoutineSessionPhase.active &&
        _phase != RoutineSessionPhase.rest) {
      return const <RoutineSessionEvent>[];
    }
    final List<RoutineSessionEvent> events = <RoutineSessionEvent>[];
    if (_phase == RoutineSessionPhase.active) {
      events.addAll(_finishMovement());
      final Map<String, Object?> result =
          _buildStepResult(ifShort: stepEndedEarly);
      _stepResults.add(result);
      events.add(RoutineStepCompleted(stepIndex: _stepIndex, result: result));
    }
    events.add(_complete());
    return events;
  }

  /// The evaluation that the session would have if it ended here. The session
  /// goes on unchanged, and a movement under way is not part of it.
  Map<String, Object?> evaluationSoFar() =>
      _evaluation ??
      _buildEvaluation(<Map<String, Object?>>[
        ..._stepResults,
        if (_phase == RoutineSessionPhase.active)
          _buildStepResult(ifShort: stepEndedEarly),
      ]);

  RoutineSessionCompleted _complete() {
    _phase = RoutineSessionPhase.complete;
    _evaluation = _buildEvaluation(_stepResults);
    return RoutineSessionCompleted(evaluation: _evaluation!);
  }

  RoutineStepStarted _stepStartedEvent() {
    return RoutineStepStarted(
      stepIndex: _stepIndex,
      exerciseId: _specs[_stepIndex].exerciseId,
    );
  }

  void _recordCue(LiveExerciseCue? cue) {
    if (cue == null) {
      return;
    }
    final Map<String, int> counts = _stepCues[_stepIndex];
    counts[cue.kind.code] = (counts[cue.kind.code] ?? 0) + 1;
  }

  List<RoutineSessionEvent> _finishStep({String ifShort = stepTimeLimit}) {
    final Map<String, Object?> result = _buildStepResult(ifShort: ifShort);
    _stepResults.add(result);
    final RoutineSessionEvent next;
    if (_stepIndex + 1 == routine.steps.length) {
      next = _complete();
    } else {
      _phase = RoutineSessionPhase.rest;
      next = RoutineRestStarted(completedStepIndex: _stepIndex);
    }
    return <RoutineSessionEvent>[
      RoutineStepCompleted(stepIndex: _stepIndex, result: result),
      next,
    ];
  }

  /// The result of the current step. [ifShort] is its status when it has fewer
  /// repetitions than planned.
  Map<String, Object?> _buildStepResult({required String ifShort}) {
    final RoutineStepDefinition step = routine.steps[_stepIndex];
    final ExerciseSpec spec = _specs[_stepIndex];
    final Map<String, Object?> template = _templates[_stepIndex];
    final LiveExerciseCoach coach = _coaches[_stepIndex];
    final int completed = coach.completedRepetitions.length;
    final List<LiveExerciseRepetition> repetitions = coach.measuredRepetitions;
    final double coverage = coach.coverage;
    final double minimumCoverage = ((template['confidence_policy']!
            as Map<String, Object?>)['minimum_session_coverage']! as num)
        .toDouble();
    final String status = completed >= step.targetRepetitions
        ? stepCompleted
        // Someone who skips an exercise after a few repetitions did part of it.
        : ifShort == stepSkipped && completed > 0
            ? stepEndedEarly
            : ifShort;

    final List<String> reasonCodes = <String>[];
    if (completed == 0) {
      reasonCodes.add(reasonNoCompleteReps);
      if (coach.withheldRepetitions > 0) {
        reasonCodes.add(reasonDifferentMovement);
      }
    }
    if (coach.totalFrames > 0 && coverage < minimumCoverage) {
      reasonCodes.add(reasonLowCoverage);
    }
    // Low coverage around the repetitions does not remove their measurements. One
    // that was hidden itself counts without them.
    final bool assessed = repetitions.isNotEmpty;

    Map<String, Object?>? score;
    if (assessed) {
      score = <String, Object?>{
        'overall': movementMatchScore(
          repetitions.map((LiveExerciseRepetition rep) => rep.score.overall),
          isMeasured: _isMeasured(template),
        ),
        'range': _mean(
          repetitions.map((LiveExerciseRepetition rep) => rep.score.rangeScore),
        ),
        'tempo': _mean(
          repetitions.map((LiveExerciseRepetition rep) => rep.score.tempoScore),
        ),
        'smoothness': _mean(
          repetitions
              .map((LiveExerciseRepetition rep) => rep.score.smoothnessScore),
        ),
        'symmetry': _stepSymmetry(spec, repetitions),
      };
    }

    return <String, Object?>{
      'step_index': _stepIndex,
      'exercise_id': spec.exerciseId,
      'template_version': template['template_version']! as int,
      'target_repetitions': step.targetRepetitions,
      'completed_repetitions': completed,
      'status': status,
      'assessed': assessed,
      'coverage': coverage,
      'reason_codes': reasonCodes,
      'score': score,
      'repetitions': repetitions
          .map(
            (LiveExerciseRepetition rep) => <String, Object?>{
              'index': rep.index,
              'side': rep.side,
              'rom_deg': rep.romDeg,
              'rom_pct_of_reference': rep.romPctOfReference,
              'tempo_s': rep.tempoS,
              'left_rom_deg': rep.leftRomDeg,
              'right_rom_deg': rep.rightRomDeg,
              'score': <String, Object?>{
                'overall': rep.score.overall,
                'range': rep.score.rangeScore,
                'tempo': rep.score.tempoScore,
                'smoothness': rep.score.smoothnessScore,
                'symmetry': rep.score.symmetryScore,
              },
            },
          )
          .toList(growable: false),
      'cues': (_stepCues[_stepIndex].keys.toList()..sort())
          .map(
            (String code) => <String, Object?>{
              'code': code,
              'count': _stepCues[_stepIndex][code],
            },
          )
          .toList(growable: false),
    };
  }

  static bool _isMeasured(Map<String, Object?> template) =>
      ReferenceMotion.fromTemplate(template).isMeasured;

  /// A planned exercise that the session never reached.
  Map<String, Object?> _notStarted(int index) => <String, Object?>{
        'step_index': index,
        'exercise_id': _specs[index].exerciseId,
        'template_version': _templates[index]['template_version']! as int,
        'target_repetitions': routine.steps[index].targetRepetitions,
        'completed_repetitions': 0,
        'status': stepNotStarted,
        'assessed': false,
        'coverage': 0.0,
        'reason_codes': const <String>[],
        'score': null,
        'repetitions': const <Object?>[],
        'cues': const <Object?>[],
      };

  Map<String, Object?> _buildEvaluation(List<Map<String, Object?>> results) {
    final List<Map<String, Object?>> planned = <Map<String, Object?>>[
      ...results,
      for (int index = results.length; index < routine.steps.length; index += 1)
        _notStarted(index),
    ];
    final List<Map<String, Object?>> assessed = results
        .where((Map<String, Object?> result) => result['assessed']! as bool)
        .toList(growable: false);
    final double? overallScore = movementMatchScore(
      <double>[
        for (final Map<String, Object?> result in assessed)
          if (_isMeasured(_templates[result['step_index']! as int]))
            for (final LiveExerciseRepetition rep
                in _coaches[result['step_index']! as int].measuredRepetitions)
              rep.score.overall,
      ],
      isMeasured: true,
    );
    final List<String> overallReasons = <String>[
      if (assessed.isEmpty) reasonNoAssessedSteps,
    ];

    final List<String> strengths = <String>[];
    final List<String> focusAreas = <String>[];
    for (final String component in _componentOrder) {
      final List<double> values = <double>[];
      for (final Map<String, Object?> result in assessed) {
        final Map<String, Object?> score =
            result['score']! as Map<String, Object?>;
        final Object? value = score[component];
        if (value != null) {
          values.add(value as double);
        }
      }
      if (values.isEmpty) {
        continue;
      }
      final double meanValue =
          values.reduce((double a, double b) => a + b) / values.length;
      if (meanValue >= 85 && strengths.length < 3) {
        strengths.add(strengthTexts[component]!);
      } else if (meanValue < 60 && focusAreas.length < 3) {
        focusAreas.add(focusTexts[component]!);
      }
    }
    final bool wasOutOfView = results.any(
      (Map<String, Object?> result) =>
          result['status'] != stepSkipped &&
          (result['reason_codes']! as List<String>).contains(reasonLowCoverage),
    );
    if (wasOutOfView && focusAreas.length < 3) {
      focusAreas.add(focusVisibility);
    }

    return <String, Object?>{
      'schema_version': 'session-evaluation.v1',
      'engine_version': _engineVersion,
      'routine': <String, Object?>{
        'routine_id': routine.routineId,
        'routine_version': routine.routineVersion,
        'display_name': routine.displayName,
      },
      'steps': planned,
      'overall': <String, Object?>{
        'score': overallScore,
        'assessed_steps': assessed.length,
        'total_steps': planned.length,
        'reason_codes': overallReasons,
      },
      'summary': <String, Object?>{
        'strengths': strengths,
        'focus_areas': focusAreas,
      },
    };
  }
}

/// Session-level symmetry: per-rep for bilateral, across reps for
/// alternating.
double? _stepSymmetry(
  ExerciseSpec spec,
  List<LiveExerciseRepetition> repetitions,
) {
  if (spec.laterality == ExerciseLaterality.bilateralSync) {
    final List<double> values = <double>[
      for (final LiveExerciseRepetition rep in repetitions)
        if (rep.score.symmetryScore != null) rep.score.symmetryScore!,
    ];
    return values.isEmpty ? null : _mean(values);
  }
  if (spec.laterality == ExerciseLaterality.alternating) {
    final List<double> left = <double>[
      for (final LiveExerciseRepetition rep in repetitions)
        if (rep.side == 'left') rep.romDeg,
    ];
    final List<double> right = <double>[
      for (final LiveExerciseRepetition rep in repetitions)
        if (rep.side == 'right') rep.romDeg,
    ];
    if (left.isEmpty || right.isEmpty) {
      return null;
    }
    final double leftMean = _mean(left);
    final double rightMean = _mean(right);
    final double larger = math.max(leftMean, rightMean);
    if (larger <= 0) {
      return null;
    }
    return scoreSymmetry(math.min(leftMean, rightMean) / larger);
  }
  return null;
}

double _mean(Iterable<double> values) {
  final List<double> items = values.toList(growable: false);
  return items.reduce((double a, double b) => a + b) / items.length;
}
