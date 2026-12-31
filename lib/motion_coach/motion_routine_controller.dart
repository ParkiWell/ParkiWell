import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:motion_engine/motion_engine.dart';

import 'motion_analysis.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_live_cue.dart';
import 'motion_pose_bridge.dart';
import 'motion_raised_hand.dart';
import 'motion_reference_library.dart';
import 'motion_session_history.dart';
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

/// How long people usually rest before a seated and before a standing exercise,
/// in seconds. Changing position takes time, and more of it when standing up is
/// part of the change.
const double _seatedRestS = 20;
const double _standingRestS = 30;

/// [routine] with a rest before every next exercise, at its usual length.
///
/// The person ends each rest, so the length only serves the estimate of the
/// whole duration. Without a rest the engine would go on to the next exercise
/// by itself.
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
            ? 0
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

/// Drives a live session from the camera. A single exercise is a routine of
/// one step, so every session runs through the same path.
///
/// The engine's [RoutineSession] owns every measurement (repetitions, scoring,
/// and the final `session-evaluation.v1` document) and is driven purely by frame
/// timestamps, never a wall clock. This controller adapts camera samples into
/// pose frames and republishes the resulting state for the UI, so nothing that
/// is measured is computed here. The person decides when an exercise starts
/// and when a rest ends.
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

  /// How far the movement under way has gone, as a share of the person's own
  /// comfortable range. Like [skeleton] it has its own listenable, so a frame
  /// repaints one layer.
  final ValueNotifier<double> fill = ValueNotifier<double>(0);

  /// How long someone who keeps moving can go on with one exercise, in seconds.
  static const double _longestExerciseS = 300;

  /// Time a person has to stay in place, in milliseconds, before they count as
  /// in position.
  static const int _settleMs = 2000;

  /// Time without good framing, in milliseconds, before a second hint is due,
  /// and before the page offers help.
  static const int _stuckMs = 9000;
  static const int _helpMs = 30000;

  /// How long the person waits in front of the camera to be measured at rest,
  /// in milliseconds.
  static const int _waitingMs = 3500;

  /// Time out of view, in milliseconds, before the session pauses.
  static const int _awayMs = 8000;

  /// Time without a sample, in milliseconds, that belongs to no exercise. The
  /// phone can take the camera away for a call and give it back later.
  static const int _silenceMs = 1000;

  /// How long the hands may be out of the picture, in milliseconds, before the
  /// page stops asking for one.
  static const int _handsGoneMs = 1500;

  RoutineSession? _session;
  bool _disposed = false;
  final MotionFramingTracker _framing = MotionFramingTracker();
  final RaisedHandSign _hand = RaisedHandSign();
  bool _awaitsHand = false;
  int _handSerial = 0;
  int? _handsSeenAtMs;
  bool _startsAnyway = false;
  int _personSeenAtMs = 0;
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
  int _startedIndex = 0;
  int _completedReps = 0;
  int _repSerial = 0;
  int _promptSerial = 0;
  List<String> _prompt = const <String>[];
  late MotionLiveCue _live = MotionLiveCue(currentExercise);
  Map<String, Object?>? _evaluation;
  Offset? _anchor;
  int _anchoredAtMs = 0;
  int? _notReadySinceMs;

  /// The latest frames of someone who is ready and has not started.
  final List<PoseFrame> _waiting = <PoseFrame>[];
  final List<MotionPoseSample> _samples = <MotionPoseSample>[];
  int _sampleGapMs = 0;

  /// The stops between the kept samples. [_stoppedAfterMs] is the time of the
  /// last sample before a stop that has not ended.
  final List<RecordingBreak> _breaks = <RecordingBreak>[];
  int? _stoppedAfterMs;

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

  bool _hasMissedFor(int ms) {
    final int? since = _notReadySinceMs;
    return since != null && _lastSampleTimestampMs - since >= ms;
  }

  /// True after a long stretch in which the coach could not measure anyone.
  bool get isFramingStuck => _hasMissedFor(_stuckMs);

  /// True after so long a stretch that the hints alone have not helped.
  bool get needsPositioningHelp => _hasMissedFor(_helpMs);

  /// True once the person has been out of view for so long that the session
  /// should wait for them.
  bool get isAway =>
      !_paused &&
      _phase == MotionRoutinePhase.active &&
      (_startsAnyway
              ? _lastSampleTimestampMs - _personSeenAtMs
              : _framing.missingMs) >=
          _awayMs;

  /// Starts to wait until the person [isSettled], also when they are already in
  /// place, so that they have time to read what comes next.
  void awaitPlace() {
    _anchor = null;
    _startsAnyway = false;
  }

  /// Whether the person exercises although the camera misses a part of them.
  /// The coach then counts what it can see until the session waits again.
  bool get startsAnyway => _startsAnyway;

  /// Lets the exercise begin before [isFramingReady].
  void startAnyway() {
    _startsAnyway = true;
    _personSeenAtMs = _lastSampleTimestampMs;
  }

  /// Counts the raised hands since [awaitHand].
  int get handSerial => _handSerial;

  /// Whether the camera could notice a raised hand now.
  bool get seesHands {
    final int? seen = _handsSeenAtMs;
    return seen != null && _lastSampleTimestampMs - seen <= _handsGoneMs;
  }

  /// Starts or stops to wait for a raised hand. A hand that is up at the start
  /// has to come down first.
  void awaitHand({required bool isOn}) {
    if (_awaitsHand == isOn) return;
    _awaitsHand = isOn;
    _hand.reset();
  }

  /// True when the current step is about to end by itself, because its time is
  /// over and nobody has moved for a while.
  bool get isNearTimeLimit =>
      _phase == MotionRoutinePhase.active &&
      (_session?.isEndingAt(_lastTimestampMs) ?? false);

  /// True when the current step is about to end even if the person moves.
  bool get isAtLongestEnd =>
      _session?.isAtLongestEndAt(_lastTimestampMs) ?? false;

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

  /// During a rest, the exercise the person should be setting up for.
  MotionExerciseDefinition? get upcomingExercise =>
      _phase == MotionRoutinePhase.rest && _stepIndex + 1 < stepCount
      ? motionExerciseById(routine.steps[_stepIndex + 1].exerciseId)
      : null;

  /// The exercise that the person was last in position for. After one that was
  /// left out before its start, they are still where they were.
  MotionExerciseDefinition get placedExercise =>
      motionExerciseById(routine.steps[_startedIndex].exerciseId);

  int get completedRepetitions => _completedReps;
  int get targetRepetitions => currentStep.targetRepetitions;

  /// Every repetition of the session.
  int get repSerial => _repSerial;

  /// The instruction for the movement under way.
  MotionLiveCue get live => _live;

  /// What the coach has to say, one sentence after the other. [promptSerial]
  /// changes with every new one.
  List<String> get prompt => _prompt;
  int get promptSerial => _promptSerial;

  /// The `session-evaluation.v1` document, available once [phase] is
  /// [MotionRoutinePhase.complete].
  Map<String, Object?>? get evaluation => _evaluation;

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
      longestStepS: _longestExerciseS,
      usualRomDeg: usualRange,
    );
    _session = session;
    _evaluation = null;
    _lastTimestampMs = _lastSampleTimestampMs;
    _applyEvents(session.start(_lastTimestampMs, waiting: _takeWaiting()));
  }

  /// The evaluation document of the session as if it ended now. The session goes
  /// on afterwards.
  Map<String, Object?> evaluationSoFar() => _session!.evaluationSoFar();

  /// Freeze engine time and prepare to recheck framing on the next capture.
  void pause() {
    if (_disposed || _phase == MotionRoutinePhase.complete) return;
    _paused = _session != null;
    if (_phase == MotionRoutinePhase.active) _interrupt();
    _startsAnyway = false;
    _live.interrupt();
    fill.value = 0;
    _resetFraming();
    notifyListeners();
  }

  /// Goes on with the exercise once the person is in view. Only time from the
  /// first sample after this advances the engine.
  bool resume() {
    if (_disposed || !_paused || !(isFramingReady || _startsAnyway)) {
      return false;
    }
    _goOn();
    notifyListeners();
    return true;
  }

  void _goOn() {
    _isClockLoose = true;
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

  /// End the rest and start the next exercise. This ends a pause as well.
  void startNextStep() {
    if (_disposed || _phase != MotionRoutinePhase.rest) return;
    if (_paused) _goOn();
    _applyEvents(
      _session!.startNextStep(_lastTimestampMs, waiting: _takeWaiting()),
    );
    notifyListeners();
  }

  /// Leave out the exercise that has not started yet, for example because it
  /// needs more room than there is.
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
    notifyListeners();
  }

  /// Drops the movement under way. The kept samples continue as a held recording
  /// does, so the report learns from [breaks] where this happened.
  void _interrupt() {
    _session?.currentCoach.interruptTracking();
    _stoppedAfterMs ??= _samples.lastOrNull?.detection.timestampMs;
  }

  /// Where the session stopped, on the clock of the kept samples. A stop that
  /// has not ended lasts until the end.
  List<RecordingBreak> get breaks => <RecordingBreak>[
    ..._breaks,
    if (_stoppedAfterMs case final int afterMs)
      (
        afterMs: afterMs,
        untilMs: afterMs + const Duration(days: 1).inMilliseconds,
      ),
  ];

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
    if (_stoppedAfterMs case final int afterMs) {
      _breaks.add((afterMs: afterMs, untilMs: timestampMs));
      _stoppedAfterMs = null;
    }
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
      _interrupt();
      _holdClock(silentMs);
    }
    skeleton.value = MotionSkeletonFrame.fromDetection(sample.detection);
    _updateFraming(sample);
    if (sample.detection.hasCompletePose) {
      _personSeenAtMs = _lastSampleTimestampMs;
    }
    if (RaisedHandSign.canBeSeen(sample)) {
      _handsSeenAtMs = _lastSampleTimestampMs;
    }
    if (_awaitsHand && _hand.add(sample)) _handSerial += 1;

    final int sessionTimestampMs =
        _lastSampleTimestampMs + _captureTimeOffsetMs;
    _keepSample(sample, sessionTimestampMs);
    if (_session != null &&
        !_paused &&
        _phase != MotionRoutinePhase.complete &&
        sessionTimestampMs > _lastTimestampMs) {
      if (_phase == MotionRoutinePhase.rest) {
        // The engine starts the next exercise by itself when it gets a frame
        // after the rest. The person decides that here, so it gets none.
        _lastTimestampMs = sessionTimestampMs;
      } else {
        _measure(sample, sessionTimestampMs);
      }
    }
    if (_observableState() != before) {
      notifyListeners();
    }
  }

  void _measure(MotionPoseSample sample, int sessionTimestampMs) {
    final RoutineSession session = _session!;
    if (_framing.missingMs > MotionFramingTracker.bridgedMs &&
        !(_startsAnyway && sample.detection.hasCompletePose)) {
      session.currentCoach.addHiddenFrame();
      _holdClock(sessionTimestampMs - _lastTimestampMs);
    } else {
      _lastTimestampMs = sessionTimestampMs;
      final List<RoutineSessionEvent> events = session.addFrame(
        poseFrameFromDetection(
          sample.detection,
          timestampMs: sessionTimestampMs,
        ),
      );
      // The end of a repetition comes before the rest that follows it, so the
      // words for the next one replace those of the way back.
      _applyEvents(events);
    }
    if (_phase != MotionRoutinePhase.active) return;
    final LiveMotionState motion = session.currentCoach.motion;
    fill.value = motion.fill;
    if (framing.isReady || _startsAnyway) {
      _live.follow(motion, _lastSampleTimestampMs);
    }
  }

  /// Keeps session time where it was [passedMs] ago, so the time of the
  /// exercise does not run out while nobody can be seen.
  void _holdClock(int passedMs) {
    _captureTimeOffsetMs -= passedMs;
    // The kept samples follow the clock of the camera instead.
    _sampleGapMs += passedMs;
    _live.interrupt();
  }

  /// Everything a listener can render, folded into one comparable value.
  Object _observableState() => Object.hash(
    framing,
    _phase,
    _stepIndex,
    _completedReps,
    _repSerial,
    _promptSerial,
    _handSerial,
    Object.hash(_live.text, _live.half, _live.isOtherSide, _live.isSuggestion),
    isSettled,
    isFramingStuck,
    needsPositioningHelp,
    seesHands,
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
    notifyListeners();
  }

  void _resetFraming() {
    skeleton.value = null;
    _framing.reset();
    _hand.reset();
    _waiting.clear();
    _anchor = null;
    _notReadySinceMs = null;
    _handsSeenAtMs = null;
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
  /// while someone waits, even with a tremor in the hands. The picture may lack
  /// them in an exercise that needs only the arms or only the feet.
  void _trackPlace(MotionPoseDetection detection, ExerciseSpec spec) {
    final List<MotionPoseLandmark>? points = detection.normalizedLandmarks;
    if (points == null) return;
    final int left =
        landmarkIndex[const <String>[
          'left_hip',
          'left_shoulder',
          'left_ankle',
        ].firstWhere(spec.requiredLandmarks.contains)]!;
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
          _stepIndex = _startedIndex = stepIndex;
          _completedReps = 0;
          _live = MotionLiveCue(currentExercise);
          _phase = MotionRoutinePhase.active;
          fill.value = 0;
        case RoutineRepetitionScored(
          :final LiveExerciseRepetition repetition,
          :final LiveExerciseCue? cue,
        ):
          _completedReps = repetition.index;
          _repSerial += 1;
          _live.count(seconds: repetition.tempoS, side: repetition.side);
          if (cue != null) _take(cue);
        case RoutineCueIssued(:final cue):
          _take(cue);
        case RoutineRestStarted(:final int completedStepIndex):
          _phase = MotionRoutinePhase.rest;
          // A step that was left out before its start sends no event of its own.
          if (completedStepIndex != _stepIndex) {
            _stepIndex = completedStepIndex;
            _completedReps = 0;
          }
          fill.value = 0;
          _resetFraming();
        case RoutineStepCompleted():
          break;
        case RoutineSessionCompleted(:final Map<String, Object?> evaluation):
          _phase = MotionRoutinePhase.complete;
          fill.value = 0;
          _evaluation = evaluation;
      }
    }
  }

  void _take(LiveExerciseCue cue) {
    final List<String> lines = _live.take(cue);
    if (lines.isEmpty) return;
    _prompt = lines;
    _promptSerial += 1;
  }

  /// The camera driver's frame callback is torn down asynchronously, so a
  /// straggler sample can arrive after the owning State has been disposed.
  /// The flag makes that a no-op instead of a notify-after-dispose error.
  @override
  void dispose() {
    _disposed = true;
    skeleton.dispose();
    fill.dispose();
    super.dispose();
  }
}
