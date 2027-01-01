/// Compares a recorded session with its reference, repetition by repetition.
library;

import 'dart:math' as math;

import 'confidence.dart';
import 'detected_movement.dart';
import 'discarded_movement.dart';
import 'exercise_specs.dart';
import 'filtering.dart';
import 'models.dart';
import 'motion_sample.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'phase_timing.dart';
import 'reference_motion.dart';
import 'repetition_counter.dart';
import 'scoring.dart';
import 'tracking_quality.dart';

/// One accepted repetition. Times count from the first frame of the
/// recording, so they can be used to seek in the video.
final class RepetitionComparison {
  const RepetitionComparison({
    required this.index,
    required this.side,
    required this.startMs,
    required this.peakMs,
    required this.endMs,
    required this.restDeg,
    required this.topDeg,
    required this.romDeg,
    required this.rangeRatio,
    required this.leftDeg,
    required this.rightDeg,
    required this.sideRatio,
    required this.durationS,
    required this.tempoRatio,
    required this.timing,
    required this.hesitation,
    required this.shapeDistanceDeg,
    required this.verdict,
    required this.form,
    required this.score,
  });

  /// Its place among all counted repetitions, from 1.
  final int index;

  /// The person's own `left` or `right`, or `both`.
  final String side;
  final int startMs;
  final int peakMs;
  final int endMs;

  /// Main angle at rest and at the farthest point. Someone who starts higher
  /// reaches the same point with a smaller range.
  final double restDeg;
  final double topDeg;
  final double romDeg;

  /// Range as a share of the reference range.
  final double rangeRatio;
  final double? leftDeg;
  final double? rightDeg;

  /// Smaller side's range as a share of the larger side's, for exercises that
  /// move both sides together.
  final double? sideRatio;
  final double durationS;

  /// Duration as a share of the reference duration.
  final double tempoRatio;
  final PhaseTiming? timing;

  /// Share of the moving time spent stalled, or null when a dropout during
  /// the repetition makes the measure unreliable.
  final double? hesitation;
  final double? shapeDistanceDeg;
  final PatternVerdict verdict;
  final List<FormObservation> form;
  final ExerciseRepScore score;
}

/// A repetition that counts, although the camera saw too little of it to compare
/// it with the reference. Times count from the first frame.
final class UnseenRepetition {
  const UnseenRepetition({
    required this.index,
    required this.side,
    required this.startMs,
    required this.peakMs,
    required this.endMs,
    required this.hiddenLandmarks,
  });

  /// Its place among all counted repetitions, from 1.
  final int index;
  final String side;
  final int startMs;
  final int peakMs;
  final int endMs;

  /// Names such as `left_wrist`. All landmarks that the exercise needs are here
  /// when the camera lost the whole person.
  final List<String> hiddenLandmarks;
}

/// A form difference seen in several repetitions.
final class FormSummary {
  const FormSummary({
    required this.issue,
    required this.side,
    required this.repetitions,
    required this.observedDeg,
    required this.expectedDeg,
  });

  final FormIssue issue;
  final String side;
  final int repetitions;
  final double observedDeg;
  final double expectedDeg;
}

final class MovementComparison {
  const MovementComparison({
    required this.reference,
    required this.laterality,
    required this.confidence,
    required this.reasons,
    required this.coverage,
    required this.samplingHz,
    required this.durationS,
    required this.trackingJumps,
    required this.match,
    required this.similarity,
    required this.likelyExerciseId,
    required this.repetitions,
    required this.unseen,
    required this.discarded,
    required this.form,
    required this.elbowsVisible,
    required this.sidesComparable,
  });

  final ReferenceMotion reference;
  final ExerciseLaterality laterality;
  final ConfidenceLevel confidence;

  /// Machine-readable reasons for anything below high confidence.
  final List<ReasonCode> reasons;

  /// Share of frames in which every needed landmark could be trusted, between
  /// the first and the last stable view of the body.
  final double coverage;
  final double samplingHz;

  /// Seconds between those two moments.
  final double durationS;
  final int trackingJumps;

  /// Whether the session as a whole looked like the coached exercise.
  final ExerciseMatch match;

  /// Median similarity to the coached exercise, or null when it could not be
  /// judged.
  final double? similarity;

  /// Set only when [match] is [ExerciseMatch.different] and another exercise
  /// clearly explains the movement better.
  final String? likelyExerciseId;

  /// The repetitions that could be compared. Every average and score rests on
  /// these alone.
  final List<RepetitionComparison> repetitions;

  /// The other repetitions that count.
  final List<UnseenRepetition> unseen;
  int get countedRepetitions => repetitions.length + unseen.length;

  /// Movements left out of every measurement, with the reason. Times count
  /// from the first frame.
  final List<DiscardedMovement> discarded;
  final List<FormSummary> form;

  /// Whether elbow bend was visible, for exercises that compare it.
  final bool elbowsVisible;

  /// False when the person was turned too far from the camera to compare left
  /// with right.
  final bool sidesComparable;

  /// Whether the repetitions may be described with numbers.
  bool get isMeasurable =>
      confidence != ConfidenceLevel.insufficient &&
      match != ExerciseMatch.different &&
      repetitions.isNotEmpty;

  double? get rangeRatio =>
      _median((RepetitionComparison rep) => rep.rangeRatio);

  /// Whether the typical repetition went about as far as the reference, however
  /// small its range was. False when that cannot be compared.
  bool get reachesReferenceTop {
    final double? topDeg = _median((RepetitionComparison rep) => rep.topDeg);
    return topDeg != null && reference.isReachedBy(topDeg);
  }

  double? get durationPerRepetitionS =>
      _median((RepetitionComparison rep) => rep.durationS);
  double? get tempoRatio =>
      _median((RepetitionComparison rep) => rep.tempoRatio);
  double? get outS => _median((RepetitionComparison rep) => rep.timing?.outS);
  double? get holdS => _median((RepetitionComparison rep) => rep.timing?.holdS);
  double? get backS => _median((RepetitionComparison rep) => rep.timing?.backS);
  double? get hesitation =>
      _median((RepetitionComparison rep) => rep.hesitation);

  /// Mean overall score of the accepted repetitions.
  double? get score => repetitions.isEmpty
      ? null
      : _mean(<double>[
          for (final RepetitionComparison rep in repetitions) rep.score.overall,
        ]);

  /// Typical range of each side in degrees, or null when the exercise has no
  /// sides, only one side moved, or the sides could not be compared. It is the
  /// median, like the typical range of the session, so the two agree.
  (double, double)? get sideRangesDeg {
    if (!sidesComparable) {
      return null;
    }
    final List<double> left = <double>[];
    final List<double> right = <double>[];
    for (final RepetitionComparison rep in repetitions) {
      switch (laterality) {
        case ExerciseLaterality.none:
          return null;
        case ExerciseLaterality.bilateralSync:
          if (rep.leftDeg case final double value) left.add(value);
          if (rep.rightDeg case final double value) right.add(value);
        case ExerciseLaterality.alternating:
          if (rep.side == 'left') left.add(rep.romDeg);
          if (rep.side == 'right') right.add(rep.romDeg);
      }
    }
    return left.isEmpty || right.isEmpty ? null : (median(left), median(right));
  }

  double? _median(double? Function(RepetitionComparison) pick) {
    final List<double> values = <double>[
      for (final RepetitionComparison rep in repetitions)
        if (pick(rep) case final double value) value,
    ];
    return values.isEmpty ? null : median(values);
  }
}

double _mean(List<double> values) =>
    values.reduce((double a, double b) => a + b) / values.length;

/// Share of the exercise in which the camera has to see the person.
const double _minimumCoverage = 0.8;

/// Time after a repetition that its phases need to show the full return.
const int _windowMarginMs = 300;

/// A stretch of a recording in which the session stopped, such as a pause.
///
/// Both times are on the clock of the frames. The first one belongs to the last
/// frame before the stop, and the second one to the first frame after it.
typedef RecordingBreak = ({int afterMs, int untilMs});

/// Measure [frames] against the raw `exercise-template.v1` document
/// [template].
///
/// The function is synchronous, needs no assets or network, and works for
/// every registered exercise. Frame timestamps must be strictly increasing.
///
/// A movement that was under way at one of [breaks] does not count, because the
/// live session dropped it there as well. A recording that was held shows no gap
/// at that place, so the frames alone cannot tell.
MovementComparison compareToReference({
  required List<PoseFrame> frames,
  required Map<String, Object?> template,
  List<RecordingBreak> breaks = const <RecordingBreak>[],
}) {
  final ReferenceMotion reference = ReferenceMotion.fromTemplate(template);
  final ExerciseSpec spec = specFor(reference);

  // Count with the rule of the live coach.
  final RepetitionCounter counter =
      RepetitionCounter(spec, referenceRomDeg: reference.romDeg);
  final List<MotionSample> samples = <MotionSample>[];
  int previousMs = -1;
  for (final PoseFrame frame in frames) {
    // A stop can be shorter than the time between two frames.
    if (breaks.any((RecordingBreak stop) =>
        stop.afterMs < frame.timestampMs && stop.untilMs > previousMs)) {
      counter.interrupt();
    }
    counter.add(frame);
    samples.add(counter.latest!);
    previousMs = frame.timestampMs;
  }
  if (breaks.any((RecordingBreak stop) => stop.untilMs > previousMs)) {
    counter.interrupt();
  }
  counter.finish();
  final TrackingQuality tracking = TrackingQuality.of(samples);
  final bool isTooSlow =
      frames.length > 1 && tracking.samplingHz < minimumSamplingHz;
  final List<DetectedMovement> movements =
      isTooSlow ? const <DetectedMovement>[] : counter.movements;
  final List<DetectedMovement> counted = <DetectedMovement>[
    for (final DetectedMovement movement in movements)
      if (movement.outcome == MovementOutcome.counted) movement,
  ];

  final int originMs = frames.isEmpty ? 0 : frames.first.timestampMs;
  final List<DiscardedMovement> discarded = <DiscardedMovement>[
    for (final DetectedMovement movement in movements)
      if (_discardReason(movement, frames.last.timestampMs)
          case final DiscardReason reason)
        DiscardedMovement(
          startTimestampMs: (movement.startMs - originMs).toDouble(),
          endTimestampMs: (movement.endMs - originMs).toDouble(),
          reason: reason,
          amplitudeDeg: movement.excursionDeg,
        ),
  ];

  // Measure what counted.
  final List<RepetitionComparison> repetitions = <RepetitionComparison>[];
  final List<UnseenRepetition> unseen = <UnseenRepetition>[];
  int comparableSides = 0;
  int previousEndMs = originMs;
  for (final (int place, DetectedMovement movement) in counted.indexed) {
    final int fromMs = math.max(movement.startMs - restBeforeMs, previousEndMs);
    final MovementMeasurement measured = measureMovement(
      spec: spec,
      movement: movement,
      samples: <MotionSample>[
        for (final MotionSample sample in samples)
          if (sample.frame.timestampMs >= fromMs &&
              sample.frame.timestampMs <= movement.endMs + _windowMarginMs)
            sample,
      ],
      reference: reference,
    );
    previousEndMs = movement.endMs;
    if (measured.hiddenLandmarks.isNotEmpty) {
      unseen.add(UnseenRepetition(
        index: place + 1,
        side: movement.side,
        startMs: movement.startMs - originMs,
        peakMs: movement.peakMs - originMs,
        endMs: movement.endMs - originMs,
        hiddenLandmarks: measured.hiddenLandmarks,
      ));
      continue;
    }
    if (measured.sidesComparable) comparableSides += 1;
    repetitions.add(RepetitionComparison(
      index: place + 1,
      side: movement.side,
      startMs: movement.startMs - originMs,
      peakMs: movement.peakMs - originMs,
      endMs: movement.endMs - originMs,
      restDeg: measured.restDeg,
      topDeg: measured.topDeg,
      romDeg: measured.romDeg,
      rangeRatio: measured.rangeRatio,
      leftDeg: measured.leftDeg,
      rightDeg: measured.rightDeg,
      sideRatio: measured.sideRatio,
      durationS: measured.durationS,
      tempoRatio: measured.tempoRatio,
      timing: measured.timing,
      hesitation: measured.hesitation,
      shapeDistanceDeg: measured.shapeDistanceDeg,
      verdict: movement.verdict,
      form: measured.form,
      score: measured.score,
    ));
  }

  final List<PatternVerdict> verdicts = <PatternVerdict>[
    for (final DetectedMovement movement in movements)
      if (movement.outcome == MovementOutcome.counted ||
          movement.outcome == MovementOutcome.different)
        movement.verdict,
  ];
  final ExerciseMatch match = _sessionMatch(counted, verdicts);
  final List<ReasonCode> reasons = <ReasonCode>[
    if (frames.isEmpty)
      ReasonCode.noFrames
    else if (tracking.coverage < _minimumCoverage)
      ReasonCode.lowRequiredLandmarkCoverage,
    if (tracking.jumps > 0) ReasonCode.poseDiscontinuity,
    if (isTooSlow) ReasonCode.lowSamplingRate,
    if (tracking.coverage < 0.95 ||
        discarded.any((DiscardedMovement movement) =>
            movement.reason == DiscardReason.trackingGap))
      ReasonCode.incompleteSessionTracking,
    if (counted.isEmpty) ReasonCode.noCompleteReps,
    if (counted.length == 1) ReasonCode.singleRep,
    if (counted.length == 2) ReasonCode.insufficientRepsForSequence,
    if (match != ExerciseMatch.match && counted.isNotEmpty)
      ReasonCode.uncertainExercise,
  ];
  // Whatever was counted was seen well enough. Low coverage around the
  // repetitions limits the confidence and does not remove them.
  final bool isUnseen =
      counted.isEmpty && (isTooSlow || tracking.coverage < _minimumCoverage);
  final List<double> similarities = <double>[
    for (final PatternVerdict verdict in verdicts)
      if (verdict.similarity case final double value) value,
  ];
  return MovementComparison(
    reference: reference,
    laterality: spec.laterality,
    confidence: isUnseen
        ? ConfidenceLevel.insufficient
        : reasons.isEmpty
            ? ConfidenceLevel.high
            : ConfidenceLevel.partial,
    reasons: reasons,
    coverage: tracking.coverage,
    samplingHz: tracking.samplingHz,
    durationS: tracking.durationS,
    trackingJumps: tracking.jumps,
    match: match,
    similarity: similarities.isEmpty ? null : median(similarities),
    likelyExerciseId: match == ExerciseMatch.different
        ? _likelyExercise(frames, spec.exerciseId)
        : null,
    repetitions: List<RepetitionComparison>.unmodifiable(repetitions),
    unseen: unseen,
    discarded: discarded,
    form: _summarizeForm(repetitions),
    sidesComparable: 2 * comparableSides >= repetitions.length,
    elbowsVisible: <String>['elbow_angle_l', 'elbow_angle_r'].every(
      (String name) =>
          !spec.features.containsKey(name) ||
          2 *
                  samples
                      .where(
                          (MotionSample sample) => sample.angle(name).isFinite)
                      .length >=
              samples.length,
    ),
  );
}

/// Why [movement] was left out, or null when it counted.
DiscardReason? _discardReason(DetectedMovement movement, int lastMs) =>
    switch (movement.outcome) {
      MovementOutcome.counted => null,
      MovementOutcome.tooSmall => DiscardReason.tooSmall,
      MovementOutcome.tooBrief => DiscardReason.tooQuick,
      MovementOutcome.tooLong => DiscardReason.tooSlow,
      MovementOutcome.different => DiscardReason.differentMovement,
      MovementOutcome.lostFromView => lastMs - movement.endMs <= _windowMarginMs
          ? DiscardReason.recordingEdge
          : DiscardReason.trackingGap,
    };

/// Whether the session as a whole was the coached exercise. It was a different
/// one only when nothing counted.
ExerciseMatch _sessionMatch(
  List<DetectedMovement> counted,
  List<PatternVerdict> verdicts,
) {
  if (counted.isEmpty) {
    return verdicts.isEmpty ? ExerciseMatch.unsure : ExerciseMatch.different;
  }
  final int matching = counted
      .where((DetectedMovement movement) =>
          movement.verdict.match == ExerciseMatch.match)
      .length;
  return 2 * matching > counted.length
      ? ExerciseMatch.match
      : ExerciseMatch.unsure;
}

/// The other exercise that [frames] show, or null when none is clear.
///
/// Every other exercise counts the recording with its own rule, and the one
/// whose repetitions agree best is named. Exercises that move only the feet are
/// left out, because landmark noise can look like them.
String? _likelyExercise(List<PoseFrame> frames, String coachedId) {
  String? likely;
  double best = 0;
  for (final ExerciseSpec spec in exerciseRegistry.values) {
    if (spec.exerciseId == coachedId || !spec.comparesTop) continue;
    // The range of its reference is not at hand. The smallest range that
    // counts is about a quarter of it.
    final RepetitionCounter counter = RepetitionCounter(
      spec,
      referenceRomDeg: 4 * spec.minimumExcursionDeg,
    );
    frames.forEach(counter.add);
    final List<double> similarities = <double>[
      for (final DetectedMovement movement in counter.movements)
        if (movement.outcome == MovementOutcome.counted &&
            movement.verdict.match == ExerciseMatch.match)
          movement.verdict.similarity!,
    ];
    final double total =
        similarities.fold(0, (double sum, double value) => sum + value);
    if (similarities.length >= 2 && total > best) {
      likely = spec.exerciseId;
      best = total;
    }
  }
  return likely;
}

/// Keep form differences that repeat. A single occurrence is too easily
/// caused by one badly tracked repetition.
List<FormSummary> _summarizeForm(List<RepetitionComparison> repetitions) {
  final int needed = math.max(1, (repetitions.length / 2).ceil());
  final List<FormSummary> summaries = <FormSummary>[];
  for (final FormIssue issue in FormIssue.values) {
    final List<FormObservation> seen = <FormObservation>[
      for (final RepetitionComparison rep in repetitions)
        for (final FormObservation observation in rep.form)
          if (observation.issue == issue) observation,
    ];
    if (seen.length < needed || seen.isEmpty) {
      continue;
    }
    final Set<String> sides = <String>{
      for (final FormObservation observation in seen) observation.side,
    };
    summaries.add(
      FormSummary(
        issue: issue,
        side: sides.length == 1 ? sides.single : 'both',
        repetitions: seen.length,
        observedDeg: _mean(<double>[
          for (final FormObservation observation in seen)
            observation.observedDeg,
        ]),
        expectedDeg: _mean(<double>[
          for (final FormObservation observation in seen)
            observation.expectedDeg,
        ]),
      ),
    );
  }
  return summaries;
}
