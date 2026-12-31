import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:motion_engine/motion_engine.dart';

import 'motion_analysis.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_pose_bridge.dart';
import 'motion_reference_library.dart';
import 'motion_session_history.dart';
import 'motion_session_gauge.dart';
import 'motion_skeleton_overlay.dart';

enum MotionRoutinePhase {
  /// Waiting for framing to settle before the routine may be started.
  framing,

  /// A step is running and repetitions are being scored.
  active,

  /// Between steps.
  rest,

  /// Every step finished; [MotionRoutineController.evaluation] is available.
  complete,
}

/// The shortest rest before a seated and before a standing exercise, in
/// seconds. Changing position takes time, and more of it when standing up is
/// part of the change.
const double _seatedRestS = 20;
const double _standingRestS = 30;

/// [routine] with every rest long enough to recover and to change position.
RoutineDefinition withFullRests(RoutineDefinition routine) => RoutineDefinition(
  routineId: routine.routineId,
  routineVersion: routine.routineVersion,
  displayName: routine.displayName,
  steps: <RoutineStepDefinition>[
    for (final (int index, RoutineStepDefinition step) in routine.steps.indexed)
      RoutineStepDefinition(
        exerciseId: step.exerciseId,
        targetRepetitions: step.targetRepetitions,
        maximumDurationS: step.maximumDurationS,
        // The last exercise has no rest after it.
        restDurationS: index + 1 == routine.steps.length
            ? step.restDurationS
            : math.max(
                step.restDurationS,
                motionExerciseById(
                          routine.steps[index + 1].exerciseId,
                        ).posture ==
                        MotionExercisePosture.standing
                    ? _standingRestS
                    : _seatedRestS,
              ),
      ),
  ],
);

/// A suggestion the coach made, with the body it was about.
typedef MotionCorrection = ({LiveExerciseCue cue, List<Offset>? pose});

/// Drives a live session from the camera. A single exercise is a routine of
/// one step, so every session runs through the same path.
///
/// The engine's [RoutineSession] owns every decision (step advancement,
/// rest, scoring, and the final `session-evaluation.v1` document) and is
/// driven purely by frame timestamps, never a wall clock. This controller
/// only adapts camera samples into pose frames and republishes the resulting
/// state for the UI, so nothing user-visible is computed here.
class MotionRoutineController extends ChangeNotifier {
  MotionRoutineController({
    required RoutineDefinition routine,
    required MotionReferenceLibrary library,
    this.engineVersion = motionCoachEngineVersion,
    this.keepsSamples = false,
    this.usualRange,
  }) : routine = withFullRests(routine),
       _library = library;

  final RoutineDefinition routine;
  final MotionReferenceLibrary _library;
  final String engineVersion;

  /// Whether measured samples are held for [takeSamples]. A routine leaves
  /// this off and discards every frame after measuring it.
  final bool keepsSamples;

  /// The usual range of an exercise in degrees. See [usualRangeOf].
  final double? Function(String exerciseId)? usualRange;

  /// Latest detected pose for the preview overlay. A separate listenable so
  /// per-frame pose updates repaint only the overlay canvas; this
  /// controller's own notifications stay gated on meaningful state changes.
  final ValueNotifier<MotionSkeletonFrame?> skeleton =
      ValueNotifier<MotionSkeletonFrame?>(null);

  /// The current movement next to the guide, updated on every frame. Like
  /// [skeleton] it has its own listenable, so a frame repaints one layer.
  final ValueNotifier<MotionGauge> gauge = ValueNotifier<MotionGauge>(
    MotionGauge.idle,
  );

  /// Gap put between the samples on either side of a pause. It is longer than
  /// any dropout the engine bridges, so a changed pose reads as a new start.
  static const int _pauseGapMs = 1500;

  /// Time a person has to stay in place, in milliseconds, before a session
  /// may start by itself.
  static const int _settleMs = 900;

  /// Time without good framing, in milliseconds, before more help is due.
  static const int _stuckMs = 9000;

  /// How long the person waits in front of the camera to be measured at rest,
  /// in milliseconds.
  static const int _waitingMs = 3500;

  /// Time out of view, in milliseconds, before the session pauses.
  static const int _awayMs = 8000;

  /// Time without a sample, in milliseconds, that belongs to no exercise. The
  /// phone can take the camera away for a call and give it back later.
  static const int _silenceMs = 1000;

  RoutineSession? _session;
  bool _disposed = false;
  final MotionFramingTracker _framing = MotionFramingTracker();
  MotionRoutinePhase _phase = MotionRoutinePhase.framing;
  bool _paused = false;
  bool _endedEarly = false;
  int _captureTimeOffsetMs = 0;

  /// Set until the first sample after a pause. Its camera can have a new
  /// clock, so only that sample can say where session time goes on.
  bool _isClockLoose = false;
  int _lastTimestampMs = -1;
  int _lastSampleTimestampMs = 0;
  int _stepIndex = 0;
  int _completedReps = 0;
  int _repSerial = 0;
  int _cueSerial = 0;
  LiveExerciseCue? _cue;
  int? _cueTimestampMs;
  ExerciseRepScore? _lastRepScore;
  double _furthest = 0;
  List<Offset>? _furthestPose;
  List<Offset>? _lastRepPose;
  MotionCorrection? _lastCorrection;
  double _restRemainingSeconds = 0;
  Map<String, Object?>? _evaluation;
  Offset? _anchor;
  int _anchoredAtMs = 0;
  int? _notReadySinceMs;

  /// The latest frames of someone who is ready and has not started.
  final List<PoseFrame> _waiting = <PoseFrame>[];
  final List<MotionPoseSample> _samples = <MotionPoseSample>[];
  int _sampleGapMs = 0;

  /// What the camera misses for the current or the next exercise.
  MotionFraming get framing => _framing.framing;
  MotionFramingStatus get framingStatus => framing.status;
  MotionRoutinePhase get phase => _phase;

  /// True once framing has been stable long enough to begin.
  bool get isFramingReady => framing.isReady;

  /// What the camera is missing while [framingStatus] asks for more of the
  /// body.
  MotionBodyPart? get hiddenPart => framing.part;

  /// Whether [hiddenPart] is in the picture but too unclear to measure.
  bool get isHiddenPartUnclear => framing.isUnclear;

  /// True once the person is well framed and has stopped walking around.
  bool get isSettled =>
      isFramingReady &&
      _anchor != null &&
      _lastSampleTimestampMs - _anchoredAtMs >= _settleMs;

  /// True after a long stretch in which the coach could not measure anyone.
  bool get isFramingStuck {
    final int? since = _notReadySinceMs;
    return since != null && _lastSampleTimestampMs - since >= _stuckMs;
  }

  /// True once the person has been out of view for so long that the session
  /// should wait for them.
  bool get isAway =>
      !_paused &&
      _phase == MotionRoutinePhase.active &&
      _framing.missingMs >= _awayMs;

  /// True when the current step is about to end by itself, because its time is
  /// over and nobody has moved for a while.
  bool get isNearTimeLimit =>
      _phase == MotionRoutinePhase.active &&
      (_session?.isEndingAt(_lastTimestampMs) ?? false);

  bool get isStarted => _session != null;
  bool get isPaused => _paused;
  bool get endedEarly => _endedEarly;
  bool get canFinishEarly =>
      _repSerial > 0 && _phase != MotionRoutinePhase.complete;
  int get stepIndex => _stepIndex;
  int get stepCount => routine.steps.length;
  RoutineStepDefinition get currentStep => routine.steps[_stepIndex];

  MotionExerciseDefinition get currentExercise =>
      motionExerciseById(currentStep.exerciseId);

  /// The step after the current one, or null on the last step.
  RoutineStepDefinition? get nextStep => _stepIndex + 1 < routine.steps.length
      ? routine.steps[_stepIndex + 1]
      : null;

  /// During rest, the exercise the person should be setting up for.
  MotionExerciseDefinition? get upcomingExercise {
    if (_phase != MotionRoutinePhase.rest) return null;
    final RoutineStepDefinition? step = nextStep;
    return step == null ? null : motionExerciseById(step.exerciseId);
  }

  int get completedRepetitions => _completedReps;
  int get targetRepetitions => currentStep.targetRepetitions;
  int get repSerial => _repSerial;
  int get cueSerial => _cueSerial;
  LiveExerciseCue? get cue => _cue;
  ExerciseRepScore? get lastRepScore => _lastRepScore;

  /// The latest suggestion of the current exercise. It outlives [cue], for
  /// someone who reads it during a pause.
  MotionCorrection? get lastCorrection => _lastCorrection;
  double get restRemainingSeconds => _restRemainingSeconds;

  /// True once a rest is over. The next exercise starts with [startNextStep].
  bool get isRestOver =>
      _phase == MotionRoutinePhase.rest && _restRemainingSeconds == 0;

  /// The `session-evaluation.v1` document, available once [phase] is
  /// [MotionRoutinePhase.complete].
  Map<String, Object?>? get evaluation => _evaluation;

  /// Fraction of the whole routine completed, for a progress indicator.
  double get progress {
    if (_phase == MotionRoutinePhase.complete) return 1;
    final int target = currentStep.targetRepetitions;
    final double withinStep = target == 0
        ? 0
        : (_completedReps / target).clamp(0.0, 1.0);
    return ((_stepIndex + withinStep) / stepCount).clamp(0.0, 1.0);
  }

  /// Begin the routine. Requires every step's template to be loaded, which
  /// [MotionReferenceLibrary.loadRoutine] guarantees.
  ///
  /// The first step starts at the most recent frame's timestamp rather than
  /// at zero: the camera clock has been running throughout framing, and
  /// seeding from zero would charge that setup time against the step's
  /// maximum duration. A long setup would end the step before the
  /// person had moved at all.
  void start() {
    if (_session != null) return;
    _begin();
    notifyListeners();
  }

  void _begin() {
    final RoutineSession session = RoutineSession(
      routine,
      engineVersion: engineVersion,
      templateLoader: _library.template,
      // A recorded exercise keeps its limit, which also limits the recording.
      longestStepS: keepsSamples ? null : 300,
      usualRomDeg: usualRange,
    );
    _session = session;
    _evaluation = null;
    _lastTimestampMs = _lastSampleTimestampMs;
    _applyEvents(session.start(_lastTimestampMs, waiting: _takeWaiting()));
  }

  /// Freeze engine time and prepare to recheck framing on the next capture.
  void pause() {
    if (_disposed || _phase == MotionRoutinePhase.complete) return;
    _paused = _session != null;
    if (_phase == MotionRoutinePhase.active) {
      _session?.currentCoach.interruptTracking();
    }
    _cue = null;
    _cueTimestampMs = null;
    gauge.value = MotionGauge.idle;
    _resetFraming();
    notifyListeners();
  }

  /// Only time from the first sample after this advances the engine and any
  /// remaining rest. An exercise needs the person in view to go on, and a rest
  /// does not.
  bool resume() {
    final bool isResting = _phase == MotionRoutinePhase.rest && !isRestOver;
    if (_disposed || !_paused || !(isFramingReady || isResting)) return false;
    _goOn();
    notifyListeners();
    return true;
  }

  void _goOn() {
    _isClockLoose = true;
    _sampleGapMs += _pauseGapMs;
    _paused = false;
  }

  bool finishEarly() {
    final RoutineSession? session = _session;
    if (_disposed || session == null || !canFinishEarly) return false;
    _endedEarly = true;
    _applyEvents(session.finishEarly());
    notifyListeners();
    return true;
  }

  /// End the current rest now. The next exercise still waits for
  /// [startNextStep].
  void skipRest() {
    if (_disposed || _paused || _phase != MotionRoutinePhase.rest) return;
    _endRest();
    notifyListeners();
  }

  void _endRest() {
    // The engine ends a rest by its own clock, so that clock moves on.
    final int leftMs = (_session!.restRemainingAt(_lastTimestampMs) * 1000)
        .ceil();
    _lastTimestampMs += leftMs;
    _captureTimeOffsetMs += leftMs;
    _restRemainingSeconds = 0;
  }

  /// Start the exercise after a rest that is over. This ends a pause as well.
  void startNextStep() {
    if (_disposed || !isRestOver) return;
    if (_paused) _goOn();
    _applyEvents(
      _session!.startNextStep(_lastTimestampMs, waiting: _takeWaiting()),
    );
    notifyListeners();
  }

  /// Leave out the exercise that has not started yet, for example because it
  /// needs more room than there is. No rest follows, because the person has
  /// just had one.
  void skipUpcomingStep() {
    if (_disposed ||
        _phase == MotionRoutinePhase.active ||
        _phase == MotionRoutinePhase.complete) {
      return;
    }
    final bool isFirst = _session == null;
    if (isFirst) _begin();
    final RoutineSession session = _session!;
    _applyEvents(
      isFirst
          ? session.skipStep(_lastTimestampMs)
          : session.skipNextStep(_lastTimestampMs),
    );
    if (_phase == MotionRoutinePhase.rest) _endRest();
    notifyListeners();
  }

  /// Hand over the measured samples, oldest first, and stop holding them.
  List<MotionPoseSample> takeSamples() {
    final List<MotionPoseSample> samples = List<MotionPoseSample>.of(_samples);
    _samples.clear();
    return samples;
  }

  void _keepSample(MotionPoseSample sample, int sessionTimestampMs) {
    if (!keepsSamples || _session == null || _paused) return;
    final int timestampMs = sessionTimestampMs + _sampleGapMs;
    if (_samples.isNotEmpty &&
        timestampMs <= _samples.last.detection.timestampMs) {
      return;
    }
    final MotionPoseDetection detection = sample.detection;
    _samples.add(
      timestampMs == detection.timestampMs
          ? sample
          : MotionPoseSample(
              detection: MotionPoseDetection(
                timestampMs: timestampMs,
                normalizedLandmarks: detection.normalizedLandmarks,
                worldLandmarks: detection.worldLandmarks,
                inferenceMs: detection.inferenceMs,
                poseCount: detection.poseCount,
              ),
              frameWidth: sample.frameWidth,
              frameHeight: sample.frameHeight,
            ),
    );
  }

  /// Feed one camera sample.
  ///
  /// Listeners are notified only when something observable changed. Samples
  /// arrive at camera rate; notifying unconditionally would rebuild the
  /// whole session screen 15-30 times a second for no visible difference.
  void handleSample(MotionPoseSample sample) {
    if (_disposed) return;
    final Object before = _observableState();
    final int silentMs = sample.detection.timestampMs - _lastSampleTimestampMs;
    _lastSampleTimestampMs = sample.detection.timestampMs;
    if (_isClockLoose && !_paused) {
      _captureTimeOffsetMs = _lastTimestampMs + 1 - _lastSampleTimestampMs;
      _isClockLoose = false;
    } else if (silentMs > _silenceMs &&
        !_paused &&
        _phase == MotionRoutinePhase.active) {
      _session?.currentCoach.interruptTracking();
      _holdClock(silentMs);
    }
    skeleton.value = MotionSkeletonFrame.fromDetection(sample.detection);
    _updateFraming(sample);

    final RoutineSession? session = _session;
    final int sessionTimestampMs =
        _lastSampleTimestampMs + _captureTimeOffsetMs;
    _keepSample(sample, sessionTimestampMs);
    if (session != null &&
        !_paused &&
        _phase != MotionRoutinePhase.complete &&
        sessionTimestampMs > _lastTimestampMs) {
      if (_phase == MotionRoutinePhase.active &&
          _framing.missingMs > MotionFramingTracker.bridgedMs) {
        session.currentCoach.addHiddenFrame();
        _holdClock(sessionTimestampMs - _lastTimestampMs);
      } else if (_phase == MotionRoutinePhase.rest) {
        // The engine starts the next exercise by itself when it gets a frame
        // after the rest. The person decides that here, so it gets none.
        _lastTimestampMs = sessionTimestampMs;
        _restRemainingSeconds = session.restRemainingAt(sessionTimestampMs);
      } else {
        _lastTimestampMs = sessionTimestampMs;
        final List<RoutineSessionEvent> events = session.addFrame(
          poseFrameFromDetection(
            sample.detection,
            timestampMs: sessionTimestampMs,
          ),
        );
        _keepFurthest(session.currentCoach.motion, sample);
        _applyEvents(events);
        if (framing.isReady) {
          _expireCue(sessionTimestampMs);
        } else {
          _cue = null;
          _cueTimestampMs = null;
        }
      }
    }
    if (session != null && !_paused && _phase == MotionRoutinePhase.active) {
      gauge.value = MotionGauge.fromMotion(
        session.currentCoach.motion,
        gauge.value,
      );
    }
    if (_observableState() != before) {
      notifyListeners();
    }
  }

  /// Keeps session time where it was [passedMs] ago, so the time of the
  /// exercise does not run out while nobody can be seen.
  void _holdClock(int passedMs) {
    _captureTimeOffsetMs -= passedMs;
    // The kept samples follow the clock of the camera instead.
    _sampleGapMs += passedMs;
    _cue = null;
    _cueTimestampMs = null;
  }

  /// Everything a listener can render, folded into one comparable value.
  /// Rest time is compared at the ceiled second, which is all the UI shows.
  Object _observableState() => Object.hash(
    framing,
    _phase,
    _stepIndex,
    _completedReps,
    _repSerial,
    _cueSerial,
    _cue,
    _restRemainingSeconds.ceil(),
    isSettled,
    isFramingStuck,
    isNearTimeLimit,
    isAway,
  );

  /// Skip the active step, keeping the movements measured so far. A paused
  /// session stays paused. No-op unless a step has started.
  void skipCurrentStep() {
    final RoutineSession? session = _session;
    if (_disposed || session == null || _phase != MotionRoutinePhase.active) {
      return;
    }
    _applyEvents(session.skipStep(_lastTimestampMs));
    _restRemainingSeconds = session.restRemainingAt(_lastTimestampMs);
    notifyListeners();
  }

  /// Abandon the run without an evaluation, e.g. the user backing out.
  void reset() {
    if (_disposed) return;
    _session = null;
    _phase = MotionRoutinePhase.framing;
    _paused = false;
    _endedEarly = false;
    _captureTimeOffsetMs = 0;
    _isClockLoose = false;
    _resetFraming();
    _lastTimestampMs = -1;
    _lastSampleTimestampMs = 0;
    _stepIndex = 0;
    _completedReps = 0;
    _repSerial = 0;
    _cueSerial = 0;
    _cue = null;
    _cueTimestampMs = null;
    _lastRepScore = null;
    _lastRepPose = null;
    _lastCorrection = null;
    _furthest = 0;
    _restRemainingSeconds = 0;
    _evaluation = null;
    _samples.clear();
    _sampleGapMs = 0;
    gauge.value = MotionGauge.idle;
    notifyListeners();
  }

  void _resetFraming() {
    skeleton.value = null;
    _framing.reset();
    _waiting.clear();
    _anchor = null;
    _notReadySinceMs = null;
  }

  void _updateFraming(MotionPoseSample sample) {
    final MotionPoseDetection detection = sample.detection;
    // During a rest, the person gets into place for the next exercise.
    final ExerciseSpec spec = (upcomingExercise ?? currentExercise).engineSpec;
    final MotionFraming now = _framing.add(
      detection,
      spec,
      isMoving:
          _phase == MotionRoutinePhase.active &&
          (_session?.currentCoach.motion.isMoving ?? false),
    );
    if (now.isReady) {
      _notReadySinceMs = null;
    } else {
      _notReadySinceMs ??= _lastSampleTimestampMs;
    }
    if (_framing.missingMs == 0) {
      _trackPlace(detection, spec);
    } else {
      _anchor = null;
    }
    if (_phase == MotionRoutinePhase.active) return;
    _waiting
      ..add(poseFrameFromDetection(detection))
      ..removeWhere(
        (PoseFrame frame) =>
            _lastSampleTimestampMs - frame.timestampMs > _waitingMs,
      );
  }

  List<PoseFrame> _takeWaiting() {
    final List<PoseFrame> waiting = List<PoseFrame>.of(_waiting);
    _waiting.clear();
    return waiting;
  }

  /// Notice when the person stops moving to their place. The hips barely move
  /// while someone waits, even with a tremor in the hands. An exercise of the
  /// feet may show nothing above the ankles.
  void _trackPlace(MotionPoseDetection detection, ExerciseSpec spec) {
    final List<MotionPoseLandmark> points = detection.normalizedLandmarks!;
    final int left =
        landmarkIndex[spec.requiredLandmarks.contains('left_hip')
            ? 'left_hip'
            : 'left_ankle']!;
    final Offset place = Offset(
      (points[left].x + points[left + 1].x) / 2,
      (points[left].y + points[left + 1].y) / 2,
    );
    final Offset? anchor = _anchor;
    if (anchor == null || (place - anchor).distance > 0.05) {
      _anchor = place;
      _anchoredAtMs = _lastSampleTimestampMs;
    }
  }

  void _applyEvents(List<RoutineSessionEvent> events) {
    for (final RoutineSessionEvent event in events) {
      switch (event) {
        case RoutineStepStarted(:final int stepIndex):
          _stepIndex = stepIndex;
          _completedReps = 0;
          _lastRepScore = null;
          _lastRepPose = null;
          _lastCorrection = null;
          _furthest = 0;
          _restRemainingSeconds = 0;
          _cue = null;
          _cueTimestampMs = null;
          _phase = MotionRoutinePhase.active;
          gauge.value = MotionGauge.idle;
        case RoutineRepetitionScored(
          :final LiveExerciseRepetition repetition,
          :final LiveExerciseCue? cue,
        ):
          _completedReps = repetition.index;
          _lastRepScore = repetition.score;
          _repSerial += 1;
          _lastRepPose = _furthestPose;
          _furthest = 0;
          if (cue != null) {
            _showCue(cue, repetition.endTimestampMs, pose: _lastRepPose);
          }
        case RoutineCueIssued(:final cue, :final timestampMs):
          _showCue(cue, timestampMs);
        case RoutineRestStarted(:final double restDurationS):
          _phase = MotionRoutinePhase.rest;
          _restRemainingSeconds = restDurationS;
          _cue = null;
          _cueTimestampMs = null;
          gauge.value = MotionGauge.idle;
          _resetFraming();
        case RoutineStepCompleted():
          break;
        case RoutineSessionCompleted(:final Map<String, Object?> evaluation):
          _phase = MotionRoutinePhase.complete;
          gauge.value = MotionGauge.idle;
          _evaluation = evaluation;
          _cue = null;
          _cueTimestampMs = null;
      }
    }
  }

  void _keepFurthest(LiveMotionState motion, MotionPoseSample sample) {
    if (!motion.isMoving) _furthest = 0;
    final List<MotionPoseLandmark>? marks =
        sample.detection.normalizedLandmarks;
    if (marks == null || marks.length != 33 || motion.progress <= _furthest) {
      return;
    }
    _furthest = motion.progress;
    _furthestPose = <Offset>[
      for (final MotionPoseLandmark mark in marks)
        Offset((1 - mark.x) * sample.frameWidth, mark.y * sample.frameHeight),
    ];
  }

  void _showCue(LiveExerciseCue cue, int timestampMs, {List<Offset>? pose}) {
    if (cue.isCorrective) _lastCorrection = (cue: cue, pose: pose);
    _cue = cue;
    _cueTimestampMs = timestampMs;
    _cueSerial += 1;
  }

  void _expireCue(int timestampMs) {
    final int? shownAt = _cueTimestampMs;
    // A correction comes with a picture to study, so it stays longer.
    final int lifetime = _cue?.isCorrective ?? false ? 6500 : 4000;
    if (shownAt != null && timestampMs - shownAt >= lifetime) {
      _cue = null;
      _cueTimestampMs = null;
    }
  }

  /// The camera driver's frame callback is torn down asynchronously, so a
  /// straggler sample can arrive after the owning State has been disposed.
  /// The flag makes that a no-op instead of a notify-after-dispose error.
  @override
  void dispose() {
    _disposed = true;
    skeleton.dispose();
    gauge.dispose();
    super.dispose();
  }
}
