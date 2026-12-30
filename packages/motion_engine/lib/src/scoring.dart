/// Score curves shared by the live coach and the offline comparison.
///
/// Every component runs from 0 to 100. The plateaus are set so that the
/// instructor in the reference footage, analyzed as if they were a user,
/// scores at least 90. Below the plateaus, the range and tempo curves reach
/// zero where the engine stops counting a movement at all.
library;

import 'dart:math' as math;

/// Component weights. Range leads because movement size is the goal of every
/// exercise in the catalog.
const double rangeWeight = 0.40;
const double tempoWeight = 0.25;
const double smoothnessWeight = 0.20;
const double symmetryWeight = 0.15;

/// Points the overall score may exceed the range score by. Good timing and
/// symmetry cannot make up for a movement that stayed small.
const double rangeLead = 10;

/// Points removed for each observed form difference, up to two.
const double formPenalty = 15;

/// Components below this level call for a correction.
const double correctionThreshold = 60.0;

final class ExerciseRepScore {
  const ExerciseRepScore({
    required this.overall,
    required this.rangeScore,
    required this.tempoScore,
    required this.smoothnessScore,
    required this.symmetryScore,
  });

  final double overall;
  final double rangeScore;
  final double tempoScore;
  final double smoothnessScore;
  final double? symmetryScore;
}

/// Score the range as a share of the reference range.
///
/// Full marks run from 0.9 to 1.5. Below 0.25 a movement is not counted.
double scoreRange(double romRatio) {
  if (!romRatio.isFinite || romRatio <= 0) {
    return 0.0;
  }
  if (romRatio < 0.9) {
    return _clamp(100.0 * (romRatio - 0.25) / (0.9 - 0.25));
  }
  if (romRatio <= 1.5) {
    return 100.0;
  }
  // Far past the reference range reads as ballistic, not better.
  return _clamp(100.0 - 60.0 * (romRatio - 1.5), minimum: 70.0);
}

/// Score the duration as a share of the reference duration.
///
/// Full marks run from 0.8 to 1.25. The slow side falls off gently and
/// reaches zero at 3.
double scoreTempo(double tempoRatio) {
  if (!tempoRatio.isFinite || tempoRatio <= 0) {
    return 0.0;
  }
  if (tempoRatio < 0.8) {
    return _clamp(100.0 * (tempoRatio - 0.35) / (0.8 - 0.35));
  }
  if (tempoRatio <= 1.25) {
    return 100.0;
  }
  return _clamp(100.0 * (3.0 - tempoRatio) / (3.0 - 1.25));
}

/// Score steadiness from the share of moving time spent stalled.
///
/// Reference performances measure up to 0.15, which earns full marks.
/// Stepwise movement measures 0.25 and above, and 0.45 scores zero.
double scoreSmoothness(double hesitation) => !hesitation.isFinite
    ? 0.0
    : _clamp(100.0 * (0.45 - hesitation) / (0.45 - 0.15));

/// Score the smaller side's range as a share of the larger side's.
double scoreSymmetry(double sideRatio) {
  if (!sideRatio.isFinite || sideRatio <= 0.4) {
    return 0.0;
  }
  if (sideRatio >= 0.85) {
    return 100.0;
  }
  return _clamp(100.0 * (sideRatio - 0.4) / (0.85 - 0.4));
}

double combineScores(
  double rangeScore,
  double tempoScore,
  double smoothnessScore,
  double? symmetryScore,
) {
  double weighted = rangeWeight * rangeScore +
      tempoWeight * tempoScore +
      smoothnessWeight * smoothnessScore;
  double weight = rangeWeight + tempoWeight + smoothnessWeight;
  if (symmetryScore != null) {
    weighted += symmetryWeight * symmetryScore;
    weight += symmetryWeight;
  }
  return _clamp(math.min(weighted / weight, rangeScore + rangeLead));
}

/// Fewest measured repetitions that support a movement match score.
const int minimumScoredRepetitions = 3;

/// Share of a person's usual range from which on no more range is asked for.
const double usualRangeShare = 0.9;

/// The movement match score of an exercise or a session: the mean score of
/// its measured repetitions.
///
/// It is null for fewer than [minimumScoredRepetitions], and for a reference
/// that was not measured from a person, because a number out of 100 would then
/// claim more than the comparison supports. Completion never changes it.
double? movementMatchScore(
  Iterable<double> repetitionScores, {
  required bool isMeasured,
}) {
  final List<double> scores = repetitionScores.toList(growable: false);
  if (!isMeasured || scores.length < minimumScoredRepetitions) {
    return null;
  }
  return scores.reduce((double a, double b) => a + b) / scores.length;
}

/// Score one repetition from its measured ratios.
ExerciseRepScore scoreRepetition({
  required double romRatio,
  required double tempoRatio,
  required double hesitation,
  required double? sideRatio,
  int formDifferences = 0,
}) {
  final double range = scoreRange(romRatio);
  final double tempo = scoreTempo(tempoRatio);
  final double smoothness = scoreSmoothness(hesitation);
  final double? symmetry = sideRatio == null ? null : scoreSymmetry(sideRatio);
  return ExerciseRepScore(
    overall: _clamp(
      combineScores(range, tempo, smoothness, symmetry) -
          formPenalty * math.min(formDifferences, 2),
    ),
    rangeScore: range,
    tempoScore: tempo,
    smoothnessScore: smoothness,
    symmetryScore: symmetry,
  );
}

double _clamp(double value, {double minimum = 0.0, double maximum = 100.0}) =>
    math.max(minimum, math.min(maximum, value));
