/// Causal multi-exercise live coaching: phase machine, per-rep scoring,
/// allowlisted cues.
///
/// Everything is causal and deterministic: frames go in with strictly
/// increasing timestamps, scores come out at completed-repetition boundaries,
/// and every user-visible string is a reviewed constant. The phase machine
/// follows `motion_coach_cv.live`, the Python reference engine. The exercise
/// check, form observations, and steadiness measure exist only here and are
/// shared with the offline comparison.
library;

import 'dart:math' as math;

import 'confidence.dart';
import 'exercise_specs.dart';
import 'exercise_wording.dart';
import 'features.dart';
import 'live_coach.dart' show CausalOneEuroFilter;
import 'models.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'reference_motion.dart';
import 'scoring.dart';
import 'segmentation.dart' show nearlyReturnedShare, restBeforeMovementMs;

enum LiveExercisePhase { idle, moving, returning }

enum ExerciseCueKind {
  amplitude('amplitude'),
  tempo('tempo'),
  slowerPace('slower_pace'),
  smoothness('smoothness'),
  symmetry('symmetry'),
  alternation('alternation'),
  returnToStart('return_to_start'),

  /// One side stayed still in an exercise that uses both together.
  bothSides('both_sides'),
  sideLean('side_lean'),
  straighterElbows('straighter_elbows'),
  straighterKnee('straighter_knee'),

  /// The movement went well past the size this exercise calls for.
  smallerRange('smaller_range'),

  /// The movement looked like another exercise and was not counted.
  differentMovement('different_movement'),

  /// Nothing has happened for a while.
  readyToStart('ready_to_start'),
  positive('positive');

  const ExerciseCueKind(this.code);

  final String code;
}

final class LiveExerciseCue {
  const LiveExerciseCue({
    required this.kind,
    required this.text,
    required this.isCorrective,
  });

  final ExerciseCueKind kind;
  final String text;
  final bool isCorrective;
}

final class LiveExerciseRepetition {
  const LiveExerciseRepetition({
    required this.index,
    required this.startTimestampMs,
    required this.peakTimestampMs,
    required this.endTimestampMs,
    required this.romDeg,
    required this.romPctOfReference,
    required this.tempoS,
    required this.extraReversals,
    required this.leftRomDeg,
    required this.rightRomDeg,
    required this.side,
    required this.score,
    this.hesitation = 0,
    this.verdict = PatternVerdict.unseen,
    this.form = const <FormObservation>[],
  });

  final int index;
  final int startTimestampMs;
  final int peakTimestampMs;
  final int endTimestampMs;
  final double romDeg;
  final double romPctOfReference;
  final double tempoS;
  final int extraReversals;
  final double? leftRomDeg;
  final double? rightRomDeg;
  final String side;
  final ExerciseRepScore score;

  /// Share of the moving time spent stalled, from 0 to 1.
  final double hesitation;

  /// Whether the movement looked like the coached exercise.
  final PatternVerdict verdict;
  final List<FormObservation> form;
}

/// Where the person is in the current movement, updated on every frame.
final class LiveMotionState {
  const LiveMotionState({
    required this.phase,
    required this.progress,
    required this.referencePhase,
    required this.referenceProgress,
    required this.isTracking,
  });

  static const LiveMotionState idle = LiveMotionState(
    phase: LiveExercisePhase.idle,
    progress: 0,
    referencePhase: 0,
    referenceProgress: 0,
    isTracking: false,
  );

  final LiveExercisePhase phase;

  /// Current distance from rest as a share of the reference range. A movement
  /// that reaches the full reference range reads 1, and larger ones exceed it.
  final double progress;

  /// Position in the reference repetition, from 0 at rest through the top and
  /// back to 1, for someone moving at the reference pace since this movement
  /// began.
  final double referencePhase;

  /// Height of the reference at [referencePhase], from 0 to 1. Drawn next to
  /// [progress], it shows where the guide would be right now.
  final double referenceProgress;

  /// False while the pose is missing or untrusted.
  final bool isTracking;
}

final class LiveExerciseDecision {
  const LiveExerciseDecision({required this.repetition, required this.cue});

  final LiveExerciseRepetition repetition;
  final LiveExerciseCue? cue;
}

final class LiveExerciseCoachConfig {
  const LiveExerciseCoachConfig({
    required this.referenceRomDeg,
    required this.referenceTempoS,
    this.visibilityThreshold = 0.6,
    this.minimumRomRatio = 0.25,
    this.startRatio = defaultStartRatio,
    this.returnRatio = defaultReturnRatio,
    this.reversalVelocityDegS = 3.0,
    this.minimumTempoRatio = 0.35,
    this.maximumTempoRatio = 8.0,
    this.globalCueCooldownMs = 8000,
    this.sameCueCooldownMs = 30000,
    this.minimumRepsBetweenCorrections = 3,
    this.maximumGapMs = 300,
    this.idlePromptMs = 8000,
    this.reference,
    this.usualRomDeg,
  })  : assert(referenceRomDeg > 0),
        assert(referenceTempoS > 0),
        assert(visibilityThreshold >= 0 && visibilityThreshold <= 1),
        assert(startRatio > returnRatio),
        assert(maximumTempoRatio > minimumTempoRatio);

  /// Derive thresholds from a raw `exercise-template.v1` JSON document.
  ///
  /// The live engine times repetitions from the start-threshold crossing to
  /// the return-threshold crossing, not valley-to-valley; the reference
  /// tempo is therefore measured from the template's own `reference_series`
  /// with those same thresholds — identical to the Python
  /// `LiveCoachConfig.from_template`.
  factory LiveExerciseCoachConfig.fromTemplateJson(
    Map<String, Object?> template, {
    double? usualRomDeg,
  }) {
    final String primary = template['primary_signal']! as String;
    final Map<String, Object?> rep = template['rep']! as Map<String, Object?>;
    final Map<String, Object?> rom = (rep['rom_deg']!
        as Map<String, Object?>)[primary]! as Map<String, Object?>;
    final Map<String, Object?> tempo = rep['tempo_s']! as Map<String, Object?>;
    final Map<String, Object?> referenceSeries =
        template['reference_series']! as Map<String, Object?>;
    final List<double> series = ((referenceSeries['features']!
            as Map<String, Object?>)[primary]! as List<Object?>)
        .map((Object? value) => (value! as num).toDouble())
        .toList(growable: false);
    final double samplingHz =
        (referenceSeries['sampling_hz']! as num).toDouble();
    final Map<String, Object?> policy =
        template['confidence_policy']! as Map<String, Object?>;

    double referenceTempoS = (tempo['median']! as num).toDouble();
    final double minimum = series.reduce(math.min);
    final double maximum = series.reduce(math.max);
    final double span = maximum - minimum;
    if (span > 0 && samplingHz > 0) {
      final double startLevel = minimum + defaultStartRatio * span;
      final double returnLevel = minimum + defaultReturnRatio * span;
      int? startIndex;
      for (int index = 0; index < series.length; index += 1) {
        if (series[index] >= startLevel) {
          startIndex = index;
          break;
        }
      }
      int? endIndex;
      for (int index = series.length - 1; index >= 0; index -= 1) {
        if (series[index] >= returnLevel) {
          endIndex = index;
          break;
        }
      }
      if (startIndex != null && endIndex != null && endIndex > startIndex) {
        referenceTempoS = (endIndex - startIndex) / samplingHz;
      }
    }
    return LiveExerciseCoachConfig(
      referenceRomDeg: (rom['median']! as num).toDouble(),
      referenceTempoS: referenceTempoS,
      visibilityThreshold: (policy['visibility_threshold']! as num).toDouble(),
      reference: ReferenceMotion.fromTemplate(template),
      usualRomDeg: usualRomDeg,
    );
  }

  static const double defaultStartRatio = 0.20;
  static const double defaultReturnRatio = 0.12;

  final double referenceRomDeg;
  final double referenceTempoS;
  final double visibilityThreshold;
  final double minimumRomRatio;
  final double startRatio;
  final double returnRatio;
  final double reversalVelocityDegS;
  final double minimumTempoRatio;
  final double maximumTempoRatio;
  final int globalCueCooldownMs;
  final int sameCueCooldownMs;
  final int minimumRepsBetweenCorrections;

  /// Longest dropout that does not interrupt a movement.
  final int maximumGapMs;

  /// Quiet time before the coach invites the person to begin.
  final int idlePromptMs;

  /// Reference repetition for form comparison and the live target.
  final ReferenceMotion? reference;

  /// The range of this person in earlier sessions, or null when it is not
  /// known. The coach does not ask for more than about this much, and the
  /// score does not use it. The Python engine has no such value.
  final double? usualRomDeg;
}

/// Timestamp jump that ends a movement even without a missing frame.
const int _maximumSilentGapMs = 1000;

const String _effortText = 'Keep going at your own pace.';

final class _Sample {
  const _Sample(this.frame, this.features);

  final PoseFrame frame;
  final Map<String, double> features;
}

/// Agreement with another registered exercise that identifies it confidently.
const double _recognizedSimilarity = 0.7;

/// Causal per-exercise coach: counts, scores, and cues completed reps.
final class LiveExerciseCoach {
  LiveExerciseCoach(this.spec, this.config)
      : _requiredIndices = spec.requiredLandmarks
            .map((String name) => landmarkIndex[name]!)
            .toList(growable: false);

  final ExerciseSpec spec;
  final LiveExerciseCoachConfig config;
  final List<int> _requiredIndices;
  final CausalOneEuroFilter _primaryFilter = CausalOneEuroFilter();
  final CausalOneEuroFilter _leftFilter = CausalOneEuroFilter();
  final CausalOneEuroFilter _rightFilter = CausalOneEuroFilter();
  final Map<ExerciseCueKind, int> _lastCueTimestampMs =
      <ExerciseCueKind, int>{};

  LiveExercisePhase _phase = LiveExercisePhase.idle;
  int? _lastTimestampMs;
  double? _previousFiltered;
  int? _previousFilteredTimestampMs;
  double? _previousVelocity;
  double? _baseline;
  final List<LiveExerciseRepetition> _completed = <LiveExerciseRepetition>[];
  int _totalFrames = 0;
  int _validFrames = 0;
  int? _lastGlobalCueTimestampMs;
  int? _lastCorrectionRep;
  bool _correctionNeedsPositive = false;
  int? _repStartTimestampMs;
  int? _repPeakTimestampMs;
  double _repMinimum = double.infinity;
  double _repPeak = double.negativeInfinity;
  double _leftMinimum = double.infinity;
  double _leftMaximum = double.negativeInfinity;
  double _rightMinimum = double.infinity;
  double _rightMaximum = double.negativeInfinity;
  int _reversalCount = 0;
  int? _holdStartedMs;
  int? _lastHoldSampleMs;
  bool _returnCueIssued = false;
  LiveExerciseCue? _inProgressCue;
  PoseFrame? _lastTrustedFrame;
  int? _lastValidTimestampMs;

  /// Samples of the current movement, preceded by a short stretch of rest.
  final List<_Sample> _window = <_Sample>[];
  bool _windowHadGap = false;
  int? _settledSinceMs;
  double? _idlePeak;
  int? _idleRiseStartedMs;
  int _smallAttempts = 0;
  int? _quietSinceMs;
  int _withheldRepetitions = 0;
  int _withheldInARow = 0;

  /// When tracking last came back after a gap, or null before the first gap.
  int? _resumedTimestampMs;
  bool _startWasHidden = false;

  /// Lowest resting angle seen so far.
  double _restLevel = double.infinity;
  LiveExerciseRepetition? _correctedRepetition;
  ExerciseCueKind? _pendingCorrection;
  bool _praisedFullRange = false;
  LiveMotionState _motion = LiveMotionState.idle;

  LiveExercisePhase get phase => _phase;

  /// Progress of the current movement for a live target.
  LiveMotionState get motion => _motion;

  /// Movements that were left uncounted because they looked like a different
  /// exercise.
  int get withheldRepetitions => _withheldRepetitions;
  List<LiveExerciseRepetition> get completedRepetitions =>
      List<LiveExerciseRepetition>.unmodifiable(_completed);
  int get totalFrames => _totalFrames;
  double get coverage => _totalFrames == 0 ? 0.0 : _validFrames / _totalFrames;

  /// A cue issued by the latest frame outside of a counted repetition.
  LiveExerciseCue? get inProgressCue => _inProgressCue;

  /// Discard an unfinished repetition across an intentional capture break.
  /// Completed repetitions and the measured tracking coverage are retained.
  void interruptTracking() => _invalidateTracking();

  /// Count a frame without the person while the time of the exercise stands
  /// still. Someone who was away was out of view all the same.
  void addHiddenFrame() {
    _totalFrames += 1;
    _invalidateTracking();
  }

  void reset() {
    _phase = LiveExercisePhase.idle;
    _lastTimestampMs = null;
    _previousFiltered = null;
    _previousFilteredTimestampMs = null;
    _previousVelocity = null;
    _baseline = null;
    _completed.clear();
    _totalFrames = 0;
    _validFrames = 0;
    _lastGlobalCueTimestampMs = null;
    _lastCueTimestampMs.clear();
    _lastCorrectionRep = null;
    _correctionNeedsPositive = false;
    _inProgressCue = null;
    _withheldRepetitions = 0;
    _withheldInARow = 0;
    _resumedTimestampMs = null;
    _startWasHidden = false;
    _restLevel = double.infinity;
    _correctedRepetition = null;
    _pendingCorrection = null;
    _praisedFullRange = false;
    _invalidateTracking();
  }

  /// Process one camera frame of 33 world landmarks.
  LiveExerciseDecision? addFrame(PoseFrame frame) {
    _checkTimestamp(frame.timestampMs);
    _totalFrames += 1;
    final List<PoseLandmark>? points = frame.landmarks;
    if (points == null || !_isTrusted(frame)) {
      return _handleMissingFrame(frame.timestampMs);
    }
    _lastTrustedFrame = frame;
    return _advance(computeFrameFeatures(points, spec), frame);
  }

  /// Process one frame of precomputed features (used by tests and parity).
  LiveExerciseDecision? addFeatures(
    Map<String, double> features,
    int timestampMs,
  ) {
    _checkTimestamp(timestampMs);
    _totalFrames += 1;
    return _advance(
      features,
      PoseFrame(timestampMs: timestampMs, landmarks: null),
    );
  }

  bool _isTrusted(PoseFrame frame) {
    final List<PoseLandmark> points = frame.landmarks!;
    if (points.length != 33 ||
        !_requiredIndices.every(
          (int index) =>
              points[index].position?.isFinite == true &&
              points[index].visibility.isFinite &&
              points[index].visibility >= config.visibilityThreshold,
        )) {
      return false;
    }
    // A pose that jumps further than a person can move belongs to someone
    // else or to a misplaced skeleton. It is treated as missing, so a brief
    // jump is skipped and a lasting one ends the movement.
    final PoseFrame? previous = _lastTrustedFrame;
    final double? speed = previous == null
        ? null
        : normalizedPoseSpeed(previous, frame, _requiredIndices);
    return speed == null || speed <= maximumPlausiblePoseSpeed;
  }

  LiveExerciseDecision? _handleMissingFrame(int timestampMs) {
    final int? last = _lastValidTimestampMs;
    LiveExerciseDecision? decision;
    if (last == null || timestampMs - last > config.maximumGapMs) {
      // The full range has been seen once the limb is nearly back, so losing
      // the last moment of the return does not void the repetition.
      if (last != null &&
          _phase == LiveExercisePhase.returning &&
          _previousFiltered! - _repMinimum <=
              nearlyReturnedShare * (_repPeak - _repMinimum)) {
        decision = _completeRepetition(last);
      }
      final LiveExerciseCue? cue = _inProgressCue;
      _invalidateTracking();
      _inProgressCue = cue;
    } else {
      _windowHadGap = true;
      _motion = LiveMotionState(
        phase: _phase,
        progress: _motion.progress,
        referencePhase: _motion.referencePhase,
        referenceProgress: _motion.referenceProgress,
        isTracking: false,
      );
    }
    return decision;
  }

  LiveExerciseDecision? _advance(
    Map<String, double> features,
    PoseFrame frame,
  ) {
    final int timestampMs = frame.timestampMs;
    final double primary = features[spec.primarySignal] ?? double.nan;
    double left = double.nan;
    double right = double.nan;
    if (spec.sideFeatures != null) {
      left = features[spec.sideFeatures![0]] ?? double.nan;
      right = features[spec.sideFeatures![1]] ?? double.nan;
    }
    if (!primary.isFinite ||
        (spec.sideFeatures != null && !(left.isFinite && right.isFinite))) {
      return _handleMissingFrame(timestampMs);
    }
    final int? lastValid = _lastValidTimestampMs;
    if (lastValid != null && timestampMs - lastValid > _maximumSilentGapMs) {
      _invalidateTracking();
    }
    if (_lastValidTimestampMs == null && _validFrames > 0) {
      _resumedTimestampMs = timestampMs;
    }
    _lastValidTimestampMs = timestampMs;
    _validFrames += 1;
    _window.add(_Sample(frame, features));

    final double mean = _primaryFilter.filter(primary, timestampMs);
    if (spec.sideFeatures != null) {
      left = _leftFilter.filter(left, timestampMs);
      right = _rightFilter.filter(right, timestampMs);
    }
    final double velocity = _velocity(mean, timestampMs);
    _baseline ??= mean;
    _quietSinceMs ??= timestampMs;

    LiveExerciseDecision? decision;
    final double rom = config.referenceRomDeg;
    switch (_phase) {
      case LiveExercisePhase.idle:
        _updateIdleBaseline(mean);
        if (mean - _baseline! >= config.startRatio * rom && velocity > 0) {
          _beginRepetition(mean, left, right, timestampMs);
        } else {
          _trimIdleWindow(timestampMs);
          _watchForSmallAttempt(mean, timestampMs);
        }
      case LiveExercisePhase.moving:
        _updateRepetition(mean, left, right, velocity, timestampMs);
        final double amplitude = _repPeak - _repMinimum;
        if (velocity < -config.reversalVelocityDegS &&
            amplitude >= config.minimumRomRatio * rom) {
          _phase = LiveExercisePhase.returning;
        } else if (mean - _baseline! <= config.returnRatio * rom &&
            amplitude < config.minimumRomRatio * rom) {
          // A false start returned to baseline: abandon it quietly so it
          // cannot swallow the next real repetition.
          _abandonRepetition();
          _noteSmallAttempt(timestampMs);
        } else if (_repetitionOverdue(timestampMs)) {
          _abandonRepetition();
        } else {
          _guideHeldMovement(mean, velocity, timestampMs);
        }
      case LiveExercisePhase.returning:
        _updateRepetition(mean, left, right, velocity, timestampMs);
        if (mean - _baseline! <= config.returnRatio * rom ||
            _hasSettled(mean, velocity, timestampMs)) {
          decision = _completeRepetition(timestampMs);
        } else if (_repetitionOverdue(timestampMs)) {
          _abandonRepetition();
        }
    }
    _updateMotion(mean, timestampMs);
    if (_phase == LiveExercisePhase.idle && decision?.cue == null) {
      _inviteToStart(timestampMs);
    }
    return decision;
  }

  void _updateMotion(double mean, int timestampMs) {
    final int? start = _repStartTimestampMs;
    final ReferenceMotion? reference = config.reference;
    double referencePhase = 0;
    double referenceProgress = 0;
    if (_phase != LiveExercisePhase.idle && start != null) {
      final double elapsed = (timestampMs - start) / 1000;
      if (reference == null) {
        referencePhase = (elapsed / config.referenceTempoS).clamp(0.0, 1.0);
        referenceProgress = math.sin(math.pi * referencePhase);
      } else {
        // The movement is noticed only after it has begun, so the reference
        // starts from the height that triggers detection.
        referencePhase = (_referenceStartPhase + elapsed / reference.durationS)
            .clamp(0.0, 1.0);
        referenceProgress = reference.heightAt(referencePhase);
      }
    }
    _motion = LiveMotionState(
      phase: _phase,
      progress: math.max(0, (mean - _baseline!) / config.referenceRomDeg),
      referencePhase: referencePhase,
      referenceProgress: referenceProgress,
      isTracking: true,
    );
  }

  late final double _referenceStartPhase = () {
    double phase = 0;
    while (
        phase < 0.5 && config.reference!.heightAt(phase) < config.startRatio) {
      phase += 0.01;
    }
    return phase;
  }();

  /// Keep about a third of a second of rest, which the exercise check needs
  /// as the starting pose.
  void _trimIdleWindow(int timestampMs) {
    while (_window.length > 3 &&
        timestampMs - _window.first.frame.timestampMs > 350) {
      _window.removeAt(0);
    }
  }

  /// Notice movements that rise and fall below the size that counts.
  void _watchForSmallAttempt(double mean, int timestampMs) {
    final double rise = mean - _baseline!;
    final double threshold = math.max(3, 0.10 * config.referenceRomDeg);
    final double? peak = _idlePeak;
    if (peak == null) {
      if (rise >= threshold) {
        _idlePeak = rise;
        _idleRiseStartedMs = timestampMs;
      }
    } else if (rise > peak) {
      _idlePeak = rise;
    } else if (rise < 0.4 * peak) {
      final bool deliberate = timestampMs - _idleRiseStartedMs! >= 400;
      _idlePeak = null;
      if (deliberate) {
        _noteSmallAttempt(timestampMs);
      }
    }
  }

  void _noteSmallAttempt(int timestampMs) {
    _smallAttempts += 1;
    if (_smallAttempts >= 2 &&
        _issueOutsideRepetition(
          ExerciseCueKind.amplitude,
          spec.cues.amplitude,
          timestampMs,
          isCorrective: true,
        )) {
      _smallAttempts = 0;
    }
  }

  void _inviteToStart(int timestampMs) {
    if (_inProgressCue == null &&
        timestampMs - _quietSinceMs! >= config.idlePromptMs) {
      _issueOutsideRepetition(
        ExerciseCueKind.readyToStart,
        "Start gently when you're ready.",
        timestampMs,
        isCorrective: false,
      );
    }
  }

  /// Issue a cue that does not belong to a counted repetition. Returns
  /// whether the cooldowns allowed it.
  bool _issueOutsideRepetition(
    ExerciseCueKind kind,
    String text,
    int timestampMs, {
    required bool isCorrective,
  }) {
    if (!_cooldownAllows(kind, timestampMs)) {
      return false;
    }
    _recordCue(kind, timestampMs);
    if (isCorrective) {
      _correctionNeedsPositive = true;
      _lastCorrectionRep = _completed.length;
    }
    _quietSinceMs = timestampMs;
    _inProgressCue = LiveExerciseCue(
      kind: kind,
      text: text,
      isCorrective: isCorrective,
    );
    return true;
  }

  void _recordCue(ExerciseCueKind kind, int timestampMs) {
    _lastGlobalCueTimestampMs = timestampMs;
    _lastCueTimestampMs[kind] = timestampMs;
  }

  /// Whether the limb came to rest a little above its starting position.
  ///
  /// People often rest higher after a movement than before it, and the return
  /// threshold alone would then never be reached.
  bool _hasSettled(double mean, double velocity, int timestampMs) {
    final double amplitude = _repPeak - _repMinimum;
    if (mean - _repMinimum > nearlyReturnedShare * amplitude ||
        velocity.abs() > 5) {
      _settledSinceMs = null;
      return false;
    }
    final int since = _settledSinceMs ??= timestampMs;
    return timestampMs - since >= 250;
  }

  bool _repetitionOverdue(int timestampMs) {
    final int? start = _repStartTimestampMs;
    if (start == null) {
      return false;
    }
    final double limitMs =
        config.maximumTempoRatio * config.referenceTempoS * 1000;
    return timestampMs - start > limitMs;
  }

  void _guideHeldMovement(double value, double velocity, int timestampMs) {
    if (_returnCueIssued) return;
    final bool holding =
        value - _baseline! >= config.minimumRomRatio * config.referenceRomDeg &&
            velocity.abs() < 3;
    if (!holding) {
      _holdStartedMs = null;
      _lastHoldSampleMs = null;
      return;
    }
    final int? previous = _lastHoldSampleMs;
    if (previous == null || timestampMs - previous > 500) {
      _holdStartedMs = timestampMs;
    }
    _lastHoldSampleMs = timestampMs;
    final double thresholdMs = math.max(2300, 800 * config.referenceTempoS);
    const ExerciseCueKind kind = ExerciseCueKind.returnToStart;
    if (timestampMs - _holdStartedMs! < thresholdMs ||
        !_cooldownAllows(kind, timestampMs)) {
      return;
    }
    _returnCueIssued = true;
    _recordCue(kind, timestampMs);
    _inProgressCue = const LiveExerciseCue(
      kind: kind,
      text: "When you're ready, return to the starting position.",
      isCorrective: true,
    );
  }

  void _abandonRepetition() {
    _phase = LiveExercisePhase.idle;
    if (_baseline != null && _repMinimum.isFinite) {
      _baseline = math.min(_baseline!, _repMinimum);
    }
    _clearRepetition();
  }

  void _checkTimestamp(int timestampMs) {
    final int? last = _lastTimestampMs;
    if (last != null && timestampMs <= last) {
      throw ArgumentError('live frame timestamps must be strictly increasing');
    }
    _lastTimestampMs = timestampMs;
    _inProgressCue = null;
  }

  double _velocity(double mean, int timestampMs) {
    final double? previous = _previousFiltered;
    final int? previousTimestamp = _previousFilteredTimestampMs;
    _previousFiltered = mean;
    _previousFilteredTimestampMs = timestampMs;
    if (previous == null || previousTimestamp == null) {
      return 0.0;
    }
    return (mean - previous) / ((timestampMs - previousTimestamp) / 1000);
  }

  void _updateIdleBaseline(double mean) {
    if (mean <= _baseline! + config.returnRatio * config.referenceRomDeg) {
      // Follow a drop quickly. After tracking resumes partway through a
      // movement, a stale high baseline would shorten the next repetition.
      final double rate = mean < _baseline! ? 0.25 : 0.02;
      _baseline = (1 - rate) * _baseline! + rate * mean;
    }
    _restLevel = math.min(_restLevel, _baseline!);
  }

  /// Whether the movement was probably under way before tracking came back:
  /// it starts almost at once, or from well above the usual resting angle.
  bool _missedStart(int timestampMs) {
    final int? resumed = _resumedTimestampMs;
    if (resumed == null) {
      return false;
    }
    final int visibleMs = timestampMs - resumed;
    return visibleMs < restBeforeMovementMs ||
        (visibleMs < 1000 &&
            _baseline! >
                _restLevel + config.returnRatio * config.referenceRomDeg);
  }

  void _beginRepetition(
    double mean,
    double left,
    double right,
    int timestampMs,
  ) {
    _phase = LiveExercisePhase.moving;
    _startWasHidden = _missedStart(timestampMs);
    _repStartTimestampMs = timestampMs;
    _repPeakTimestampMs = timestampMs;
    _repMinimum = math.min(_baseline!, mean);
    _repPeak = mean;
    _leftMinimum = left;
    _leftMaximum = left;
    _rightMinimum = right;
    _rightMaximum = right;
    _reversalCount = 0;
    _previousVelocity = null;
    _idlePeak = null;
  }

  void _updateRepetition(
    double mean,
    double left,
    double right,
    double velocity,
    int timestampMs,
  ) {
    _repMinimum = math.min(_repMinimum, mean);
    if (mean > _repPeak) {
      _repPeak = mean;
      _repPeakTimestampMs = timestampMs;
    }
    if (left.isFinite) {
      _leftMinimum = math.min(_leftMinimum, left);
      _leftMaximum = math.max(_leftMaximum, left);
    }
    if (right.isFinite) {
      _rightMinimum = math.min(_rightMinimum, right);
      _rightMaximum = math.max(_rightMaximum, right);
    }
    final double? previousVelocity = _previousVelocity;
    if (previousVelocity != null &&
        velocity.abs() > 0.5 &&
        previousVelocity.abs() > 0.5 &&
        (velocity > 0) != (previousVelocity > 0)) {
      _reversalCount += 1;
    }
    if (velocity.abs() > 0.5) {
      _previousVelocity = velocity;
    }
  }

  LiveExerciseDecision? _completeRepetition(int timestampMs) {
    final int? start = _repStartTimestampMs;
    final int? peak = _repPeakTimestampMs;
    final double rom = _repPeak - _repMinimum;
    final double tempoS = start == null ? 0.0 : (timestampMs - start) / 1000;
    final bool accepted = start != null &&
        peak != null &&
        rom >= config.minimumRomRatio * config.referenceRomDeg &&
        tempoS >= config.minimumTempoRatio * config.referenceTempoS &&
        tempoS <= config.maximumTempoRatio * config.referenceTempoS;
    _phase = LiveExercisePhase.idle;
    _baseline =
        _baseline == null ? _repMinimum : math.min(_baseline!, _repMinimum);
    _quietSinceMs = timestampMs;
    if (!accepted) {
      _clearRepetition();
      if (rom >= config.minimumRomRatio * config.referenceRomDeg &&
          tempoS < config.minimumTempoRatio * config.referenceTempoS) {
        _issueOutsideRepetition(
          ExerciseCueKind.slowerPace,
          'Try that again, a little slower.',
          timestampMs,
          isCorrective: true,
        );
      }
      return null;
    }
    // The visible range of a movement that was under way before tracking came
    // back is only a lower bound, so it cannot show that the range was small.
    if (_startWasHidden && rom < 0.85 * config.referenceRomDeg) {
      _clearRepetition();
      return null;
    }
    final MovementMeasurement measurement = _measureWindow();
    if (measurement.verdict.match == ExerciseMatch.different) {
      _withheldRepetitions += 1;
      _withheldInARow += 1;
      _clearRepetition();
      // Settling into position can look like one unfamiliar movement, so a
      // single one is mentioned only when it clearly is another exercise.
      final double nearest = measurement.verdict.nearestSimilarity ?? 0;
      if (_withheldInARow >= 2 || nearest >= _recognizedSimilarity) {
        _issueOutsideRepetition(
          ExerciseCueKind.differentMovement,
          wordingFor(spec.exerciseId).expectedCue,
          timestampMs,
          isCorrective: true,
        );
      }
      return null;
    }
    _withheldInARow = 0;
    _smallAttempts = 0;

    double? leftRom;
    double? rightRom;
    double? symmetry;
    String side = 'both';
    if (spec.sideFeatures != null) {
      leftRom = _finiteRom(_leftMinimum, _leftMaximum);
      rightRom = _finiteRom(_rightMinimum, _rightMaximum);
      if (spec.laterality == ExerciseLaterality.alternating) {
        side = 'unknown';
        if (leftRom != null &&
            rightRom != null &&
            (leftRom - rightRom).abs() >= 0.18 * math.max(leftRom, rightRom)) {
          side = leftRom >= rightRom ? 'left' : 'right';
        }
      } else if (leftRom != null && rightRom != null) {
        final double larger = math.max(leftRom, rightRom);
        symmetry = larger > 0 ? math.min(leftRom, rightRom) / larger : 0.0;
      }
    } else {
      side = measurement.directionSide ?? side;
    }

    final int extraReversals = math.max(0, _reversalCount - 1);
    final double romRatio = rom / config.referenceRomDeg;
    final double tempoRatio = tempoS / config.referenceTempoS;
    final double hesitation = measurement.hesitation ?? 0;
    final ExerciseRepScore score = scoreRepetition(
      romRatio: romRatio,
      tempoRatio: tempoRatio,
      hesitation: hesitation,
      sideRatio: measurement.sidesComparable ? symmetry : null,
      formDifferences: measurement.form.length,
    );
    final LiveExerciseRepetition repetition = LiveExerciseRepetition(
      index: _completed.length + 1,
      startTimestampMs: start,
      peakTimestampMs: peak,
      endTimestampMs: timestampMs,
      romDeg: rom,
      romPctOfReference: 100.0 * romRatio,
      tempoS: tempoS,
      extraReversals: extraReversals,
      leftRomDeg: leftRom,
      rightRomDeg: rightRom,
      side: side,
      score: score,
      hesitation: hesitation,
      verdict: measurement.verdict,
      form: measurement.form,
    );
    _completed.add(repetition);
    final LiveExerciseCue? cue = _selectCue(repetition, measurement);
    _clearRepetition();
    return LiveExerciseDecision(repetition: repetition, cue: cue);
  }

  MovementMeasurement _measureWindow() => measureMovement(
        spec: spec,
        frames: <PoseFrame>[for (final _Sample sample in _window) sample.frame],
        timestampsMs: <int>[
          for (final _Sample sample in _window) sample.frame.timestampMs,
        ],
        features: <String, List<double>>{
          for (final String name in spec.features.keys)
            name: <double>[
              for (final _Sample sample in _window)
                sample.features[name] ?? double.nan,
            ],
        },
        reference: config.reference,
      );

  LiveExerciseCue? _selectCue(
    LiveExerciseRepetition repetition,
    MovementMeasurement measurement,
  ) {
    final int timestampMs = repetition.endTimestampMs;
    final LiveExerciseCue? correction = _correctionFor(repetition);
    if (correction != null) {
      final int? lastCorrection = _lastCorrectionRep;
      final bool spaced = lastCorrection == null ||
          repetition.index - lastCorrection >=
              config.minimumRepsBetweenCorrections;
      if (_correctionNeedsPositive) {
        // The movement did not earn praise. After a few more tries, a neutral
        // encouragement ends the silence without claiming an improvement.
        return spaced ? _praise(_effortText, timestampMs) : null;
      }
      if (!spaced || !_cooldownAllows(correction.kind, timestampMs)) {
        return null;
      }
      _recordCue(correction.kind, timestampMs);
      _correctionNeedsPositive = true;
      _lastCorrectionRep = repetition.index;
      _pendingCorrection = correction.kind;
      _correctedRepetition = repetition;
      return correction;
    }
    return _praise(_praiseFor(repetition, measurement), timestampMs);
  }

  LiveExerciseCue? _praise(String text, int timestampMs) {
    if (!_cooldownAllows(ExerciseCueKind.positive, timestampMs)) {
      return null;
    }
    _recordCue(ExerciseCueKind.positive, timestampMs);
    _correctionNeedsPositive = false;
    if (text != _effortText) {
      _pendingCorrection = null;
    }
    return LiveExerciseCue(
      kind: ExerciseCueKind.positive,
      text: text,
      isCorrective: false,
    );
  }

  /// Praise what this repetition measurably did well.
  ///
  /// It needs no correction at this point. That alone can also mean that the
  /// camera missed the part in question, so each improvement checks that it
  /// was measured.
  String _praiseFor(
    LiveExerciseRepetition repetition,
    MovementMeasurement measurement,
  ) {
    final LiveExerciseRepetition? corrected = _correctedRepetition;
    if (corrected != null) {
      final String? improvement = switch (_pendingCorrection) {
        ExerciseCueKind.amplitude
            when repetition.romDeg >= 1.1 * corrected.romDeg =>
          'Your range of motion increased.',
        ExerciseCueKind.slowerPace when repetition.tempoS > corrected.tempoS =>
          'Your pace was slower this time.',
        // Steadiness is not judged across a tracking gap.
        ExerciseCueKind.smoothness
            when measurement.hesitation != null && !_windowHadGap =>
          'That repetition was smoother.',
        ExerciseCueKind.sideLean
            when measurement.checkedForm.contains(FormIssue.sideLean) =>
          'Your upper body stayed upright.',
        ExerciseCueKind.straighterElbows
            when measurement.checkedForm.contains(FormIssue.bentElbow) =>
          'Your arms were straighter this time.',
        ExerciseCueKind.bothSides ||
        ExerciseCueKind.symmetry when repetition.score.symmetryScore != null =>
          'Both sides moved together.',
        _ => null,
      };
      if (improvement != null) {
        return improvement;
      }
    }
    final Iterable<double> earlier = _completed
        .take(_completed.length - 1)
        .map((LiveExerciseRepetition rep) => rep.romDeg);
    if (earlier.length >= 2 &&
        repetition.romDeg >= 1.05 * earlier.reduce(math.max) &&
        repetition.romPctOfReference <= 150) {
      return 'Your largest range of motion this session.';
    }
    if (!_praisedFullRange && repetition.score.rangeScore >= 100) {
      _praisedFullRange = true;
      return "You reached the guide's full range.";
    }
    return spec.cues.positive;
  }

  /// The most important correction this repetition supports, or null when
  /// nothing needs one.
  LiveExerciseCue? _correctionFor(LiveExerciseRepetition repetition) {
    LiveExerciseCue cue(ExerciseCueKind kind, String text) =>
        LiveExerciseCue(kind: kind, text: text, isCorrective: true);
    final ExerciseRepScore score = repetition.score;
    final double? sideRatio = repetition.leftRomDeg == null ||
            repetition.rightRomDeg == null ||
            spec.laterality != ExerciseLaterality.bilateralSync
        ? null
        : math.min(repetition.leftRomDeg!, repetition.rightRomDeg!) /
            math.max(
              1e-9,
              math.max(repetition.leftRomDeg!, repetition.rightRomDeg!),
            );
    final Set<FormIssue> form = <FormIssue>{
      for (final FormObservation observation in repetition.form)
        observation.issue,
    };
    if (sideRatio != null && sideRatio < idleSideRatio) {
      return cue(
        ExerciseCueKind.bothSides,
        wordingFor(spec.exerciseId).bothSidesCue,
      );
    }
    // Posture comes before size. Asking for a larger movement while the body
    // leans would encourage more leaning.
    if (form.contains(FormIssue.sideLean)) {
      return cue(
        ExerciseCueKind.sideLean,
        spec.posture == ExercisePosture.seated
            ? 'Sit tall as you move.'
            : 'Hold your support and stay tall.',
      );
    }
    final double? usual = config.usualRomDeg;
    if (score.rangeScore < correctionThreshold &&
        (usual == null || repetition.romDeg < usualRangeShare * usual)) {
      return cue(ExerciseCueKind.amplitude, spec.cues.amplitude);
    }
    if (spec.exerciseId == 'supported_shallow_knee_bend' &&
        repetition.romPctOfReference > 150) {
      return cue(ExerciseCueKind.smallerRange, 'Keep the bend small and easy.');
    }
    if (_repeatedSameSide(repetition)) {
      return cue(
        ExerciseCueKind.alternation,
        'Use your other side for the next repetition.',
      );
    }
    if (form.contains(FormIssue.bentElbow)) {
      return cue(
        ExerciseCueKind.straighterElbows,
        'Keep your arms a little straighter, if comfortable.',
      );
    }
    if (form.contains(FormIssue.bentKnee)) {
      return cue(
        ExerciseCueKind.straighterKnee,
        'Keep the lifted leg a little straighter, if comfortable.',
      );
    }
    if ((score.symmetryScore ?? 100) < correctionThreshold) {
      return cue(
        ExerciseCueKind.symmetry,
        'Move both sides evenly, if comfortable.',
      );
    }
    if (score.tempoScore < correctionThreshold) {
      final bool fast = repetition.tempoS < config.referenceTempoS;
      return fast
          ? cue(ExerciseCueKind.slowerPace,
              'Move a little slower on the next repetition.')
          : cue(ExerciseCueKind.tempo, spec.cues.tempo);
    }
    // Landmarks jitter around a dropout, so an interrupted movement is not
    // evidence of unsteadiness.
    if (score.smoothnessScore < correctionThreshold && !_windowHadGap) {
      return cue(ExerciseCueKind.smoothness, spec.cues.smoothness);
    }
    return null;
  }

  bool _repeatedSameSide(LiveExerciseRepetition repetition) =>
      (repetition.side == 'left' || repetition.side == 'right') &&
      _completed.length >= 2 &&
      _completed[_completed.length - 2].side == repetition.side;

  bool _cooldownAllows(ExerciseCueKind kind, int timestampMs) {
    final int? lastGlobal = _lastGlobalCueTimestampMs;
    if (lastGlobal != null &&
        timestampMs - lastGlobal < config.globalCueCooldownMs) {
      return false;
    }
    final int? lastSame = _lastCueTimestampMs[kind];
    return lastSame == null ||
        timestampMs - lastSame >= config.sameCueCooldownMs;
  }

  void _invalidateTracking() {
    _phase = LiveExercisePhase.idle;
    _lastTrustedFrame = null;
    _lastValidTimestampMs = null;
    _idlePeak = null;
    _quietSinceMs = null;
    _motion = LiveMotionState.idle;
    _baseline = null;
    _previousFiltered = null;
    _previousFilteredTimestampMs = null;
    _clearRepetition();
    _primaryFilter.reset();
    _leftFilter.reset();
    _rightFilter.reset();
    _inProgressCue = null;
  }

  void _clearRepetition() {
    _window.clear();
    _windowHadGap = false;
    _settledSinceMs = null;
    _repStartTimestampMs = null;
    _repPeakTimestampMs = null;
    _repMinimum = double.infinity;
    _repPeak = double.negativeInfinity;
    _leftMinimum = double.infinity;
    _leftMaximum = double.negativeInfinity;
    _rightMinimum = double.infinity;
    _rightMaximum = double.negativeInfinity;
    _reversalCount = 0;
    _previousVelocity = null;
    _holdStartedMs = null;
    _lastHoldSampleMs = null;
    _returnCueIssued = false;
  }

  static double? _finiteRom(double minimum, double maximum) {
    if (minimum.isFinite && maximum.isFinite) {
      return maximum - minimum;
    }
    return null;
  }
}
