import 'package:flutter/foundation.dart';

import '../Recovery/recovery_data.dart' show WeekProgress;
import '../services/dose_changes.dart' show readMoment;
import '../services/record_rows.dart';
import '../singleton.dart';
import '../utils/log_timestamp.dart';
import '../utils/date_words.dart';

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
        if (entry.isNotEmpty) parseLogTimestamp(SymptomRow(entry).time),
    ]);
    final lastSession = newestOf([
      for (final session in singleton.recoverySessions)
        DateTime.tryParse(session['completed_at']?.toString() ?? '')?.toLocal(),
    ]);
    // Doses count toward the oldest record and show no date of their own.
    newestOf([
      for (final event in singleton.medicationEvents)
        // A skipped dose has no time taken.
        readMoment(event['taken_at'])?.toLocal(),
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
          if (entry.isNotEmpty) MedicationRow(entry).name,
      ],
      sessions: singleton.totalRecoverySessions,
      lastSession: lastSession,
      firstRecord: oldest,
    );
  }

  /// "First record: March 2026", or null while the oldest record is less than a
  /// month old and the line would say nothing.
  ///
  /// It names the record because a person can add past entries, so the oldest
  /// one does not date their first day with the app.
  String? firstRecordLine(DateTime now) {
    final first = firstRecord;
    if (first == null || now.difference(first).inDays < 30) return null;
    return 'First record: ${logMonthNames[first.month - 1]} ${first.year}';
  }

  String? lastSymptomLine(DateTime now) => lastSymptom == null
      ? null
      : 'Last entry: ${nearOrCalendarDay(lastSymptom!, now)}';

  String? lastSessionLine(DateTime now) => lastSession == null
      ? null
      : 'Last session: ${nearOrCalendarDay(lastSession!, now)}';

  /// The first two names, and how many more there are. A medication with two
  /// schedules is named once.
  String get medicationLine {
    final names = medications.toSet().toList();
    if (names.length <= 2) return names.join(' and ');
    return '${names.take(2).join(', ')}, and ${names.length - 2} more';
  }
}
