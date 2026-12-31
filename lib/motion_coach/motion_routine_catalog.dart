/// App-facing description of a committed `routine.v1` document.
///
/// The routine's steps, rep targets, and rests live in the asset the engine
/// validates; only presentation belongs here.
class MotionRoutineDescription {
  const MotionRoutineDescription({
    required this.routineAssetId,
    required this.title,
    required this.approximateMinutes,
    required this.requiresStanding,
  });

  /// File name (without extension) under `assets/motion/routines/`.
  final String routineAssetId;
  final String title;

  /// How long it takes at an unhurried pace.
  /// `test/motion_exercise_catalog_test.dart` adds up the steps and the rests.
  final int approximateMinutes;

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

const MotionRoutineDescription seatedFoundationRoutine =
    MotionRoutineDescription(
      routineAssetId: 'seated_foundation_v1',
      title: 'Seated basics',
      approximateMinutes: 5,
      requiresStanding: false,
    );

const MotionRoutineDescription fullBodyRoutine = MotionRoutineDescription(
  routineAssetId: 'full_body_v1',
  title: 'Full body',
  approximateMinutes: 3,
  requiresStanding: true,
);

const MotionRoutineDescription seatedMobilityRoutine = MotionRoutineDescription(
  routineAssetId: 'seated_mobility_v1',
  title: 'Seated mobility',
  approximateMinutes: 5,
  requiresStanding: false,
);

const MotionRoutineDescription supportedMovementRoutine =
    MotionRoutineDescription(
      routineAssetId: 'supported_movement_v1',
      title: 'Supported standing',
      approximateMinutes: 3,
      requiresStanding: true,
    );

final List<MotionRoutineDescription> motionRoutineCatalog =
    List<MotionRoutineDescription>.unmodifiable(<MotionRoutineDescription>[
      seatedFoundationRoutine,
      fullBodyRoutine,
      seatedMobilityRoutine,
      supportedMovementRoutine,
    ]);
