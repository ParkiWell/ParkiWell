import 'dart:math' as math;

import 'detected_movement.dart';
import 'exercise_cue.dart';
import 'exercise_specs.dart';
import 'live_exercise_coach.dart';
import 'live_motion.dart';
import 'movement_form.dart';
import 'reference_motion.dart';
import 'scoring.dart';

/// Time between two prompts, and between two prompts of the same kind.
const int _anyPromptMs = 8000;
const int _samePromptMs = 30000;

/// Repetitions between two corrections.
const int _repetitionsBetweenCorrections = 3;

/// Repetitions that are left alone before the coach comments on the range or
/// the pace. Many people begin carefully.
const int _firstRepetitions = 2;

/// Time without a movement before the coach invites the person to begin.
const int _idleMs = 12000;

/// Shortest time at the top before the coach mentions the way back. A
/// deliberate hold and a freeze both need time.
const int _heldMs = 8000;

/// Share of the person's usual range below which more range is suggested.
const double _noticeablyLessShare = 0.8;

/// Similarity to another exercise that identifies it from a single movement.
const double _recognizedSimilarity = 0.7;

/// Decides when the coach says something, and what.
///
/// One correction at a time, with a success before the next one. A correction
/// that asks for a change comes while the person rests, when the next
/// repetition can still use it.
final class ExercisePrompter {
  ExercisePrompter(
    this.spec, {
    required this.reference,
    required this.usualRomDeg,
  });

  final ExerciseSpec spec;
  final ReferenceMotion reference;
  final double? usualRomDeg;

  final Map<ExerciseCueKind, int> _givenMs = <ExerciseCueKind, int>{};
  int? _lastGivenMs;

  /// Repetition of the last correction, and the change it asked for.
  int? _lastCorrection;
  LiveExerciseRepetition? _correctedRepetition;
  ExerciseCueKind? _pendingCorrection;
  bool _owesPraise = false;
  int _smallInARow = 0;
  int _differentInARow = 0;
  int? _quietSinceMs;
  int? _heldSinceMs;
  bool _mentionedReturn = false;

  /// Start waiting for the first movement again after a break.
  void restartWait() {
    _quietSinceMs = null;
    _heldSinceMs = null;
  }

  /// The prompt that fits this moment outside of a completed repetition.
  LiveExerciseCue? forMoment(int now, LiveMotionState motion) {
    if (motion.isMoving) {
      _quietSinceMs = now;
      return _mentionReturn(now, motion);
    }
    _heldSinceMs = null;
    _mentionedReturn = false;
    if (!motion.isTracking) return null;
    if (now - (_quietSinceMs ??= now) < _idleMs) return null;
    return _give(ExerciseCueKind.readyToStart, now);
  }

  LiveExerciseCue? _mentionReturn(int now, LiveMotionState motion) {
    if (motion.phase != LiveExercisePhase.atTop || !motion.isTracking) {
      _heldSinceMs = null;
      return null;
    }
    final int since = _heldSinceMs ??= now;
    if (_mentionedReturn ||
        now - since < math.max(_heldMs, 3000 * reference.tempoS)) {
      return null;
    }
    final LiveExerciseCue? cue = _give(ExerciseCueKind.returnToStart, now);
    _mentionedReturn = cue != null;
    return cue;
  }

  /// The prompt after a movement that did not count.
  LiveExerciseCue? forUncounted(DetectedMovement movement, int now) {
    _quietSinceMs = now;
    switch (movement.outcome) {
      case MovementOutcome.tooSmall:
        _smallInARow += 1;
        if (_smallInARow < 2) return null;
        final LiveExerciseCue? cue = _give(ExerciseCueKind.tooSmall, now);
        if (cue != null) _smallInARow = 0;
        return cue;
      case MovementOutcome.different:
        _differentInARow += 1;
        // Settling into position can look like one unfamiliar movement.
        return _differentInARow >= 2 ||
                (movement.verdict.nearestSimilarity ?? 0) >=
                    _recognizedSimilarity
            ? _give(ExerciseCueKind.differentMovement, now)
            : null;
      case MovementOutcome.counted ||
            MovementOutcome.tooBrief ||
            MovementOutcome.tooLong ||
            MovementOutcome.lostFromView:
        return null;
    }
  }

  /// The prompt after a counted repetition.
  ///
  /// [isMovingOn] tells that the next movement has begun, so a correction
  /// would come too late for it.
  LiveExerciseCue? forRepetition(
    LiveExerciseRepetition repetition,
    MovementMeasurement measured, {
    required List<LiveExerciseRepetition> earlier,
    required int now,
    required bool isMovingOn,
  }) {
    _quietSinceMs = now;
    _smallInARow = 0;
    _differentInARow = 0;
    if (!repetition.isMeasured) return _answer(null, now);
    final ExerciseCueKind? correction =
        _correctionFor(repetition, measured, earlier);
    if (correction == null) {
      return _answer(_improvementIn(repetition, measured), now);
    }
    final int? last = _lastCorrection;
    final bool isSpaced = last == null ||
        repetition.index - last >= _repetitionsBetweenCorrections;
    if (_owesPraise) {
      // The correction has not helped. It stays open for a few more tries, and
      // then another one can follow.
      return isSpaced ? _answer(null, now, hasHelped: false) : null;
    }
    if (!isSpaced || isMovingOn) return null;
    final LiveExerciseCue? given = _give(correction, now);
    if (given != null) {
      _owesPraise = true;
      _lastCorrection = repetition.index;
      _pendingCorrection = correction;
      _correctedRepetition = repetition;
    }
    return given;
  }

  /// Whether a prompt of this [kind] can follow the ones before it by now.
  ///
  /// The answer to a correction does not wait for the time between two prompts
  /// of its kind.
  bool _isDue(ExerciseCueKind kind, int now) {
    final int? last = _lastGivenMs;
    final int? same = _givenMs[kind];
    final bool isAnswer = _owesPraise && kind == ExerciseCueKind.positive;
    return (last == null || now - last >= _anyPromptMs) &&
        (same == null || isAnswer || now - same >= _samePromptMs);
  }

  LiveExerciseCue? _give(
    ExerciseCueKind kind,
    int now, {
    ExercisePraise? praise,
  }) {
    if (!_isDue(kind, now)) return null;
    _lastGivenMs = _givenMs[kind] = _quietSinceMs = now;
    return LiveExerciseCue(kind, praise: praise);
  }

  /// Closes the last correction, with [praise] for what became better.
  ///
  /// Without praise the person hears nothing. The next praise then waits as
  /// after a spoken one, and the next correction does not wait at all. When the
  /// last one has not [hasHelped], a later improvement can still be praised.
  LiveExerciseCue? _answer(
    ExercisePraise? praise,
    int now, {
    bool hasHelped = true,
  }) {
    const ExerciseCueKind kind = ExerciseCueKind.positive;
    if (!_isDue(kind, now)) return null;
    final LiveExerciseCue? cue =
        praise == null ? null : _give(kind, now, praise: praise);
    _givenMs[kind] = now;
    _owesPraise = false;
    if (hasHelped) _pendingCorrection = null;
    return cue;
  }

  /// What this repetition does better than the one that was corrected.
  ///
  /// It needs no correction at this point. That alone can also mean that the
  /// camera missed the part in question, so each improvement checks that it
  /// was measured. How far each side moves is compared, and their timing is not,
  /// so no praise says that they moved together.
  ExercisePraise? _improvementIn(
    LiveExerciseRepetition repetition,
    MovementMeasurement measured,
  ) {
    final LiveExerciseRepetition? corrected = _correctedRepetition;
    if (corrected == null) return null;
    return switch (_pendingCorrection) {
      ExerciseCueKind.amplitude
          when repetition.romDeg >= 1.1 * corrected.romDeg =>
        ExercisePraise.largerRange,
      ExerciseCueKind.slowerPace when repetition.tempoS > corrected.tempoS =>
        ExercisePraise.slowerPace,
      ExerciseCueKind.smoothness when measured.hesitation != null =>
        ExercisePraise.smoother,
      ExerciseCueKind.sideLean
          when measured.checkedForm.contains(FormIssue.sideLean) =>
        ExercisePraise.upright,
      ExerciseCueKind.straighterElbows
          when measured.checkedForm.contains(FormIssue.bentElbow) =>
        ExercisePraise.straighterArms,
      _ => null,
    };
  }

  /// The most important correction this repetition supports, or null when
  /// nothing needs one.
  ExerciseCueKind? _correctionFor(
    LiveExerciseRepetition repetition,
    MovementMeasurement measured,
    List<LiveExerciseRepetition> earlier,
  ) {
    final ExerciseRepScore score = repetition.score;
    final bool isSettled = repetition.index > _firstRepetitions;
    bool sees(FormIssue issue) => repetition.form
        .any((FormObservation observation) => observation.issue == issue);
    bool isNew(ExerciseCueKind kind) => !_givenMs.containsKey(kind);

    if (_oneSideStayed(repetition) && isNew(ExerciseCueKind.bothSides)) {
      return ExerciseCueKind.bothSides;
    }
    // Posture comes before size. Asking for a larger movement while the body
    // leans would encourage more leaning.
    if (sees(FormIssue.sideLean)) {
      return ExerciseCueKind.sideLean;
    }
    if (isSettled &&
        isNew(ExerciseCueKind.amplitude) &&
        repetition.romDeg < _noticeablyLessShare * (usualRomDeg ?? 0) &&
        measured.rangeRatio < 0.9 &&
        !reference.isReachedBy(measured.topDeg)) {
      return ExerciseCueKind.amplitude;
    }
    if (spec.exerciseId == 'supported_shallow_knee_bend' &&
        measured.rangeRatio > 1.5) {
      return ExerciseCueKind.smallerRange;
    }
    if (repetition.side != 'both' &&
        earlier.isNotEmpty &&
        earlier.last.side == repetition.side) {
      return ExerciseCueKind.alternation;
    }
    if (sees(FormIssue.bentElbow)) {
      return ExerciseCueKind.straighterElbows;
    }
    if (sees(FormIssue.bentKnee)) {
      return ExerciseCueKind.straighterKnee;
    }
    if ((score.symmetryScore ?? 100) < correctionThreshold &&
        !_oneSideStayed(repetition)) {
      return ExerciseCueKind.symmetry;
    }
    // A small movement takes less time, so it is not too fast.
    if (isSettled && measured.tempoRatio < 0.5 && measured.rangeRatio >= 0.6) {
      return ExerciseCueKind.slowerPace;
    }
    if (measured.hesitation != null &&
        score.smoothnessScore < correctionThreshold) {
      return ExerciseCueKind.smoothness;
    }
    return null;
  }

  /// Whether one side stayed still in an exercise that uses both together.
  bool _oneSideStayed(LiveExerciseRepetition repetition) {
    final double? left = repetition.leftRomDeg;
    final double? right = repetition.rightRomDeg;
    return spec.laterality == ExerciseLaterality.bilateralSync &&
        left != null &&
        right != null &&
        math.min(left, right) < idleSideRatio * math.max(left, right);
  }
}
