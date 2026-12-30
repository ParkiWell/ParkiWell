/// Compares a recorded session with its reference, repetition by repetition.
library;

import 'dart:math' as math;

import 'confidence.dart';
import 'exercise_specs.dart';
import 'filtering.dart';
import 'metrics.dart';
import 'models.dart';
import 'movement_form.dart';
import 'movement_pattern.dart';
import 'phase_timing.dart';
import 'reference_motion.dart';
import 'scoring.dart';
import 'segmentation.dart';
import 'session_signals.dart';

/// Rest before and after a repetition that is included in its window. The
/// exercise check needs the resting pose, and the phases need the return.
const int _windowMarginMs = 300;

/// One accepted repetition. Times count from the first frame of the
/// recording, so they can be used to seek in the video.
final class RepetitionComparison {
  const RepetitionComparison({
    required this.index,
    required this.side,
    required this.startMs,
    required this.peakMs,
    required this.endMs,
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

  final int index;

  /// The person's own `left` or `right`, or `both`.
  final String side;
  final int startMs;
  final int peakMs;
  final int endMs;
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
  final List<RepetitionComparison> repetitions;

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

  /// Mean range of each side in degrees, or null when the exercise has no
  /// sides, only one side moved, or the sides could not be compared.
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
          if (rep.side == sideLeft) left.add(rep.romDeg);
          if (rep.side == sideRight) right.add(rep.romDeg);
      }
    }
    return left.isEmpty || right.isEmpty ? null : (_mean(left), _mean(right));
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

/// Measure [frames] against the raw `exercise-template.v1` document
/// [template].
///
/// The function is synchronous, needs no assets or network, and works for
/// every registered exercise. Frame timestamps must be strictly increasing.
MovementComparison compareToReference({
  required List<PoseFrame> frames,
  required Map<String, Object?> template,
}) {
  final ExerciseTemplate parsed = ExerciseTemplate.fromJson(template);
  final ReferenceMotion reference = ReferenceMotion.fromTemplate(template);
  final ExerciseSpec spec = exerciseSpecById(parsed.exerciseId);
  final SessionSignals signals = conditionSession(
    PoseStream(
      schemaVersion: 'pose-stream.v1',
      engineVersion: 'comparison',
      poseModel: parsed.poseContract,
      camera: const CameraContract(
        orientation: 'portrait',
        mirrored: false,
        width: 1,
        height: 1,
      ),
      frames: frames,
    ),
    parsed,
    spec,
  );
  final List<int> times = signals.timestampsMs;
  final int origin = times.isEmpty ? 0 : times.first;

  MovementComparison result({
    required ConfidenceLevel confidence,
    required List<ReasonCode> reasons,
    ExerciseMatch match = ExerciseMatch.unsure,
    double? similarity,
    String? likelyExerciseId,
    List<RepetitionComparison> repetitions = const <RepetitionComparison>[],
    List<DiscardedMovement> discarded = const <DiscardedMovement>[],
    bool sidesComparable = true,
  }) =>
      MovementComparison(
        reference: reference,
        laterality: spec.laterality,
        confidence: confidence,
        reasons: reasons,
        coverage: signals.coverage.coverage,
        samplingHz: signals.samplingHz,
        durationS: signals.durationS,
        trackingJumps: signals.discontinuities,
        match: match,
        similarity: similarity,
        likelyExerciseId: likelyExerciseId,
        repetitions: repetitions,
        discarded: discarded,
        form: _summarizeForm(repetitions),
        sidesComparable: sidesComparable,
        elbowsVisible: <String>['elbow_angle_l', 'elbow_angle_r'].every(
          (String name) =>
              !spec.features.containsKey(name) ||
              _finiteShare(signals.features[name]!) >= 0.5,
        ),
      );

  // A repetition is accepted only when its own tracking has no long gap. Low
  // coverage around the repetitions therefore limits the confidence and does
  // not remove them.
  if (signals.coverage.level == ConfidenceLevel.insufficient &&
      !_isOnlyLowCoverage(signals.coverage)) {
    return result(
      confidence: ConfidenceLevel.insufficient,
      reasons: signals.coverage.reasons,
    );
  }

  // Find the repetitions and keep those in which both sides took part.
  final Segmentation segmentation = segmentMovements(
    signals.features[spec.primarySignal]!,
    times,
    SegmentationConfig(
      referenceRomDeg: reference.romDeg,
      referenceTempoS: reference.tempoS,
    ),
  );
  final List<RepBoundary> candidates = segmentation.repetitions;
  final List<RepBoundary> accepted =
      spec.laterality == ExerciseLaterality.bilateralSync
          ? selectBilateralReps(
              left: signals.features[spec.sideFeatures![0]]!,
              right: signals.features[spec.sideFeatures![1]]!,
              timestampsMs: times,
              repetitions: candidates,
              referenceRomDeg: reference.romDeg,
              referenceTempoS: reference.tempoS,
            )
          : candidates;

  // Measure each one and decide whether it is the coached exercise.
  final List<(RepMetrics, MovementMeasurement, bool)> measured =
      <(RepMetrics, MovementMeasurement, bool)>[
    for (final RepMetrics metrics in measureReps(
      signals.features,
      accepted,
      referenceRomDeg: reference.romDeg,
      sideFeatures: spec.sideFeatures,
      laterality: spec.laterality,
    ))
      _measure(metrics, signals, spec, reference),
  ];
  final int different = measured
      .where(((RepMetrics, MovementMeasurement, bool) item) =>
          item.$2.verdict.match == ExerciseMatch.different)
      .length;
  final int matching = measured
      .where(((RepMetrics, MovementMeasurement, bool) item) =>
          item.$2.verdict.match == ExerciseMatch.match)
      .length;
  final ExerciseMatch match = measured.isEmpty
      ? ExerciseMatch.unsure
      : 2 * different >= measured.length
          ? ExerciseMatch.different
          : 2 * matching > measured.length
              ? ExerciseMatch.match
              : ExerciseMatch.unsure;

  final List<RepetitionComparison> repetitions = <RepetitionComparison>[];
  final List<DiscardedMovement> discarded = <DiscardedMovement>[
    ...segmentation.discarded,
    ...oneSidedMovements(candidates, accepted),
  ];
  for (final (
        RepMetrics metrics,
        MovementMeasurement measurement,
        bool interrupted
      ) in measured) {
    final RepBoundary boundary = metrics.boundary;
    if (measurement.verdict.match == ExerciseMatch.different) {
      discarded.add(
        DiscardedMovement(
          startTimestampMs: boundary.startTimestampMs,
          endTimestampMs: boundary.endTimestampMs,
          reason: DiscardReason.differentMovement,
          amplitudeDeg: boundary.amplitudeDeg,
        ),
      );
      continue;
    }
    final double? sideRatio =
        measurement.sidesComparable ? metrics.symmetryLrRomRatio : null;
    final double rangeRatio = metrics.romDeg / reference.romDeg;
    final double tempoRatio = boundary.durationS / reference.tempoS;
    repetitions.add(
      RepetitionComparison(
        index: repetitions.length + 1,
        side: measurement.directionSide ?? metrics.side,
        startMs: boundary.startTimestampMs.round() - origin,
        peakMs: boundary.peakTimestampMs.round() - origin,
        endMs: boundary.endTimestampMs.round() - origin,
        romDeg: metrics.romDeg,
        rangeRatio: rangeRatio,
        leftDeg: metrics.leftRomDeg,
        rightDeg: metrics.rightRomDeg,
        sideRatio: sideRatio,
        durationS: boundary.durationS,
        tempoRatio: tempoRatio,
        timing: measurement.timing,
        hesitation: interrupted ? null : measurement.hesitation,
        shapeDistanceDeg: measurement.shapeDistanceDeg,
        verdict: measurement.verdict,
        form: measurement.form,
        score: scoreRepetition(
          romRatio: rangeRatio,
          tempoRatio: tempoRatio,
          hesitation: measurement.hesitation ?? 0,
          sideRatio: sideRatio,
          formDifferences: measurement.form.length,
        ),
      ),
    );
  }
  discarded.sort((DiscardedMovement a, DiscardedMovement b) =>
      a.startTimestampMs.compareTo(b.startTimestampMs));

  if (repetitions.isEmpty &&
      signals.coverage.level == ConfidenceLevel.insufficient) {
    return result(
      confidence: ConfidenceLevel.insufficient,
      reasons: signals.coverage.reasons,
    );
  }

  final bool lostRepetitions = discarded.any((DiscardedMovement movement) =>
      movement.reason == DiscardReason.trackingGap);
  final List<ReasonCode> reasons = <ReasonCode>[
    ...signals.coverage.reasons,
    if (signals.coverage.coverage < 0.95 || lostRepetitions)
      ReasonCode.incompleteSessionTracking,
    if (repetitions.isEmpty) ReasonCode.noCompleteReps,
    if (repetitions.length == 1) ReasonCode.singleRep,
    if (repetitions.length == 2) ReasonCode.insufficientRepsForSequence,
    if (match != ExerciseMatch.match && repetitions.isNotEmpty)
      ReasonCode.uncertainExercise,
  ];
  final List<double> similarities = <double>[
    for (final (_, MovementMeasurement measurement, _) in measured)
      if (measurement.verdict.similarity case final double value) value,
  ];
  return result(
    confidence:
        reasons.isEmpty ? ConfidenceLevel.high : ConfidenceLevel.partial,
    reasons: reasons,
    sidesComparable: 2 *
            measured
                .where(((RepMetrics, MovementMeasurement, bool) item) =>
                    item.$2.sidesComparable)
                .length >=
        measured.length,
    match: match,
    similarity: similarities.isEmpty ? null : median(similarities),
    likelyExerciseId: match == ExerciseMatch.different
        ? _likelyExercise(measured.map(
            ((RepMetrics, MovementMeasurement, bool) item) => item.$2.verdict,
          ))
        : null,
    repetitions: match == ExerciseMatch.different
        ? const <RepetitionComparison>[]
        : List<RepetitionComparison>.unmodifiable(repetitions),
    discarded: <DiscardedMovement>[
      for (final DiscardedMovement movement in discarded)
        DiscardedMovement(
          startTimestampMs: movement.startTimestampMs - origin,
          endTimestampMs: movement.endTimestampMs - origin,
          reason: movement.reason,
          amplitudeDeg: movement.amplitudeDeg,
        ),
    ],
  );
}

bool _isOnlyLowCoverage(CoverageAssessment coverage) =>
    coverage.validFrames > 0 &&
    !coverage.reasons.contains(ReasonCode.lowSamplingRate);

double _finiteShare(List<double> values) => values.isEmpty
    ? 0
    : values.where((double value) => value.isFinite).length / values.length;

/// Measure one repetition and report whether tracking dropped out during it.
(RepMetrics, MovementMeasurement, bool) _measure(
  RepMetrics metrics,
  SessionSignals signals,
  ExerciseSpec spec,
  ReferenceMotion reference,
) {
  final RepBoundary boundary = metrics.boundary;
  final List<double> primary = signals.features[spec.primarySignal]!;
  final List<int> times = signals.timestampsMs;
  int start = boundary.startIndex;
  while (start > 0 &&
      primary[start - 1].isFinite &&
      times[boundary.startIndex] - times[start - 1] <= _windowMarginMs) {
    start -= 1;
  }
  int end = boundary.endIndex + 1;
  while (end < times.length &&
      primary[end].isFinite &&
      times[end] - times[boundary.endIndex] <= _windowMarginMs) {
    end += 1;
  }
  final List<PoseFrame> frames = signals.frames.sublist(start, end);
  return (
    metrics,
    measureMovement(
      spec: spec,
      frames: frames,
      timestampsMs: times.sublist(start, end),
      features: signals.features.map(
        (String name, List<double> values) =>
            MapEntry<String, List<double>>(name, values.sublist(start, end)),
      ),
      reference: reference,
    ),
    frames.any((PoseFrame frame) => frame.landmarks == null),
  );
}

/// The exercise that most of the mismatched repetitions agree on.
String? _likelyExercise(Iterable<PatternVerdict> verdicts) {
  final Map<String, int> votes = <String, int>{};
  for (final PatternVerdict verdict in verdicts) {
    if (verdict.match == ExerciseMatch.different &&
        (verdict.nearestSimilarity ?? 0) >= matchThreshold) {
      votes.update(
        verdict.nearestExerciseId!,
        (int count) => count + 1,
        ifAbsent: () => 1,
      );
    }
  }
  for (final MapEntry<String, int> entry in votes.entries) {
    if (2 * entry.value > verdicts.length) {
      return entry.key;
    }
  }
  return null;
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
