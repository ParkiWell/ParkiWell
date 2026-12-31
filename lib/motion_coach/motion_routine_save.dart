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
  String? id,
  DateTime? completedAt,
}) => MotionSessionRecord.fromMotionCheck(
  id: id,
  exerciseId: exercise.exerciseId,
  exerciseTitle: exercise.shortTitle,
  completedAt: completedAt ?? DateTime.now(),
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
/// How well the camera could measure it makes no difference. A record takes the
/// place of an earlier one with its id, so a failed attempt can be repeated.
/// Without [backsUp] the account gets nothing yet.
Future<bool> saveMotionRoutine(
  MotionSessionRecord record,
  Map<String, Object?> evaluation, {
  required MotionSessionHistory history,
  Future<void> Function(MotionSessionRecord record)? onLogged,
  bool backsUp = true,
}) async {
  if (record.completedRepetitions == 0) return false;
  final AppLogger logger = AppLogger();
  bool saved = true;
  try {
    await history.put(record);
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
  if (saved && backsUp && onLogged == null) {
    unawaited(
      Singleton().queueMotionSessionSync(
        record: record,
        evaluation: evaluation,
      ),
    );
  }
  return saved;
}

/// Builds the record of a session so far.
typedef MotionRecordBuilder =
    MotionSessionRecord Function({
      required String id,
      required DateTime completedAt,
    });

/// Stores one session, from its first pause to its end.
///
/// A pause can last until the phone closes the app, so the repetitions are
/// stored as soon as the session stops. Every later save replaces the one
/// before it, because all of them have one id and one time. The practice
/// history accepts an id once, so it never shows a session twice.
///
/// The account receives the finished session only. Another device keeps the
/// first measured version of a session that it gets, and that must not be an
/// unfinished one.
class MotionSessionKeeper {
  MotionSessionKeeper({required this.history, this.onLogged});

  final MotionSessionHistory history;

  /// See [saveMotionRoutine].
  final Future<void> Function(MotionSessionRecord record)? onLogged;

  final String _id = const Uuid().v4();
  DateTime? _completedAt;
  int _kept = 0;

  /// Whether a save was tried, which can store the session in one place and
  /// fail in another.
  bool _hasTried = false;
  bool _isDiscarded = false;
  Future<void> _work = Future<void>.value();

  /// Whether the first [repetitions] are on this device.
  bool hasKept(int repetitions) => repetitions > 0 && _kept == repetitions;

  /// Stores an unfinished session. Returns whether it is on this device. A
  /// session that was discarded stays away, although its page can still pause
  /// while it closes.
  Future<bool> keep(MotionRecordBuilder build) => _inOrder(() async {
    if (_isDiscarded) return false;
    final MotionSessionRecord record = _build(build);
    if (hasKept(record.completedRepetitions)) return true;
    _hasTried = true;
    final bool saved = await saveMotionRoutine(
      record,
      const <String, Object?>{},
      history: history,
      onLogged: onLogged,
      backsUp: false,
    );
    if (saved) _kept = record.completedRepetitions;
    return saved;
  });

  /// Stores the finished session.
  Future<({MotionSessionRecord record, bool saved})> finish(
    MotionRecordBuilder build, {
    Map<String, Object?> evaluation = const <String, Object?>{},
  }) {
    final MotionSessionRecord record = _build(build);
    return _inOrder(
      () async => (
        record: record,
        saved: await saveMotionRoutine(
          record,
          evaluation,
          history: history,
          onLogged: onLogged,
        ),
      ),
    );
  }

  MotionSessionRecord _build(MotionRecordBuilder build) =>
      build(id: _id, completedAt: _completedAt ??= DateTime.now());

  /// Removes what was stored, for a person who does not want the session.
  Future<void> discard() {
    _isDiscarded = true;
    return _inOrder(() async {
      if (!_hasTried) return;
      _kept = 0;
      // The practice history can hold a session that Motion Coach's own history
      // could not store, so each place is cleared whatever happens in another.
      await _remove(() => history.removeById(_id));
      if (onLogged != null) return;
      // The account can have it already, because a load sends every result that
      // the account does not know.
      await _remove(() => Singleton().deleteMotionSession(_id));
      await _remove(() => Singleton().deleteRecoverySessionById(_id));
    });
  }

  Future<void> _remove(Future<Object?> Function() from) async {
    try {
      await from();
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Session was not discarded', error, stackTrace);
    }
  }

  Future<T> _inOrder<T>(Future<T> Function() work) {
    final Future<T> result = _work.then((_) => work());
    _work = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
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
