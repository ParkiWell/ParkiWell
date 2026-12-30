import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import 'motion_exercise_catalog.dart';

/// App-facing description of a committed `routine.v1` document.
///
/// The routine's steps, rep targets, and rests live in the asset the engine
/// validates; only presentation belongs here.
class MotionRoutineDescription {
  const MotionRoutineDescription({
    required this.routineAssetId,
    required this.title,
    required this.summary,
    required this.approximateMinutes,
    required this.icon,
    required this.requiresStanding,
  });

  /// File name (without extension) under `assets/motion/routines/`.
  final String routineAssetId;
  final String title;
  final String summary;

  /// The result of [estimatedRoutineMinutes], which a test compares with it.
  final int approximateMinutes;
  final IconData icon;

  /// Surfaced up front because a standing step needs a stable chair, more
  /// space, and a phone placed further back.
  final bool requiresStanding;

  /// How long it takes and in which position, as short facts.
  List<String> get facts => <String>[
    durationLabel,
    requiresStanding ? 'Includes standing' : 'Seated',
  ];

  String get durationLabel => 'About $approximateMinutes minutes';
}

const MotionRoutineDescription
seatedFoundationRoutine = MotionRoutineDescription(
  routineAssetId: 'seated_foundation_v1',
  title: 'Seated foundation',
  summary:
      'Arm raises, forward reaches, elbow bends, a seated march, and a side lean.',
  approximateMinutes: 5,
  icon: Icons.event_seat_rounded,
  requiresStanding: false,
);

const MotionRoutineDescription fullBodyRoutine = MotionRoutineDescription(
  routineAssetId: 'full_body_v1',
  title: 'Full body',
  summary:
      'Arm raises, elbow bends, sit-to-stand, and a seated march. Includes '
      'standing, so use a stable chair with space around it.',
  approximateMinutes: 4,
  icon: Icons.accessibility_new_rounded,
  requiresStanding: true,
);

const MotionRoutineDescription seatedMobilityRoutine = MotionRoutineDescription(
  routineAssetId: 'seated_mobility_v1',
  title: 'Seated mobility',
  summary:
      'Chest presses, upper-body turns, knee extensions, heel raises, and toe lifts from a chair.',
  approximateMinutes: 5,
  icon: Icons.chair_alt_rounded,
  requiresStanding: false,
);

const MotionRoutineDescription supportedMovementRoutine =
    MotionRoutineDescription(
      routineAssetId: 'supported_movement_v1',
      title: 'Supported standing',
      summary:
          'Backward leg reaches and shallow knee bends with a stable support.',
      approximateMinutes: 3,
      icon: Icons.accessibility_rounded,
      requiresStanding: true,
    );

const List<MotionRoutineDescription> motionRoutineCatalog =
    <MotionRoutineDescription>[
      seatedFoundationRoutine,
      fullBodyRoutine,
      seatedMobilityRoutine,
      supportedMovementRoutine,
    ];

/// How long [routine] takes at an unhurried pace, in whole minutes.
///
/// It counts a minute to set up, every repetition at twice the length of the
/// reference with a short stop after it, and the rests with their minimum
/// length. [referenceSeconds] gives the length of one reference repetition.
int estimatedRoutineMinutes(
  RoutineDefinition routine,
  double Function(String exerciseId) referenceSeconds,
) {
  double seconds = 60;
  for (final (int index, RoutineStepDefinition step) in routine.steps.indexed) {
    seconds +=
        step.targetRepetitions * (2 * referenceSeconds(step.exerciseId) + 1.2);
    if (index + 1 < routine.steps.length) {
      seconds += math.max(
        step.restDurationS,
        minimumRestBefore(routine.steps[index + 1].exerciseId).inSeconds,
      );
    }
  }
  return (seconds / 60).round();
}

/// The shortest rest before an exercise of a routine. Getting up to stand takes
/// more time than staying in the chair.
Duration minimumRestBefore(String exerciseId) =>
    motionExerciseById(exerciseId).posture == MotionExercisePosture.standing
    ? const Duration(seconds: 30)
    : const Duration(seconds: 20);
