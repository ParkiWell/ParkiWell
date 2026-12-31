/// Writes a [HealthSummary] as one CSV file, a line for each record.
library;

import '../services/severity.dart' show OwnWords;
import '../services/today_plan.dart' show DoseState;
import 'health_summary.dart';

/// The columns, in order. A new one goes at the end, so that a sheet that
/// someone made from an earlier file still fits.
const List<String> csvColumns = [
  'Type',
  'Date',
  'Time',
  'Name',
  'Severity',
  'Severity level (1 to 5)',
  'Dose record',
  'Scheduled date',
  'Scheduled time',
  'Activity',
  'Repetitions',
  'Movement match score',
  'Note',
];

/// Whether the file of [summary] would have a record. It has a date in each line,
/// which totals leave out, and schedules are no records.
bool hasCsvRecords(HealthSummary summary) =>
    summary.listsEntries &&
    [
      summary.symptoms,
      summary.medications,
      summary.sessions,
      summary.results,
    ].any((items) => items?.isNotEmpty ?? false);

/// Dates are `2026-12-28` and times `09:15`, which every spreadsheet reads the
/// same way in each language. The mark at the start tells Excel that the text
/// is UTF-8, and the line ends follow RFC 4180.
String buildSummaryCsv(HealthSummary summary) {
  final rows = <(DateTime, Map<String, String>)>[
    for (final entry in summary.symptoms ?? const <SummarySymptom>[])
      (
        entry.at,
        {
          'Type': 'Symptom',
          'Date': _date(entry.at),
          'Time': _time(entry.at),
          'Name': _text(entry.label),
          'Severity': switch (entry.severity) {
            // The quotes of the label would only be in the way in a cell.
            OwnWords(:final words) => _text(words),
            final severity => severity.label,
          },
          if (entry.severity.level case final level?)
            'Severity level (1 to 5)': '${level.rank}',
          if (summary.includesNotes) 'Note': _text(entry.note ?? ''),
        },
      ),
    for (final item in summary.medications ?? const <MedicationDoses>[])
      for (final dose in item.doses)
        if (dose.state != DoseState.scheduled)
          if (dose.takenAt ??
                  DateTime(
                    dose.day.year,
                    dose.day.month,
                    dose.day.day,
                    0,
                    dose.minute ?? 0,
                  )
              case final at)
            (
              at,
              {
                'Type': 'Dose',
                // A dose of the late evening can be taken after midnight.
                'Date': _date(at),
                if (dose.takenAt case final taken?) 'Time': _time(taken),
                if (dose.plan == DosePlan.scheduled)
                  'Scheduled date': _date(dose.day),
                'Name': _text(item.label),
                'Dose record': switch (dose.state) {
                  DoseState.taken => 'Taken',
                  DoseState.skipped => 'Skipped',
                  _ => 'Not recorded',
                },
                if (dose.minute case final minute?)
                  'Scheduled time': _clock(minute ~/ 60, minute % 60),
              },
            ),
    for (final item in summary.sessions ?? const <SummarySession>[])
      (
        item.at,
        {
          'Type': 'Practice',
          'Date': _date(item.at),
          'Time': _time(item.at),
          'Name': _text(item.title),
          'Activity': item.kind,
        },
      ),
    for (final item in summary.results ?? const <SummaryResult>[])
      (
        item.at,
        {
          // The date of a video from the library is the one when it was added.
          'Type': item.isDateKnown
              ? 'Motion Coach result'
              : 'Motion Coach result (video added)',
          'Date': _date(item.at),
          'Time': _time(item.at),
          'Name': _text(item.title),
          'Repetitions': '${item.repetitions}',
          'Movement match score': item.score?.toString() ?? '',
        },
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));

  final file = StringBuffer('\uFEFF');
  void line(Iterable<String> cells) =>
      file.write('${cells.map(_quoted).join(',')}\r\n');
  line(csvColumns);
  // Otherwise the lines of such a medication would seem to be all of its doses.
  for (final item in summary.medications ?? const <MedicationDoses>[]) {
    if (!item.isScheduleUnknown) continue;
    final row = {
      'Type': 'Medication',
      'Name': _text(item.label),
      'Dose record': 'Unknown',
      'Note':
          'ParkiWell does not know the schedule of this medication for every '
          'day of the period. Doses without a record can be missing.',
    };
    line([for (final column in csvColumns) row[column] ?? '']);
  }
  for (final (_, row) in rows) {
    line([for (final column in csvColumns) row[column] ?? '']);
  }
  return file.toString();
}

String _two(int value) => value.toString().padLeft(2, '0');
String _date(DateTime at) => '${at.year}-${_two(at.month)}-${_two(at.day)}';
String _time(DateTime at) => _clock(at.hour, at.minute);
String _clock(int hour, int minute) => '${_two(hour)}:${_two(minute)}';

/// Text that a person wrote. A spreadsheet runs a cell that starts with one of
/// these signs as a formula, so an apostrophe goes before it.
String _text(String text) =>
    RegExp('^[\\s\u00A0]*[=+\\-@\uFF1D\uFF0B\uFF0D\uFF20\t\r]').hasMatch(text)
    ? "'$text"
    : text;

String _quoted(String cell) => cell.contains(RegExp('[",\r\n;]'))
    ? '"${cell.replaceAll('"', '""')}"'
    : cell;
