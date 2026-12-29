import 'dart:async';

import '../services/app_logger.dart';
import '../singleton.dart';
import 'motion_session_history.dart';

/// Saves a finished routine once in each place that keeps it.
///
/// Returns whether it is in Motion Coach's own history. The recovery log and
/// the account backup are best effort, because a failure there must not keep
/// the person from their results. [onLogged] replaces the recovery log and
/// the backup in tests.
Future<bool> saveMotionRoutine(
  MotionSessionRecord record,
  Map<String, Object?> evaluation, {
  required MotionSessionHistory history,
  Future<void> Function(MotionSessionRecord record)? onLogged,
}) async {
  final AppLogger logger = AppLogger();
  bool saved = true;
  try {
    await history.add(record);
  } on Object catch (error, stackTrace) {
    logger.warning('Session history write failed', error, stackTrace);
    saved = false;
  }
  // A session that measured nothing does not count as practice.
  if (record.assessedSteps > 0) {
    try {
      await (onLogged ?? _logPractice)(record);
    } on Object catch (error, stackTrace) {
      logger.warning('Recovery tracking log failed', error, stackTrace);
    }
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
