/// Reads the records of the app into a [HealthSummary].
library;

import '../Manage/saved_symptom.dart';
import '../Recovery/recovery_data.dart' show HistoryEntry, RecoverySnapshot;
import '../motion_coach/motion_exercise_catalog.dart' show exerciseName;
import '../motion_coach/motion_session_record.dart';
import '../services/medication_schedule.dart';
import '../services/record_rows.dart';
import '../singleton.dart';
import 'health_summary.dart';

/// Everything that the app has recorded, before a period is chosen.
class SummaryRecords {
  SummaryRecords.read(this._singleton, this._results)
    : _symptoms = SavedSymptom.readAll(_singleton),
      _sessions = RecoverySnapshot.read(_singleton).entries;

  final Singleton _singleton;
  final List<SavedSymptom> _symptoms;
  final List<HistoryEntry> _sessions;
  final List<MotionSessionRecord> _results;

  /// The day of the oldest record, or null without one.
  late final DateTime? firstDay = _oldest([
    for (final entry in _symptoms) ?entry.at,
    for (final dose in _singleton.doses.all) dose.record.scheduledAt,
    for (final session in _sessions) ?session.completedAt,
    for (final result in _results) result.completedAt,
  ]);

  static DateTime? _oldest(Iterable<DateTime> times) => times.isEmpty
      ? null
      : dayOf(times.reduce((a, b) => b.isBefore(a) ? b : a));

  /// The summary of [period] with all of its parts. [describe] puts the stored
  /// days and times of a schedule into words.
  HealthSummary summarize(
    SummaryPeriod period, {
    required DateTime now,
    required bool is24Hour,
    required String Function(String days, String times) describe,
  }) {
    final medications = readDoses(
      schedule: _singleton.schedule,
      scheduleIds: _singleton.scheduleIDs,
      log: _singleton.doses,
      period: period,
      now: now,
    );
    final rows = [
      for (final row in _singleton.schedule)
        if (row.isNotEmpty) MedicationRow(row),
    ];
    return HealthSummary(
      period: period,
      createdAt: now,
      is24Hour: is24Hour,
      name: _singleton.hasPersonalName ? _clean(_singleton.name) : null,
      symptoms: _inOrder([
        // The app stores the newest entry first.
        for (final entry in _symptoms.reversed)
          if (entry.at case final at? when period.contains(at))
            _symptomOf(entry, at),
      ], (entry) => entry.at),
      undatedSymptoms: _symptoms.where((entry) => entry.at == null).length,
      includesNotes: true,
      medications: medications,
      hasLateSchedule: rows.any(
        (row) =>
            medications.any(
              (item) => item.hasSchedule && item.name == row.name.trim(),
            ) &&
            (MedicationSchedule.read(row).knownSince?.isAfter(
                  DateTime(
                    period.from.year,
                    period.from.month,
                    period.from.day + 1,
                  ),
                ) ??
                true),
      ),
      schedules: [
        for (final row in rows)
          if (_schedulesIn(period, row, describe) case final schedules
              when schedules.isNotEmpty)
            (
              name: row.name.trim().isEmpty ? 'Medication' : _clean(row.name),
              details: _clean(row.details),
              schedules: schedules,
            ),
      ],
      sessions: _inOrder([
        for (final session in _sessions.reversed)
          if (session.completedAt case final at? when period.contains(at))
            (at: at, title: _clean(session.title), kind: session.kind.label),
      ], (session) => session.at),
      results: _inOrder([
        for (final result in _results.reversed)
          if (period.contains(result.completedAt))
            for (final step in result.steps)
              if (step.completedRepetitions > 0)
                (
                  at: result.completedAt,
                  isDateKnown: result.isDateKnown,
                  title: exerciseName(step.exerciseId),
                  repetitions: step.completedRepetitions,
                  score: step.overallScore?.round(),
                ),
      ], (result) => result.at),
      mayBeIncomplete:
          _singleton.historyMayBeTruncated || _singleton.hasUnopenedRecords,
    );
  }

  static SummarySymptom _symptomOf(SavedSymptom entry, DateTime at) {
    final parts = splitSymptom(entry.text);
    final note = _clean(parts.note);
    return SummarySymptom(
      at: at,
      name: switch (parts.symptom) {
        final name? => _clean(name),
        null => null,
      },
      severity: _severityOf(entry),
      note: note.isEmpty ? null : note,
    );
  }

  static SummarySeverity _severityOf(SavedSymptom entry) {
    if (entry.severity case final severity?) {
      return RatedSeverity(severity.level);
    }
    final words = _clean(entry.storedSeverity);
    return words.isEmpty ? const UnratedSeverity() : DescribedSeverity(words);
  }

  /// The schedules that [row] had in [period], oldest first. The day of a change
  /// stands before each of them.
  static List<String> _schedulesIn(
    SummaryPeriod period,
    MedicationRow row,
    String Function(String days, String times) describe,
  ) {
    String date(DateTime day) =>
        period.isOneYear ? monthAndDay(day) : longDate(day);
    final lines = <String>[];
    var from = row.startsAt;
    void add(DateTime? until, String days, String times) {
      final isInPeriod =
          (until?.isAfter(period.from) ?? true) &&
          !(from?.isAfter(period.end) ?? false);
      if (isInPeriod && days.isNotEmpty) {
        final schedule = describe(days, times);
        lines.add(
          until != null && !until.isAfter(period.end)
              ? 'Until ${date(until)}: $schedule'
              : lines.isNotEmpty && from != null
              ? 'From ${date(from!)}: $schedule'
              : schedule,
        );
      }
      from = until;
    }

    for (final (:until, :days, :times) in row.earlier) {
      add(until, days, times);
    }
    // A row of an early version can end before its days.
    add(row.endsAt, row.length > 2 ? row.days : 'Everyday', row.times);
    return lines;
  }

  /// Sorts by time. Records of one minute keep their order.
  static List<T> _inOrder<T>(List<T> items, DateTime Function(T) timeOf) => [
    for (final (_, item)
        in items.indexed.toList()..sort((a, b) {
          final byTime = timeOf(a.$2).compareTo(timeOf(b.$2));
          return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
        }))
      item,
  ];

  /// [text] without the characters that a document cannot show, such as a tab
  /// or a mark that changes the direction of the text around it.
  static String _clean(String text) => text
      .replaceAll(RegExp('\r\n?'), '\n')
      .replaceAll('\t', ' ')
      .replaceAll(
        RegExp(
          '[\u0000-\u0009\u000B-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]',
        ),
        '',
      )
      .trim();
}
