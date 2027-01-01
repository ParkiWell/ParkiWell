import '../theme/app_icons.dart';
import '../widgets/adaptive_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_routine_catalog.dart';

/// What to know about [exercise] before starting: the position, how often to
/// repeat it, and what to hold on to.
///
/// Leave out the position where a heading already says it. [showsView] adds from
/// which side the figure on the same page is seen, so that nobody turns away from
/// the phone to copy it.
List<Fact> exerciseFacts(
  MotionExerciseDefinition exercise, {
  bool showsPosture = true,
  bool showsView = false,
}) => <Fact>[
  if (showsPosture)
    (
      exercise.posture == MotionExercisePosture.seated
          ? AppIcons.seated
          : AppIcons.standing,
      exercise.postureLabel,
    ),
  (AppIcons.repetitions, '${exercise.recordingRepetitionLabel} repetitions'),
  // A seated exercise already says that it takes a chair.
  if (exercise.equipment != MotionEquipment.chair)
    (AppIcons.support, exercise.equipment.label),
  if (exercise.viewNote case final String note when showsView)
    (AppIcons.show, note),
];

/// How long [routine] takes and in which position.
List<Fact> routineFacts(MotionRoutineDescription routine) => <Fact>[
  (AppIcons.clock, routine.durationLabel),
  (
    routine.requiresStanding ? AppIcons.standing : AppIcons.seated,
    routine.postureLabel,
  ),
];
