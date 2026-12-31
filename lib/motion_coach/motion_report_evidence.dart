import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:motion_engine/motion_engine.dart';

import 'motion_exercise_catalog.dart';
import 'motion_front_poses.dart';
import 'motion_pose_compare.dart';

/// Index of the repetition that shows [focus] most clearly, or null when no
/// single repetition does. For the range it is the most typical one, because the
/// report states the typical range.
int? repetitionShowing(ReportFocus focus, MovementComparison comparison) {
  final List<RepetitionComparison> reps = comparison.repetitions;
  if (reps.isEmpty) return null;

  /// The repetition with the highest value, among those that have one.
  int? most(double? Function(RepetitionComparison rep) read) {
    int? found;
    double highest = double.negativeInfinity;
    for (int index = 0; index < reps.length; index += 1) {
      final double? value = read(reps[index]);
      if (value != null && value > highest) {
        highest = value;
        found = index;
      }
    }
    return found;
  }

  double? form(RepetitionComparison rep, FormIssue issue) {
    for (final FormObservation seen in rep.form) {
      if (seen.issue == issue) {
        return (seen.observedDeg - seen.expectedDeg).abs();
      }
    }
    return null;
  }

  return switch (focus.code) {
    'range' || 'smaller' => most(
      (rep) => -(rep.rangeRatio - comparison.rangeRatio!).abs(),
    ),
    'pace' => most((rep) => -rep.tempoRatio),
    'sequence' => reps.length - 1,
    'sides' => _smallerSide(comparison, most),
    'side_lean' => most((rep) => form(rep, FormIssue.sideLean)),
    'bent_elbow' => most((rep) => form(rep, FormIssue.bentElbow)),
    'bent_knee' => most((rep) => form(rep, FormIssue.bentKnee)),
    'return_pace' => most((rep) {
      final PhaseTiming? timing = rep.timing;
      return timing == null ? null : timing.outS / math.max(0.05, timing.backS);
    }),
    'steadiness' => most((rep) => rep.hesitation),
    _ => null,
  };
}

int? _smallerSide(
  MovementComparison comparison,
  int? Function(double? Function(RepetitionComparison rep) read) most,
) {
  if (comparison.laterality == ExerciseLaterality.bilateralSync) {
    return most((rep) => rep.sideRatio == null ? null : -rep.sideRatio!);
  }
  final (double, double)? sides = comparison.sideRangesDeg;
  if (sides == null) return null;
  final String smaller = sides.$1 < sides.$2 ? 'left' : 'right';
  return most((rep) => rep.side == smaller ? -rep.rangeRatio : null);
}

/// Whether a still picture of the furthest point shows what [focus] is about.
bool poseShowsFocus(ReportFocus focus) => const <String>{
  'range',
  'smaller',
  'sides',
  'side_lean',
  'bent_elbow',
  'bent_knee',
}.contains(focus.code);

/// The guide to draw behind [you] at the peak of [exercise], or null when a
/// picture from the front shows no difference between the two.
List<Offset>? guideToShow(
  MotionExerciseDefinition exercise,
  List<Offset> you,
) => switch (frontPoseOf(exercise.exerciseId)) {
  final List<Offset> guide
      when posesDiffer(you: you, guide: guide, exercise: exercise) =>
    guide,
  _ => null,
};
