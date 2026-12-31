/// Measures one repetition: range, sides, phases, steadiness, form, and score.
///
/// The live coach and the report both call [measureMovement], so a cue during
/// practice and a sentence in the report rest on the same numbers.
library;

import 'dart:math' as math;

import 'alignment.dart';
import 'detected_movement.dart';
import 'exercise_specs.dart';
import 'filtering.dart';
import 'models.dart';
import 'motion_sample.dart';
import 'movement_pattern.dart';
import 'phase_timing.dart';
import 'reference_motion.dart';
import 'scoring.dart';

enum FormIssue {
  /// The elbow stayed more bent than in the reference.
  bentElbow('bent_elbow'),

  /// The knee bent during a movement that keeps the leg straight.
  bentKnee('bent_knee'),

  /// The upper body tilted sideways.
  sideLean('side_lean');

  const FormIssue(this.code);

  final String code;
}

/// One measured difference from the expected form.
final class FormObservation {
  const FormObservation({
    required this.issue,
    required this.side,
    required this.observedDeg,
    required this.expectedDeg,
  });

  final FormIssue issue;

  /// The person's own `left`, `right`, or `both`.
  final String side;

  /// Mean elbow angle, added knee bend, or trunk tilt, in degrees.
  final double observedDeg;
  final double expectedDeg;
}

/// Extra elbow bend relative to the reference that is worth mentioning. The
/// same instructor varies by up to 15 degrees between pose model versions.
const double bentElbowMarginDeg = 30;

/// Knee bend added during a straight-leg movement. Reference footage shows up
/// to 31 degrees because the raised leg is partly foreshortened.
const double bentKneeMarginDeg = 40;

/// Sideways tilt added during a repetition. Reference footage stays under 9.
const double sideLeanChangeDeg = 12;

/// Sideways tilt held from start to finish. A phone standing at a slight
/// angle can produce smaller values.
const double sideLeanHeldDeg = 20;

/// Turn away from the camera beyond which left and right are not compared.
///
/// The far side is foreshortened and partly hidden. In the sit-to-stand
/// footage, filmed at about 30 degrees, an even movement reads as if one leg
/// did two thirds of the other's work. Front-facing footage stays under 13.
const double maximumTurnForSidesDeg = 20;

/// One side's share of the other side's range below which it counts as idle.
const double idleSideRatio = 0.25;

final class MovementMeasurement {
  const MovementMeasurement({
    required this.restDeg,
    required this.topDeg,
    required this.rangeRatio,
    required this.leftDeg,
    required this.rightDeg,
    required this.sideRatio,
    required this.durationS,
    required this.tempoRatio,
    required this.timing,
    required this.hesitation,
    required this.sidesComparable,
    required this.shapeDistanceDeg,
    required this.form,
    required this.checkedForm,
    required this.score,
    required this.hiddenLandmarks,
  });

  /// Main angle at rest and at the farthest point.
  final double restDeg;
  final double topDeg;
  double get romDeg => topDeg - restDeg;

  /// Range as a share of the reference range.
  final double rangeRatio;

  /// Range of each side, or null when the exercise has none or one was hidden.
  final double? leftDeg;
  final double? rightDeg;

  /// Smaller side's range as a share of the larger side's, for exercises that
  /// move both sides together. Null when the sides cannot be compared.
  final double? sideRatio;
  final double durationS;

  /// Duration as a share of the reference duration.
  final double tempoRatio;
  final PhaseTiming? timing;

  /// Share of the moving time spent stalled, from 0 to 1. Landmarks jitter
  /// around a gap, so it is null when a part was out of view in between.
  final double? hesitation;

  /// Whether the person faced the camera squarely enough to compare sides.
  final bool sidesComparable;

  /// Aligned distance from the size-adjusted reference, in degrees per step.
  final double? shapeDistanceDeg;
  final List<FormObservation> form;

  /// Issues that enough of the body was in view to look for. One that is
  /// missing from [form] is absent only when it is listed here.
  final Set<FormIssue> checkedForm;
  final ExerciseRepScore score;

  /// Landmarks that were out of view for so long that the measurements cannot
  /// be compared. Empty when the camera saw enough.
  final List<String> hiddenLandmarks;
}

/// The landmarks that kept [samples] from being compared, or none.
List<String> _hiddenLandmarks(ExerciseSpec spec, List<MotionSample> samples) {
  if (!isPoorlySeen(samples)) return const <String>[];
  final List<MotionSample> unclear = <MotionSample>[
    for (final MotionSample sample in samples)
      if (!sample.isClear) sample,
  ];
  final List<String> hidden = <String>[
    for (final String name in spec.requiredLandmarks)
      if (2 *
              unclear
                  .where((MotionSample sample) => !sample.sees(name))
                  .length >
          unclear.length)
        name,
  ];
  // A skeleton that jumped to someone else shows every landmark.
  return hidden.isEmpty ? spec.requiredLandmarks : hidden;
}

/// Measure [movement] from its [samples], which include a short stretch of
/// rest before it.
MovementMeasurement measureMovement({
  required ExerciseSpec spec,
  required DetectedMovement movement,
  required List<MotionSample> samples,
  required ReferenceMotion reference,
}) {
  final List<int> times = <int>[
    for (final MotionSample sample in samples) sample.frame.timestampMs,
  ];
  final Map<String, List<double>> angles = <String, List<double>>{
    for (final String name in spec.features.keys)
      name: smoothAngles(
        <double>[for (final MotionSample sample in samples) sample.angle(name)],
        times,
      ),
  };
  (double, double)? limitsOf(List<double> values) {
    final List<double> seen = <double>[
      for (int index = 0; index < values.length; index += 1)
        if (times[index] <= movement.endMs && values[index].isFinite)
          values[index],
    ];
    return seen.length < 2
        ? null
        : (seen.reduce(math.min), seen.reduce(math.max));
  }

  double? rangeWithin(List<double> values) => switch (limitsOf(values)) {
        (final double low, final double high) => high - low,
        null => null,
      };

  final List<String>? sides = spec.sideFeatures;
  final double? leftDeg = sides == null ? null : rangeWithin(angles[sides[0]]!);
  final double? rightDeg =
      sides == null ? null : rangeWithin(angles[sides[1]]!);
  // The mean of both sides would halve a repetition with one arm.
  final String? movingSide = spec.laterality == ExerciseLaterality.bilateralSync
      ? _onlyMovingSide(sides!, leftDeg, rightDeg)
      : null;
  final List<double> primary = angles[movingSide ?? spec.primarySignal]!;
  final bool sidesComparable = _facesCamera(samples);
  final double? sideRatio = !sidesComparable ||
          spec.laterality != ExerciseLaterality.bilateralSync ||
          leftDeg == null ||
          rightDeg == null
      ? null
      : math.min(leftDeg, rightDeg) /
          math.max(1e-9, math.max(leftDeg, rightDeg));

  final MovementPattern? pattern = MovementPattern.observe(
    <PoseFrame>[for (final MotionSample sample in samples) sample.frame],
    primary,
  );
  final Alignment? aligned = _align(spec, angles, reference);
  final List<FormObservation> form = <FormObservation>[
    if (aligned != null) ..._elbowForm(angles, reference, aligned),
    if (pattern != null) ...<FormObservation>[
      ..._kneeForm(spec, pattern),
      ..._trunkForm(spec, pattern),
    ],
  ];
  final double? hesitation =
      samples.every((MotionSample sample) => sample.isClear)
          ? measureHesitation(primary, times)
          : null;
  // A hand that stayed hidden leaves only what the counter found.
  final (double restDeg, double topDeg) = limitsOf(primary) ??
      (movement.restDeg, movement.restDeg + movement.excursionDeg);
  final double rangeRatio = (topDeg - restDeg) / reference.romDeg;
  final double durationS = (movement.endMs - movement.startMs) / 1000;
  final double tempoRatio = durationS / reference.tempoS;
  return MovementMeasurement(
    restDeg: restDeg,
    topDeg: topDeg,
    rangeRatio: rangeRatio,
    leftDeg: leftDeg,
    rightDeg: rightDeg,
    sideRatio: sideRatio,
    durationS: durationS,
    tempoRatio: tempoRatio,
    timing: measurePhases(primary, times),
    hesitation: hesitation,
    sidesComparable: sidesComparable,
    shapeDistanceDeg: aligned?.distance,
    form: form,
    checkedForm: <FormIssue>{
      if (aligned != null && (pattern?.showsElbows ?? false))
        FormIssue.bentElbow,
      if (pattern?.restTilt != null && pattern?.peakTilt != null)
        FormIssue.sideLean,
    },
    score: scoreRepetition(
      romRatio: rangeRatio,
      tempoRatio: tempoRatio,
      hesitation: hesitation ?? 0,
      sideRatio: sideRatio,
      formDifferences: form.length,
    ),
    hiddenLandmarks: _hiddenLandmarks(spec, samples),
  );
}

/// The angle of the side that did the movement alone, or null when both moved.
String? _onlyMovingSide(
  List<String> sides,
  double? leftDeg,
  double? rightDeg,
) {
  if (leftDeg == null || rightDeg == null) return null;
  if (leftDeg < idleSideRatio * rightDeg) return sides[1];
  return rightDeg < idleSideRatio * leftDeg ? sides[0] : null;
}

bool _facesCamera(List<MotionSample> samples) {
  final List<double> turns = <double>[
    for (final MotionSample sample in samples)
      if (bodyTurnDeg(sample.frame.landmarks) case final double turn) turn,
  ];
  return turns.isEmpty || median(turns) <= maximumTurnForSidesDeg;
}

/// Align the tracked features with the reference repetition.
///
/// Both series start from their own resting angle, and the reference is
/// scaled to the person's range. The distance then describes shape and
/// timing, because the size of the movement is reported separately.
Alignment? _align(
  ExerciseSpec spec,
  Map<String, List<double>> features,
  ReferenceMotion reference,
) {
  final List<double>? primary = resampleSteps(_finite(features, spec));
  if (primary == null) {
    return null;
  }
  final double scale =
      ((primary.reduce(math.max) - primary.reduce(math.min)) / reference.romDeg)
          .clamp(0.25, 1.5);
  final List<List<double>> observed = <List<double>>[];
  final List<List<double>> target = <List<double>>[];
  // For exercises that alternate sides, only the moving side's angle has a
  // counterpart in the reference, and the primary signal already carries it.
  final List<String> candidates = <String>[
    spec.primarySignal,
    if (spec.laterality == ExerciseLaterality.bilateralSync)
      ...spec.sideFeatures!,
  ];
  for (final String name in candidates) {
    final List<double>? user = resampleSteps(
      <double>[
        for (final double value in features[name] ?? const <double>[])
          if (value.isFinite) value,
      ],
    );
    final List<double>? template =
        resampleSteps(reference.series[name] ?? const <double>[]);
    if (user == null || template == null) {
      continue;
    }
    final double userRest = user.reduce(math.min);
    final double templateRest = template.reduce(math.min);
    observed.add(<double>[for (final double value in user) value - userRest]);
    target.add(
      <double>[
        for (final double value in template) scale * (value - templateRest)
      ],
    );
  }
  return observed.isEmpty ? null : alignSeries(observed, target);
}

List<double> _finite(Map<String, List<double>> features, ExerciseSpec spec) =>
    <double>[
      for (final double value in features[spec.primarySignal]!)
        if (value.isFinite) value,
    ];

/// Compare the elbow angles at matched moments in the upper half of the
/// movement, where the reference keeps the arms long.
List<FormObservation> _elbowForm(
  Map<String, List<double>> features,
  ReferenceMotion reference,
  Alignment alignment,
) {
  final List<double> height = resampleSteps(
    reference.series[reference.primarySignal]!,
  )!;
  final double low = height.reduce(math.min);
  final double middle = low + (height.reduce(math.max) - low) / 2;
  final Map<String, (double, double)> bent = <String, (double, double)>{};
  for (final String side in const <String>['left', 'right']) {
    final String name = 'elbow_angle_${side[0]}';
    final List<double>? user = resampleSteps(
      <double>[
        for (final double value in features[name] ?? const <double>[])
          if (value.isFinite) value,
      ],
    );
    final List<double>? template =
        resampleSteps(reference.series[name] ?? const <double>[]);
    if (user == null || template == null) {
      continue;
    }
    double observed = 0;
    double expected = 0;
    int count = 0;
    for (final (int step, int referenceStep) in alignment.matches) {
      if (height[referenceStep] >= middle) {
        observed += user[step];
        expected += template[referenceStep];
        count += 1;
      }
    }
    if (count > 0 && (expected - observed) / count > bentElbowMarginDeg) {
      bent[side] = (observed / count, expected / count);
    }
  }
  if (bent.isEmpty) {
    return const <FormObservation>[];
  }
  double mean(double Function((double, double)) pick) =>
      bent.values.map(pick).reduce((double a, double b) => a + b) / bent.length;
  return <FormObservation>[
    FormObservation(
      issue: FormIssue.bentElbow,
      side: bent.length == 2 ? 'both' : bent.keys.single,
      observedDeg: mean(((double, double) pair) => pair.$1),
      expectedDeg: mean(((double, double) pair) => pair.$2),
    ),
  ];
}

List<FormObservation> _kneeForm(ExerciseSpec spec, MovementPattern pattern) {
  if (spec.exerciseId != 'standing_side_leg_raise') {
    return const <FormObservation>[];
  }
  for (final String side in const <String>['left', 'right']) {
    final double? change = pattern.kneeBendChange(side);
    if (change != null && change > bentKneeMarginDeg) {
      return <FormObservation>[
        FormObservation(
          issue: FormIssue.bentKnee,
          side: side,
          observedDeg: change,
          expectedDeg: 0,
        ),
      ];
    }
  }
  return const <FormObservation>[];
}

List<FormObservation> _trunkForm(ExerciseSpec spec, MovementPattern pattern) {
  final double? rest = pattern.restTilt;
  final double? peak = pattern.peakTilt;
  if (spec.exerciseId == 'seated_lateral_trunk_lean' ||
      rest == null ||
      peak == null) {
    return const <FormObservation>[];
  }
  final double change = peak - rest;
  final double tilt = change.abs() >= sideLeanChangeDeg
      ? change
      : rest.abs() >= sideLeanHeldDeg
          ? rest
          : 0;
  return tilt == 0
      ? const <FormObservation>[]
      : <FormObservation>[
          FormObservation(
            issue: FormIssue.sideLean,
            side: tilt > 0 ? 'right' : 'left',
            observedDeg: tilt.abs(),
            expectedDeg: 0,
          ),
        ];
}
