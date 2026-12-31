/// Coaches one exercise while it happens: counts, scores, and prompts.
///
/// Everything is causal and deterministic. Frames go in with strictly
/// increasing timestamps, a score comes out with every counted repetition, and
/// every sentence is a reviewed constant. [RepetitionCounter] decides what
/// counts, and [ExercisePrompter] decides what the coach says.
library;

import 'dart:math' as math;

import 'detected_movement.dart';
import 'exercise_cue.dart';
import 'exercise_prompter.dart';
import 'exercise_specs.dart';
import 'filtering.dart';
import 'limb_tracker.dart';
import 'live_motion.dart';
import 'models.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'reference_motion.dart';
import 'repetition_counter.dart';
import 'scoring.dart';

final class LiveExerciseRepetition {
  const LiveExerciseRepetition({
    required this.index,
    required this.startTimestampMs,
    required this.peakTimestampMs,
    required this.endTimestampMs,
    required this.romDeg,
    required this.romPctOfReference,
    required this.tempoS,
    required this.leftRomDeg,
    required this.rightRomDeg,
    required this.side,
    required this.score,
    this.verdict = PatternVerdict.unseen,
    this.form = const <FormObservation>[],
    this.hiddenLandmarks = const <String>[],
  });

  final int index;
  final int startTimestampMs;
  final int peakTimestampMs;
  final int endTimestampMs;
  final double romDeg;
  final double romPctOfReference;
  final double tempoS;
  final double? leftRomDeg;
  final double? rightRomDeg;

  /// The person's own `left` or `right`, or `both`.
  final String side;
  final ExerciseRepScore score;

  /// Whether the movement looked like the coached exercise.
  final PatternVerdict verdict;
  final List<FormObservation> form;

  /// Landmarks that were out of view for too long. The repetition counts all the
  /// same, and its measurements have no part in an average or a score.
  final List<String> hiddenLandmarks;
  bool get isMeasured => hiddenLandmarks.isEmpty;
}

final class LiveExerciseDecision {
  const LiveExerciseDecision({required this.repetition, required this.cue});

  final LiveExerciseRepetition repetition;
  final LiveExerciseCue? cue;
}

final class LiveExerciseCoachConfig {
  const LiveExerciseCoachConfig({required this.reference, this.usualRomDeg});

  /// Read the reference from a raw `exercise-template.v1` document.
  factory LiveExerciseCoachConfig.fromTemplateJson(
    Map<String, Object?> template, {
    double? usualRomDeg,
  }) =>
      LiveExerciseCoachConfig(
        reference: ReferenceMotion.fromTemplate(template),
        usualRomDeg: usualRomDeg,
      );

  final ReferenceMotion reference;

  /// The range of this person in earlier sessions, or null when it is not
  /// known. The coach does not ask for more than about this much. It changes
  /// neither the count nor the score.
  final double? usualRomDeg;
}

final class LiveExerciseCoach {
  LiveExerciseCoach(this.spec, this.config);

  final ExerciseSpec spec;
  final LiveExerciseCoachConfig config;

  late final RepetitionCounter _counter =
      RepetitionCounter(spec, referenceRomDeg: config.reference.romDeg);
  late final ExercisePrompter _prompter = ExercisePrompter(
    spec,
    reference: config.reference,
    usualRomDeg: config.usualRomDeg,
  );
  final List<LiveExerciseRepetition> _completed = <LiveExerciseRepetition>[];

  /// Range of the main angle in every measured repetition.
  final List<double> _excursionsDeg = <double>[];
  int? _lastTimestampMs;
  int _totalFrames = 0;
  int _clearFrames = 0;
  LiveExerciseCue? _inProgressCue;
  LiveMotionState _motion = LiveMotionState.unseen;

  /// Range that fills the ring for this person, in degrees.
  late double _comfortableDeg =
      config.usualRomDeg ?? 0.5 * config.reference.romDeg;

  /// Whether a movement is under way.
  bool get isMoving => _counter.isMoving;

  /// Where the person is in the current movement.
  LiveMotionState get motion => _motion;

  /// Movements that were left uncounted because they looked like a different
  /// exercise.
  int get withheldRepetitions => _counter.movements
      .where((DetectedMovement movement) =>
          movement.outcome == MovementOutcome.different)
      .length;
  List<LiveExerciseRepetition> get completedRepetitions =>
      List<LiveExerciseRepetition>.unmodifiable(_completed);

  /// The completed repetitions that the camera saw well enough to measure.
  List<LiveExerciseRepetition> get measuredRepetitions =>
      <LiveExerciseRepetition>[
        for (final LiveExerciseRepetition repetition in _completed)
          if (repetition.isMeasured) repetition,
      ];
  int get totalFrames => _totalFrames;

  /// Share of frames in which every needed part was in view.
  double get coverage => _totalFrames == 0 ? 0.0 : _clearFrames / _totalFrames;

  /// A cue issued by the latest frame outside of a counted repetition.
  LiveExerciseCue? get inProgressCue => _inProgressCue;

  /// Learn the resting position from the frames just before the exercise, while
  /// the person waits for the start.
  void watchRest(Iterable<PoseFrame> waiting) => _counter.watchRest(waiting);

  /// Discard an unfinished repetition across an intentional capture break.
  /// Completed repetitions and the measured coverage are retained.
  void interruptTracking() {
    _counter.interrupt();
    _prompter.restartWait();
    _inProgressCue = null;
    _motion = LiveMotionState.unseen;
  }

  /// Count a frame without the person while the time of the exercise stands
  /// still. Someone who was away was out of view all the same.
  void addHiddenFrame() {
    _totalFrames += 1;
    interruptTracking();
  }

  /// Process one camera frame.
  LiveExerciseDecision? addFrame(PoseFrame frame) {
    final int now = frame.timestampMs;
    if (now <= (_lastTimestampMs ?? -1)) {
      throw ArgumentError('live frame timestamps must be strictly increasing');
    }
    _lastTimestampMs = now;
    _totalFrames += 1;
    _inProgressCue = null;
    final DetectedMovement? movement = _counter.add(frame);
    if (_counter.latest!.isClear) _clearFrames += 1;
    final LiveExerciseDecision? decision = _settle(movement);
    _updateMotion(now);
    if (_inProgressCue == null && decision?.cue == null) {
      _inProgressCue = _prompter.forMoment(now, _motion);
    }
    return decision;
  }

  /// End the exercise early. A repetition that was nearly back counts.
  LiveExerciseDecision? finish() => _settle(_counter.finish());

  LiveExerciseDecision? _settle(DetectedMovement? movement) {
    if (movement == null) return null;
    if (movement.outcome != MovementOutcome.counted) {
      _inProgressCue = _prompter.forUncounted(movement, _lastTimestampMs!);
      return null;
    }
    final MovementMeasurement measured = measureMovement(
      spec: spec,
      movement: movement,
      samples: _counter.samplesOf(movement),
      reference: config.reference,
    );
    final LiveExerciseRepetition repetition = LiveExerciseRepetition(
      index: _completed.length + 1,
      startTimestampMs: movement.startMs,
      peakTimestampMs: movement.peakMs,
      endTimestampMs: movement.endMs,
      romDeg: measured.romDeg,
      romPctOfReference: 100 * measured.rangeRatio,
      tempoS: measured.durationS,
      leftRomDeg: measured.leftDeg,
      rightRomDeg: measured.rightDeg,
      side: movement.side,
      score: measured.score,
      verdict: movement.verdict,
      form: measured.form,
      hiddenLandmarks: measured.hiddenLandmarks,
    );
    final LiveExerciseCue? cue = _prompter.forRepetition(
      repetition,
      measured,
      earlier: _completed,
      now: _lastTimestampMs!,
      isMovingOn: _counter.isMoving,
    );
    _completed.add(repetition);
    if (repetition.isMeasured) _learnComfortableRange(movement.excursionDeg);
    return LiveExerciseDecision(repetition: repetition, cue: cue);
  }

  /// The first two repetitions set the comfortable range. It grows when the
  /// person goes farther several times, and a tired repetition does not lower
  /// it.
  ///
  /// The ring follows the main angle, so the range is taken from it too. With
  /// one arm, it covers half of what that arm did.
  void _learnComfortableRange(double excursionDeg) {
    _excursionsDeg.add(excursionDeg);
    final List<double> latest =
        _excursionsDeg.sublist(math.max(0, _excursionsDeg.length - 3));
    _comfortableDeg = latest.length < 3
        ? median(latest)
        : math.max(_comfortableDeg, median(latest));
  }

  void _updateMotion(int now) {
    final int? seenMs = _counter.lastSeenMs;
    final LimbTracker limb = _counter.leadingLimb;
    if (seenMs == null || now - seenMs > longestHiddenMs || !limb.knowsRest) {
      _motion = LiveMotionState.unseen;
      return;
    }
    final double far = math.max(0, limb.excursionDeg);
    final double phase = _referencePhase(now, limb);
    _motion = LiveMotionState(
      phase: switch (limb.phase) {
        LimbPhase.rest => LiveExercisePhase.rest,
        LimbPhase.out =>
          limb.isAtTop ? LiveExercisePhase.atTop : LiveExercisePhase.goingOut,
        LimbPhase.back => LiveExercisePhase.comingBack,
      },
      fill: _fill(far),
      lastSide: _completed.isEmpty ? null : _completed.last.side,
      progress: far / config.reference.romDeg,
      referencePhase: phase,
      referenceProgress: phase == 0 ? 0 : config.reference.heightAt(phase),
    );
  }

  /// The ring stays empty for the small movements of a resting person, and is
  /// full a little before the comfortable range, so that it can be reached in
  /// every repetition.
  double _fill(double far) {
    final double emptyDeg = 0.35 * _counter.minimumDeg;
    final double fullDeg = math.max(0.9 * _comfortableDeg, 2 * emptyDeg);
    return ((far - emptyDeg) / (fullDeg - emptyDeg)).clamp(0.0, 1.0);
  }

  /// Where the reference would be, if it had begun with the person.
  double _referencePhase(int now, LimbTracker limb) => limb.isMoving
      ? math.min(
          1,
          _referenceStartPhase +
              (now - limb.beganMs) / 1000 / config.reference.durationS,
        )
      : 0;

  late final double _referenceStartPhase = () {
    double phase = 0;
    while (phase < 0.5 && config.reference.heightAt(phase) < 0.2) {
      phase += 0.01;
    }
    return phase;
  }();
}
