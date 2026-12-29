import 'package:flutter/foundation.dart';

import '../Recovery/recovery_data.dart' show WeekProgress;
import '../settings/friendly_dates.dart';
import '../singleton.dart';
import '../utils/log_timestamp.dart';

/// What the Profile tab says about the person's records, worked out once
/// for each change to them.
@immutable
class ProfileFacts {
  final WeekProgress week;
  final int symptoms;
  final DateTime? lastSymptom;
  final List<String> medications;
  final int sessions;
  final DateTime? lastSession;

  /// The date of the oldest record of any kind.
  final DateTime? firstRecord;

  const ProfileFacts({
    required this.week,
    required this.symptoms,
    required this.lastSymptom,
    required this.medications,
    required this.sessions,
    required this.lastSession,
    required this.firstRecord,
  });

  factory ProfileFacts.of(Singleton singleton) {
    DateTime? oldest;
    DateTime? newestOf(Iterable<DateTime?> dates) {
      DateTime? newest;
      for (final date in dates) {
        if (date == null) continue;
        if (newest == null || date.isAfter(newest)) newest = date;
        if (oldest == null || date.isBefore(oldest!)) oldest = date;
      }
      return newest;
    }

    final lastSymptom = newestOf([
      for (final entry in singleton.log)
        if (entry.isNotEmpty) parseLogTimestamp(entry[0]),
    ]);
    final lastSession = newestOf([
      for (final session in singleton.recoverySessions)
        DateTime.tryParse(session['completed_at']?.toString() ?? '')?.toLocal(),
    ]);
    // Doses count toward the oldest record and show no date of their own.
    newestOf([
      for (final event in singleton.medicationEvents)
        DateTime.tryParse(event['taken_at']?.toString() ?? '')?.toLocal(),
    ]);

    return ProfileFacts(
      week: WeekProgress(
        movementDone: singleton.weeklyPhysicalExerciseSessions,
        movementGoal: singleton.weeklyPhysicalExerciseGoal,
        speechDone: singleton.weeklySpeechExerciseSessions,
        speechGoal: singleton.weeklySpeechExerciseGoal,
      ),
      symptoms: singleton.log.length,
      lastSymptom: lastSymptom,
      medications: [
        for (final entry in singleton.schedule)
          if (entry.isNotEmpty) entry[0],
      ],
      sessions: singleton.totalRecoverySessions,
      lastSession: lastSession,
      firstRecord: oldest,
    );
  }

  bool get isNew => symptoms == 0 && medications.isEmpty && sessions == 0;

  /// "Records since March 2026", or null while the oldest record is less
  /// than a month old and the line would say nothing.
  ///
  /// It speaks of records because a person can add past entries, so the
  /// oldest one does not date their first day with the app.
  String? recordsSince(DateTime now) {
    final first = firstRecord;
    if (first == null || now.difference(first).inDays < 30) return null;
    return 'Records since ${logMonthNames[first.month - 1]} ${first.year}';
  }

  String? lastSymptomLine(DateTime now) => lastSymptom == null
      ? null
      : 'Last entry ${relativeDay(lastSymptom!, now)}';

  String? lastSessionLine(DateTime now) =>
      lastSession == null ? null : 'Last one ${relativeDay(lastSession!, now)}';

  /// The first two names, and how many more there are.
  String get medicationLine {
    if (medications.length <= 2) return medications.join(' and ');
    return '${medications.take(2).join(', ')}, and '
        '${medications.length - 2} more';
  }
}
