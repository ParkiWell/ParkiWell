import 'dart:math' as math;

import 'detected_movement.dart';
import 'exercise_cue.dart';
import 'exercise_specs.dart';
import 'exercise_wording.dart';
import 'live_exercise_coach.dart';
import 'live_motion.dart';
import 'movement_form.dart';
import 'reference_motion.dart';
import 'scoring.dart';

const Map<ExercisePraise, String> _praiseTexts = <ExercisePraise, String>{
  ExercisePraise.ownPace: 'Keep going at your own pace.',
  ExercisePraise.largerRange: 'Your range of motion increased.',
  ExercisePraise.slowerPace: 'Your pace was slower this time.',
  ExercisePraise.smoother: 'That repetition was smoother.',
  ExercisePraise.upright: 'Your upper body stayed upright.',
  ExercisePraise.straighterArms: 'Your arms were straighter this time.',
  ExercisePraise.largestRange: 'Your largest range of motion this session.',
  ExercisePraise.guideRange: "You reached the guide's full range.",
};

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
  bool _praisedGuideRange = false;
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
    return _give(
      const LiveExerciseCue(
        kind: ExerciseCueKind.readyToStart,
        text: "Start gently when you're ready.",
        isCorrective: false,
      ),
      now,
    );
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
    final LiveExerciseCue? cue = _give(
      const LiveExerciseCue(
        kind: ExerciseCueKind.returnToStart,
        text: "When you're ready, return to the starting position.",
        isCorrective: true,
      ),
      now,
    );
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
        final LiveExerciseCue? cue = _give(
          _correction(ExerciseCueKind.tooSmall, spec.cues.amplitude),
          now,
        );
        if (cue != null) _smallInARow = 0;
        return cue;
      case MovementOutcome.different:
        _differentInARow += 1;
        // Settling into position can look like one unfamiliar movement.
        return _differentInARow >= 2 ||
                (movement.verdict.nearestSimilarity ?? 0) >=
                    _recognizedSimilarity
            ? _give(
                _correction(
                  ExerciseCueKind.differentMovement,
                  wordingFor(spec.exerciseId).expectedCue,
                ),
                now,
              )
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
    if (!repetition.isMeasured) return _praise(ExercisePraise.counted, now);
    final LiveExerciseCue? correction =
        _correctionFor(repetition, measured, earlier);
    if (correction == null) {
      return _praise(_praiseFor(repetition, measured, earlier), now);
    }
    final int? last = _lastCorrection;
    final bool isSpaced = last == null ||
        repetition.index - last >= _repetitionsBetweenCorrections;
    if (_owesPraise) {
      // The movement did not earn praise. After a few more tries, a neutral
      // encouragement ends the silence without claiming an improvement.
      return isSpaced ? _praise(ExercisePraise.ownPace, now) : null;
    }
    if (!isSpaced || isMovingOn) return null;
    final LiveExerciseCue? given = _give(correction, now);
    if (given != null) {
      _owesPraise = true;
      _lastCorrection = repetition.index;
      _pendingCorrection = given.kind;
      _correctedRepetition = repetition;
    }
    return given;
  }

  static LiveExerciseCue _correction(ExerciseCueKind kind, String text) =>
      LiveExerciseCue(kind: kind, text: text, isCorrective: true);

  /// Returns [cue] when enough time has passed since the last one.
  ///
  /// The praise that follows a correction does not wait for the time between two
  /// prompts of its kind.
  LiveExerciseCue? _give(LiveExerciseCue cue, int now) {
    final int? last = _lastGivenMs;
    final int? same = _givenMs[cue.kind];
    final bool isAnswer = _owesPraise && cue.kind == ExerciseCueKind.positive;
    if ((last != null && now - last < _anyPromptMs) ||
        (same != null && !isAnswer && now - same < _samePromptMs)) {
      return null;
    }
    _lastGivenMs = _givenMs[cue.kind] = _quietSinceMs = now;
    return cue;
  }

  LiveExerciseCue? _praise(ExercisePraise praise, int now) {
    final LiveExerciseCue? cue = _give(
      LiveExerciseCue(
        kind: ExerciseCueKind.positive,
        praise: praise,
        text: _praiseTexts[praise] ?? spec.cues.positive,
        isCorrective: false,
      ),
      now,
    );
    if (cue == null) return null;
    _owesPraise = false;
    if (praise == ExercisePraise.guideRange) _praisedGuideRange = true;
    if (praise != ExercisePraise.ownPace) _pendingCorrection = null;
    return cue;
  }

  /// Praise what this repetition measurably did well.
  ///
  /// It needs no correction at this point. That alone can also mean that the
  /// camera missed the part in question, so each improvement checks that it
  /// was measured. How far each side moves is compared, and their timing is not,
  /// so no praise says that they moved together.
  ExercisePraise _praiseFor(
    LiveExerciseRepetition repetition,
    MovementMeasurement measured,
    List<LiveExerciseRepetition> earlier,
  ) {
    if (_correctedRepetition case final LiveExerciseRepetition corrected?) {
      final ExercisePraise? improvement = switch (_pendingCorrection) {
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
      if (improvement != null) return improvement;
    }
    if (earlier.length >= 2 &&
        measured.rangeRatio <= 1.5 &&
        earlier.every((LiveExerciseRepetition other) =>
            repetition.romDeg >= 1.05 * other.romDeg)) {
      return ExercisePraise.largestRange;
    }
    return !_praisedGuideRange && repetition.score.rangeScore >= 100
        ? ExercisePraise.guideRange
        : ExercisePraise.counted;
  }

  /// The most important correction this repetition supports, or null when
  /// nothing needs one.
  LiveExerciseCue? _correctionFor(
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
      return _correction(
        ExerciseCueKind.bothSides,
        wordingFor(spec.exerciseId).bothSidesCue,
      );
    }
    // Posture comes before size. Asking for a larger movement while the body
    // leans would encourage more leaning.
    if (sees(FormIssue.sideLean)) {
      return _correction(
        ExerciseCueKind.sideLean,
        spec.posture == ExercisePosture.seated
            ? 'Sit tall as you move.'
            : 'Hold your support and stay tall.',
      );
    }
    if (isSettled &&
        isNew(ExerciseCueKind.amplitude) &&
        repetition.romDeg < _noticeablyLessShare * (usualRomDeg ?? 0) &&
        measured.rangeRatio < 0.9 &&
        !reference.isReachedBy(measured.topDeg)) {
      return _correction(ExerciseCueKind.amplitude, spec.cues.amplitude);
    }
    if (spec.exerciseId == 'supported_shallow_knee_bend' &&
        measured.rangeRatio > 1.5) {
      return _correction(
        ExerciseCueKind.smallerRange,
        'Keep the bend small and easy.',
      );
    }
    if (repetition.side != 'both' &&
        earlier.isNotEmpty &&
        earlier.last.side == repetition.side) {
      return _correction(
        ExerciseCueKind.alternation,
        'Use your other side for the next repetition.',
      );
    }
    if (sees(FormIssue.bentElbow)) {
      return _correction(
        ExerciseCueKind.straighterElbows,
        'Keep your arms a little straighter, if comfortable.',
      );
    }
    if (sees(FormIssue.bentKnee)) {
      return _correction(
        ExerciseCueKind.straighterKnee,
        'Keep the lifted leg a little straighter, if comfortable.',
      );
    }
    if ((score.symmetryScore ?? 100) < correctionThreshold &&
        !_oneSideStayed(repetition)) {
      return _correction(
        ExerciseCueKind.symmetry,
        'Move both sides evenly, if comfortable.',
      );
    }
    // A small movement takes less time, so it is not too fast.
    if (isSettled && measured.tempoRatio < 0.5 && measured.rangeRatio >= 0.6) {
      return _correction(
        ExerciseCueKind.slowerPace,
        'Move a little slower on the next repetition.',
      );
    }
    if (measured.hesitation != null &&
        score.smoothnessScore < correctionThreshold) {
      return _correction(ExerciseCueKind.smoothness, spec.cues.smoothness);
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
