import 'dart:async';

import 'package:uuid/uuid.dart';

import '../services/app_logger.dart';
import '../singleton.dart';
import 'motion_analysis.dart' show motionCoachEngineVersion;
import 'motion_exercise_catalog.dart';
import 'motion_session_history.dart';

/// What the live session counted of a single [exercise]. No report describes it
/// yet, and one that follows takes its id.
MotionSessionRecord countOfExercise(
  MotionExerciseDefinition exercise, {
  required int repetitions,
  required bool endedEarly,
}) => MotionSessionRecord.fromMotionCheck(
  exerciseId: exercise.exerciseId,
  exerciseTitle: exercise.shortTitle,
  completedAt: DateTime.now(),
  assessed: false,
  coverage: 0,
  completedRepetitions: repetitions,
  targetRepetitions: exercise.maximumRecordingRepetitions,
  // An exercise asks for a range such as 3 to 5 repetitions, so the lower
  // number completes it.
  status: repetitions >= exercise.minimumRecordingRepetitions
      ? MotionStepStatus.completed
      : endedEarly
      ? MotionStepStatus.endedEarly
      : MotionStepStatus.timeLimit,
  engineVersion: motionCoachEngineVersion,
  repetitions: const <MotionSessionRep>[],
);

/// Saves a finished routine, or the count of a single exercise, once in each
/// place that keeps it.
///
/// Returns whether it is in Motion Coach's own history. The recovery log and
/// the account backup are best effort, because a failure there must not keep
/// the person from their results. [onLogged] replaces the recovery log and
/// the backup in tests.
///
/// A session without a single repetition is no practice and is saved nowhere.
/// How well the camera could measure it makes no difference. Saving the same
/// record again adds nothing twice, so a failed attempt can be repeated.
Future<bool> saveMotionRoutine(
  MotionSessionRecord record,
  Map<String, Object?> evaluation, {
  required MotionSessionHistory history,
  Future<void> Function(MotionSessionRecord record)? onLogged,
}) async {
  if (record.completedRepetitions == 0) return false;
  final AppLogger logger = AppLogger();
  bool saved = true;
  try {
    await history.add(record);
  } on Object catch (error, stackTrace) {
    logger.warning('Session history write failed', error, stackTrace);
    saved = false;
  }
  try {
    await (onLogged ?? _logPractice)(record);
  } on Object catch (error, stackTrace) {
    logger.warning('Recovery tracking log failed', error, stackTrace);
  }
  // Account backup respects the sync preference internally.
  if (saved && onLogged == null) {
    unawaited(
      Singleton().queueMotionSessionSync(
        record: record,
        evaluation: evaluation,
      ),
    );
  }
  return saved;
}

Future<void> _logPractice(MotionSessionRecord record) =>
    Singleton().recordMotionCoachSession(
      recordId: record.id,
      routineId: record.routineId,
      title: 'Motion coach: ${record.routineName}',
      completedAt: record.completedAt,
    );

/// Adds an exercise that someone did without the camera to the practice
/// history, and returns the id of that entry. It has no Motion Coach result,
/// because nothing was measured. Without [completedAt] it was done now.
Future<String> logManualExercise(
  MotionExerciseDefinition exercise, {
  DateTime? completedAt,
}) async {
  final String id = const Uuid().v4();
  await Singleton().recordMotionCoachSession(
    recordId: id,
    routineId: manualExerciseId(exercise),
    title: 'Motion coach: ${exercise.shortTitle}',
    completedAt: completedAt,
  );
  return id;
}
