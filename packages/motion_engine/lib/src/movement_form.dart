/// Measures one repetition: phases, steadiness, exercise match, and form.
///
/// The live coach and the offline comparison both call [measureMovement], so
/// a cue during practice and a sentence in the report rest on the same
/// numbers.
library;

import 'dart:math' as math;

import 'alignment.dart';
import 'exercise_specs.dart';
import 'filtering.dart';
import 'models.dart';
import 'movement_pattern.dart';
import 'phase_timing.dart';
import 'reference_motion.dart';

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

final class MovementMeasurement {
  const MovementMeasurement({
    required this.bodyTurnDeg,
    required this.timing,
    required this.hesitation,
    required this.verdict,
    required this.shapeDistanceDeg,
    required this.form,
    required this.checkedForm,
    required this.directionSide,
  });

  /// Median turn of the hips away from the camera, or null when hidden.
  final double? bodyTurnDeg;
  final PhaseTiming? timing;

  /// Whether the person faced the camera squarely enough to compare sides.
  bool get sidesComparable => (bodyTurnDeg ?? 0) <= maximumTurnForSidesDeg;

  /// Share of the moving time spent stalled, from 0 to 1.
  final double? hesitation;
  final PatternVerdict verdict;

  /// Aligned distance from the size-adjusted reference, in degrees per step.
  final double? shapeDistanceDeg;
  final List<FormObservation> form;

  /// Issues that enough of the body was in view to look for. One that is
  /// missing from [form] is absent only when it is listed here.
  final Set<FormIssue> checkedForm;

  /// Side the person leaned or turned toward, for exercises without a left
  /// and right limb.
  final String? directionSide;
}

/// Measure the frames of one repetition, including a short stretch of rest
/// before it.
///
/// [features] holds the exercise's feature series for the same frames.
/// Without [reference], the comparison with the reference shape is skipped.
MovementMeasurement measureMovement({
  required ExerciseSpec spec,
  required List<PoseFrame> frames,
  required List<int> timestampsMs,
  required Map<String, List<double>> features,
  ReferenceMotion? reference,
}) {
  final List<double> primary = features[spec.primarySignal]!;
  final MovementPattern? pattern = MovementPattern.observe(frames, primary);
  final (Alignment, List<String>)? aligned =
      reference == null ? null : _align(spec, features, reference);
  final List<double> turns = <double>[
    for (final PoseFrame frame in frames)
      if (bodyTurnDeg(frame.landmarks) case final double turn) turn,
  ];
  return MovementMeasurement(
    bodyTurnDeg: turns.isEmpty ? null : median(turns),
    timing: measurePhases(primary, timestampsMs),
    hesitation: measureHesitation(primary, timestampsMs),
    verdict: classifyMovement(
      pattern,
      spec.exerciseId,
      frames: frames,
      idleSide: _idleSide(spec, features),
    ),
    shapeDistanceDeg: aligned?.$1.distance,
    form: <FormObservation>[
      if (reference != null && aligned != null)
        ..._elbowForm(features, reference, aligned.$1),
      if (pattern != null) ...<FormObservation>[
        ..._kneeForm(spec, pattern),
        ..._trunkForm(spec, pattern),
      ],
    ],
    checkedForm: <FormIssue>{
      if (aligned != null && (pattern?.showsElbows ?? false))
        FormIssue.bentElbow,
      if (pattern?.restTilt != null && pattern?.peakTilt != null)
        FormIssue.sideLean,
    },
    directionSide: switch (spec.exerciseId) {
      'seated_lateral_trunk_lean' => _tiltSide(pattern?.peakTilt),
      'seated_upper_body_turn' => pattern?.turnSide,
      _ => null,
    },
  );
}

/// One side's share of the other side's range below which it counts as idle.
const double idleSideRatio = 0.25;

/// The side that stayed still in an exercise that moves both together.
String? _idleSide(ExerciseSpec spec, Map<String, List<double>> features) {
  if (spec.laterality != ExerciseLaterality.bilateralSync) {
    return null;
  }
  final List<double> ranges = <double>[
    for (final String name in spec.sideFeatures!)
      _range(<double>[
        for (final double value in features[name]!)
          if (value.isFinite) value,
      ]),
  ];
  if (ranges[0] < idleSideRatio * ranges[1]) {
    return 'left';
  }
  return ranges[1] < idleSideRatio * ranges[0] ? 'right' : null;
}

double _range(List<double> values) =>
    values.isEmpty ? 0 : values.reduce(math.max) - values.reduce(math.min);

String? _tiltSide(double? tilt) => tilt == null || tilt.abs() < 3
    ? null
    : tilt > 0
        ? 'right'
        : 'left';

/// Align the tracked features with the reference repetition.
///
/// Both series start from their own resting angle, and the reference is
/// scaled to the person's range. The distance then describes shape and
/// timing, because the size of the movement is reported separately.
(Alignment, List<String>)? _align(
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
  final List<String> names = <String>[];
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
    names.add(name);
    observed.add(<double>[for (final double value in user) value - userRest]);
    target.add(
      <double>[
        for (final double value in template) scale * (value - templateRest)
      ],
    );
  }
  return names.isEmpty ? null : (alignSeries(observed, target), names);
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
