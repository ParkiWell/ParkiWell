/// The words of a health summary, as headings, paragraphs, and tables.
///
/// The PDF and the preview both draw these blocks, so a person sees in the app
/// what the file says.
library;

import 'dart:math' show max, min;

import '../services/severity.dart' show NotRated;
import '../services/today_plan.dart' show DoseState;
import '../utils/date_words.dart';
import 'foreign_text.dart' show isForeign, mostPictureLetters;
import 'health_summary.dart';

sealed class SummaryBlock {
  const SummaryBlock();
}

class SummaryHeading extends SummaryBlock {
  const SummaryHeading(this.text, {this.level = 2});
  final String text;

  /// 1 to 3.
  final int level;
}

class SummaryText extends SummaryBlock {
  const SummaryText(this.text, {this.isStrong = false, this.isSoft = false});
  final String text;
  final bool isStrong;
  final bool isSoft;
}

/// A table whose first column names the row.
class SummaryTable extends SummaryBlock {
  const SummaryTable({
    required this.columns,
    required this.rows,
    this.isDense = false,
  });
  final List<SummaryColumn> columns;
  final List<SummaryRow> rows;

  /// Whether it has many columns with short values.
  final bool isDense;
}

class SummaryColumn {
  /// A column that takes [share] of the room that is left.
  const SummaryColumn(
    this.title, {
    this.share = 1,
    this.isNumber = false,
    this.group,
  }) : width = null;

  /// A column that is [width] points wide.
  const SummaryColumn.fixed(
    this.title,
    double this.width, {
    this.isNumber = false,
  }) : share = null,
       group = null;

  final String title;

  /// A title that this column shares with the ones beside it.
  final String? group;
  final double? share;
  final double? width;
  final bool isNumber;

  /// The full title, for a place that shows the column on its own.
  String get label => group == null ? title : '$group, $title';
}

class SummaryRow {
  const SummaryRow(this.cells, {this.isJoined = false});
  final List<SummaryCell> cells;

  /// Whether the next row belongs to the same moment.
  final bool isJoined;
}

class SummaryCell {
  const SummaryCell(this.text, {this.isStrong = false, this.isSoft = false});
  final String text;
  final bool isStrong;
  final bool isSoft;
}

/// How many dose times a table holds when one medication has more of them than
/// [describeSummary] is asked for. "Not recorded" then takes two lines.
const int mostDoseColumns = 8;

/// Describes [summary]. [doseColumns] is how many dose times fit beside each
/// other on the page.
List<SummaryBlock> describeSummary(
  HealthSummary summary, {
  int doseColumns = 6,
}) => _Words(summary, doseColumns).blocks().toList();

class _Words {
  _Words(this.summary, this.doseColumns);
  final HealthSummary summary;
  final int doseColumns;

  Iterable<SummaryBlock> blocks() sync* {
    yield* _head();
    if (summary.symptoms case final entries?) yield* _symptoms(entries);
    if (summary.medications case final items?) yield* _doses(items);
    if (summary.schedules case final lines?) yield* _schedules(lines);
    if (summary.sessions case final items?) yield* _practice(items);
    if (summary.results case final items?) yield* _results(items);
    if (!summary.listsEntries) return;
    if (summary.symptoms case final entries?) {
      if (summary.period.days > 45) yield* _symptomMonths(entries);
      yield* _symptomEntries(entries);
    }
    if (summary.medications case final items?) yield* _doseRecords(items);
    if (summary.sessions case final items?) yield* _practiceSessions(items);
  }

  // Overview

  Iterable<SummaryBlock> _head() sync* {
    yield const SummaryHeading('ParkiWell health summary', level: 1);
    yield SummaryText(summary.period.label, isStrong: true);
    if (summary.name case final name?) {
      yield SummaryText('Name: ${_shortened(name)}');
    }
    yield SummaryText(
      'Created on ${longDate(summary.createdAt)}',
      isSoft: true,
    );
    yield const SummaryText(
      'This report summarizes information recorded in ParkiWell. It is not a '
      'clinical assessment.',
    );
    if (summary.mayBeIncomplete) {
      yield const SummaryText(
        'It covers the records that are available on this device. Some records '
        'may be missing.',
      );
    }
  }

  Iterable<SummaryBlock> _symptoms(List<SummarySymptom> entries) sync* {
    yield const SummaryHeading('Symptoms');
    yield SummaryText(
      '${_number(entries.length)} '
      '${entries.length == 1 ? 'entry' : 'entries'} on '
      '${_dayCount(entries.map((entry) => entry.at))}. Symptom severity is '
      'self-reported. A day without an entry does not mean a day without '
      'symptoms.',
    );
    yield SummaryTable(
      columns: const [
        SummaryColumn('Symptom', share: 1.7),
        SummaryColumn.fixed('Entries', 58, isNumber: true),
        SummaryColumn.fixed('Days recorded', 88, isNumber: true),
        SummaryColumn('Severity', share: 3),
      ],
      rows: [
        for (final count in countSymptoms(entries))
          ..._rows([SummaryCell(count.name), ..._counts(count)]),
      ],
    );
    final undated = summary.undatedSymptoms;
    if (undated > 0) {
      yield SummaryText(
        undated == 1
            ? '1 entry without a readable date is not included.'
            : '${_number(undated)} entries without a readable date are not '
                  'included.',
      );
    }
  }

  List<SummaryCell> _counts(SymptomCount count) => [
    SummaryCell(_number(count.entries)),
    SummaryCell(_number(count.days)),
    SummaryCell(count.severities),
  ];

  Iterable<SummaryBlock> _doses(List<MedicationDoses> items) sync* {
    yield const SummaryHeading('Medication doses');
    yield SummaryText(
      [
        '"Not recorded" means that a scheduled dose has no record. It does not '
            'mean that the dose was missed.',
        if (items.any(
          (item) => item.strength != null || item.isRepeated && !item.isDeleted,
        ))
          'The strength beside a name is the current one in ParkiWell.',
        if (items.any((item) => item.isAsNeeded))
          '"As needed" means that the medication has no scheduled doses.',
        if (items.any((item) => item.isScheduleUnknown))
          '"Unknown" means that ParkiWell does not have the medication\'s full '
              'schedule for this period.',
        if (items.any(
          (item) =>
              item.isAddedLate && !item.isScheduleUnknown && !item.isAsNeeded,
        ))
          "Days before a medication's schedule was added to ParkiWell are not "
              'counted.',
      ].join(' '),
    );
    SummaryCell cell(int count) =>
        SummaryCell(_number(count), isSoft: count == 0);
    yield SummaryTable(
      columns: const [
        SummaryColumn('Medication'),
        SummaryColumn.fixed('Taken', 70, isNumber: true),
        SummaryColumn.fixed('Skipped', 70, isNumber: true),
        SummaryColumn.fixed('Not recorded', 90, isNumber: true),
      ],
      rows: [
        for (final item in items)
          ..._rows([
            SummaryCell(item.label),
            cell(item.count(DoseState.taken)),
            cell(item.count(DoseState.skipped)),
            // A zero would say that every scheduled dose has a record.
            if (item.isScheduleUnknown)
              const SummaryCell('Unknown', isSoft: true)
            else if (item.isAsNeeded)
              const SummaryCell('As needed', isSoft: true)
            else if (item.hasScheduledDoses)
              cell(item.count(DoseState.notRecorded))
            else
              const SummaryCell('None scheduled', isSoft: true),
          ]),
      ],
    );
  }

  Iterable<SummaryBlock> _schedules(List<ScheduleLine> lines) sync* {
    yield const SummaryHeading('Medication list');
    yield const SummaryText('As entered in ParkiWell.');
    yield SummaryTable(
      columns: const [
        SummaryColumn('Medication', share: 1.5),
        SummaryColumn('Details', share: 1.4),
        SummaryColumn('Schedule', share: 2.4),
      ],
      rows: [
        for (final line in lines)
          ..._rows([
            SummaryCell(line.name),
            SummaryCell(line.details),
            SummaryCell(line.schedules.join('\n')),
          ]),
      ],
    );
  }

  Iterable<SummaryBlock> _practice(List<SummarySession> items) sync* {
    yield const SummaryHeading('Practice');
    final byKind = <String, List<SummarySession>>{};
    for (final item in items) {
      (byKind[item.kind] ??= []).add(item);
    }
    yield SummaryTable(
      columns: const [
        SummaryColumn('Activity'),
        SummaryColumn.fixed('Sessions', 70, isNumber: true),
        SummaryColumn.fixed('Days recorded', 90, isNumber: true),
      ],
      rows: [
        for (final MapEntry(:key, :value)
            in byKind.entries.toList()
              ..sort((a, b) => b.value.length.compareTo(a.value.length)))
          SummaryRow([
            SummaryCell(key),
            SummaryCell(_number(value.length)),
            SummaryCell(_number(_days(value.map((item) => item.at)))),
          ]),
      ],
    );
  }

  Iterable<SummaryBlock> _results(List<SummaryResult> items) sync* {
    yield const SummaryHeading('Motion Coach results');
    yield const SummaryText(
      'The match score, from 0 to 100, shows how closely the movements matched '
      'the exercise guide. It is not a measure of health.',
    );
    if (!summary.listsEntries) {
      yield* _resultTotals(items);
      return;
    }
    // This table has no heading for each month, so a longer period needs the
    // year in the row.
    String moment(DateTime at) => summary.period.isOneYear
        ? _moment(at)
        : '${shortDateWithYear(at)}, ${summary.clock(at)}';
    yield SummaryTable(
      columns: const [
        SummaryColumn.fixed('Date', 126),
        SummaryColumn('Exercise'),
        SummaryColumn.fixed('Repetitions', 80, isNumber: true),
        SummaryColumn.fixed('Match score', 80, isNumber: true),
      ],
      rows: [
        for (final item in items)
          ..._rows([
            SummaryCell(
              '${item.isDateKnown ? '' : 'Video added: '}${moment(item.at)}',
            ),
            SummaryCell(item.title),
            SummaryCell(_number(item.repetitions)),
            item.score == null
                ? const SummaryCell('No score', isSoft: true)
                : SummaryCell('${item.score}'),
          ]),
      ],
    );
  }

  Iterable<SummaryBlock> _resultTotals(List<SummaryResult> items) sync* {
    if (items.any((item) => !item.isDateKnown)) {
      yield const SummaryText(
        'Results from a saved video are counted on the day the video was added '
        'to ParkiWell.',
      );
    }
    final byTitle = <String, List<SummaryResult>>{};
    for (final item in items) {
      (byTitle[item.title] ??= []).add(item);
    }
    yield SummaryTable(
      columns: const [
        SummaryColumn('Exercise', share: 1.4),
        SummaryColumn.fixed('Results', 58, isNumber: true),
        SummaryColumn.fixed('Repetitions', 80, isNumber: true),
        SummaryColumn('Match scores'),
      ],
      rows: [
        for (final MapEntry(key: title, value: own)
            in byTitle.entries.toList()..sort((a, b) {
              final byCount = b.value.length.compareTo(a.value.length);
              return byCount != 0 ? byCount : a.key.compareTo(b.key);
            }))
          ..._rows([
            SummaryCell(title),
            SummaryCell(_number(own.length)),
            SummaryCell(
              _number(own.fold(0, (sum, item) => sum + item.repetitions)),
            ),
            _scores([for (final item in own) ?item.score], of: own.length),
          ]),
      ],
    );
  }

  /// The lowest and the highest of [scores], and how many [of] the results have
  /// none.
  SummaryCell _scores(List<int> scores, {required int of}) {
    if (scores.isEmpty) return const SummaryCell('No score', isSoft: true);
    final lowest = scores.reduce(min);
    final highest = scores.reduce(max);
    final without = of - scores.length;
    return SummaryCell(
      [
        lowest == highest ? '$lowest' : '$lowest to $highest',
        if (without > 0) '$without without a score',
      ].join(', '),
    );
  }

  // Records

  /// How the most recorded symptoms changed. It shows counts, because an
  /// average of words has no meaning.
  Iterable<SummaryBlock> _symptomMonths(List<SummarySymptom> entries) sync* {
    final names = [
      for (final count in countSymptoms(entries))
        if (count.entries > 1 && count.isSymptom) count.name,
    ].take(3);
    if (names.isEmpty) return;
    yield const SummaryHeading('Most recorded symptoms by month');
    yield SummaryTable(
      columns: const [
        SummaryColumn('Symptom', share: 1.4),
        SummaryColumn.fixed('Month', 96),
        SummaryColumn.fixed('Entries', 54, isNumber: true),
        SummaryColumn.fixed('Days recorded', 86, isNumber: true),
        SummaryColumn('Severity', share: 2.8),
      ],
      rows: [
        for (final name in names)
          for (final (month, items) in _byMonth([
            for (final entry in entries)
              if (entry.name == name) entry,
          ], (entry) => entry.at))
            ..._rows([
              SummaryCell(name),
              SummaryCell(_monthName(month)),
              ..._counts(countSymptoms(items).single),
            ]),
      ],
    );
  }

  /// The entries whose note does not fit in the file. The latest notes have the
  /// first right to a place, because an appointment is mostly about them.
  Set<SummarySymptom> _withoutRoom(List<SummarySymptom> entries) {
    var letters = 0;
    return {
      for (final entry in entries.reversed)
        if (entry.note case final note? when isForeign(note))
          if ((letters += note.length) > mostPictureLetters) entry,
    };
  }

  Iterable<SummaryBlock> _symptomEntries(List<SummarySymptom> entries) sync* {
    final hasNotes = entries.any((entry) => entry.note != null);
    final leftOut = _withoutRoom(entries);
    yield const SummaryHeading('Symptom entries');
    if (leftOut.isNotEmpty) {
      yield SummaryText(
        '${_number(leftOut.length)} older '
        '${leftOut.length == 1 ? 'note' : 'notes'} with emoji or in another '
        'script ${leftOut.length == 1 ? 'is' : 'are'} left out, because the '
        'file would be too large.',
      );
    }
    for (final (month, items) in _byMonth(entries, (entry) => entry.at)) {
      if (!summary.period.isOneMonth) {
        yield SummaryHeading(_monthName(month), level: 3);
      }
      yield SummaryTable(
        columns: [
          const SummaryColumn.fixed('Date', 122),
          const SummaryColumn('Symptom', share: 1.2),
          const SummaryColumn('Severity', share: 1.2),
          if (hasNotes) const SummaryColumn('Note', share: 2),
        ],
        rows: [
          for (final (index, entry) in items.indexed)
            ..._rows(
              [
                SummaryCell(
                  _moment(entry.at),
                  isSoft: index > 0 && items[index - 1].isTogetherWith(entry),
                ),
                SummaryCell(entry.label),
                SummaryCell(
                  entry.severity.label,
                  isSoft: entry.severity is NotRated,
                ),
                if (hasNotes)
                  leftOut.contains(entry)
                      ? const SummaryCell('Note left out', isSoft: true)
                      : SummaryCell(entry.note ?? ''),
              ],
              isJoined:
                  index + 1 < items.length &&
                  entry.isTogetherWith(items[index + 1]),
            ),
        ],
      );
    }
  }

  Iterable<SummaryBlock> _doseRecords(List<MedicationDoses> items) sync* {
    final months = <DateTime, List<_DoseColumn>>{};
    for (final item in items) {
      for (final (month, doses) in _byMonth(item.doses, (dose) => dose.day)) {
        final columns = <String, _DoseColumn>{};
        for (final dose in doses) {
          final title = _columnTitle(dose);
          (columns[title] ??= _DoseColumn(
            _shortened(item.shortLabel),
            title,
            // Doses without a set time come last.
            order: dose.minute ?? 24 * 60 + dose.plan.index,
          )).add(dose);
        }
        (months[month] ??= []).addAll(
          columns.values.toList()..sort((a, b) => a.order.compareTo(b.order)),
        );
      }
    }
    yield const SummaryHeading('Dose records');
    yield const SummaryText(
      'Each scheduled time is followed by the time when the dose was taken, as '
      'recorded in ParkiWell. An empty cell means that ParkiWell has no record '
      'for that time and does not know of a scheduled dose.',
    );
    for (final month in months.keys.toList()..sort()) {
      if (!summary.period.isOneMonth) {
        yield SummaryHeading(_monthName(month), level: 3);
      }
      for (final columns in _packed(months[month]!)) {
        yield _doseTable(columns);
      }
    }
  }

  /// About how many letters of a name fit above one dose time.
  static const int _nameLength = 9;

  /// Puts the medications side by side while they fit. The columns of one
  /// medication stay together unless it has too many of them. A long name above
  /// few columns makes them wider, so that it does not break inside a word.
  List<List<_DoseColumn>> _packed(List<_DoseColumn> columns) {
    final byName = <String, List<_DoseColumn>>{};
    for (final column in columns) {
      (byName[column.name] ??= []).add(column);
    }
    final tables = <List<_DoseColumn>>[];
    var used = 0.0;
    for (final MapEntry(key: name, value: own) in byName.entries) {
      final longestWord = name
          .split(RegExp(r'\s'))
          .fold(0, (most, word) => max(most, word.length));
      final share = (longestWord / _nameLength / own.length).clamp(1.0, 3.0);
      for (final column in own) {
        column.share = share;
      }
      final needed = share * own.length;
      if (tables.isNotEmpty && used + needed <= doseColumns) {
        tables.last.addAll(own);
        used += needed;
        continue;
      }
      for (var i = 0; i < own.length; i += mostDoseColumns) {
        final part = own.skip(i).take(mostDoseColumns).toList();
        tables.add(part);
        used = share * part.length;
      }
    }
    return tables;
  }

  SummaryTable _doseTable(List<_DoseColumn> columns) {
    final days = {for (final column in columns) ...column.cells.keys}.toList()
      ..sort();
    return SummaryTable(
      isDense: true,
      columns: [
        const SummaryColumn.fixed('Date', 72),
        for (final column in columns)
          SummaryColumn(column.title, group: column.name, share: column.share),
      ],
      rows: [
        for (final day in days)
          SummaryRow([
            SummaryCell(_day(day)),
            for (final column in columns) _doseCell(column.cells[day]),
          ]),
      ],
    );
  }

  String _columnTitle(SummaryDose dose) => switch (dose.minute) {
    final minute? => summary.clock(
      DateTime(2000, 1, 1, minute ~/ 60, minute % 60),
    ),
    null => switch (dose.plan) {
      DosePlan.unscheduled => 'Unscheduled',
      DosePlan.asNeeded => 'As needed',
      DosePlan.scheduled || DosePlan.unknown => 'No set time',
    },
  };

  /// "7:12 AM", with the date when it was another day, such as after midnight.
  String _takenText(SummaryDose dose) {
    final at = dose.takenAt;
    if (at == null) return 'Taken';
    final time = summary.clock(at);
    return dayOf(at) == dose.day ? time : '$time, ${_day(at).substring(5)}';
  }

  SummaryCell _doseCell(List<SummaryDose>? doses) {
    if (doses == null) return const SummaryCell('');
    final states = {for (final dose in doses) dose.state};
    return SummaryCell(
      [
        for (final dose in doses)
          switch (dose.state) {
            DoseState.taken => _takenText(dose),
            DoseState.skipped => 'Skipped',
            DoseState.notRecorded => 'Not recorded',
            // A dose of today whose time has not come.
            DoseState.scheduled => 'Scheduled',
          },
      ].join(', '),
      isStrong: states.contains(DoseState.skipped),
      isSoft:
          !states.contains(DoseState.taken) &&
          !states.contains(DoseState.skipped),
    );
  }

  Iterable<SummaryBlock> _practiceSessions(List<SummarySession> items) sync* {
    yield const SummaryHeading('Practice sessions');
    for (final (month, sessions) in _byMonth(items, (item) => item.at)) {
      if (!summary.period.isOneMonth) {
        yield SummaryHeading(_monthName(month), level: 3);
      }
      yield SummaryTable(
        columns: const [
          SummaryColumn.fixed('Date', 122),
          SummaryColumn('Session', share: 1.6),
          SummaryColumn('Activity'),
        ],
        rows: [
          for (final item in sessions)
            ..._rows([
              SummaryCell(_moment(item.at)),
              SummaryCell(item.title),
              SummaryCell(item.kind),
            ]),
        ],
      );
    }
  }

  // Long texts

  /// How much of a cell stands in one row, in letters. A restored record can
  /// hold ten thousand of them, and a row cannot continue on the next page.
  static const int _longestCell = 340;

  /// About how many letters a line of the narrowest such column has.
  static const int _lineLength = 24;

  /// One row, or several when a cell is too long for one. Each of them begins
  /// with the first cell.
  static Iterable<SummaryRow> _rows(
    List<SummaryCell> cells, {
    bool isJoined = false,
  }) sync* {
    final parts = [for (final cell in cells) _parts(cell.text)];
    final count = parts.fold(
      1,
      (most, own) => own.length > most ? own.length : most,
    );
    for (var row = 0; row < count; row++) {
      yield SummaryRow([
        for (final (index, cell) in cells.indexed)
          row == 0
              ? SummaryCell(
                  parts[index].first,
                  isStrong: cell.isStrong,
                  isSoft: cell.isSoft,
                )
              : row < parts[index].length
              ? SummaryCell(parts[index][row], isStrong: cell.isStrong)
              : SummaryCell(switch (index) {
                  0 => parts[0].first,
                  1 => '(continued)',
                  _ => '',
                }, isSoft: true),
      ], isJoined: isJoined || row + 1 < count);
    }
  }

  /// [text] in pieces of at most [_longestCell] letters. A new line counts as a
  /// full one, and a wide letter, such as a Chinese one, counts as two.
  static List<String> _parts(String text) {
    if (text.length < _longestCell ~/ _lineLength) return [text];
    final parts = <String>[];
    var start = 0;
    var space = 0;
    var size = 0;
    var i = 0;
    for (final rune in text.runes) {
      size += rune == 0x0A ? _lineLength : (rune > 0x10FF ? 2 : 1);
      if (size > _longestCell) {
        final end = space > start ? space : i;
        parts.add(text.substring(start, end).trim());
        start = end;
        size = 0;
      }
      i += rune > 0xFFFF ? 2 : 1;
      if (rune == 0x20 || rune == 0x0A) space = i;
    }
    return parts..add(text.substring(start).trim());
  }

  /// A name for a place that has no second row for the rest of it.
  static String _shortened(String name) {
    const longest = 80;
    if (name.length <= longest) return name;
    return '${String.fromCharCodes(name.runes.take(longest)).trim()}...';
  }

  // Words

  static int _days(Iterable<DateTime> times) => times.map(dayOf).toSet().length;

  static String _dayCount(Iterable<DateTime> times) {
    final days = _days(times);
    return '${_number(days)} ${days == 1 ? 'day' : 'days'}';
  }

  /// "1,466".
  static String _number(int value) => value.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (match) => '${match[1]},',
  );

  /// "Mon, Dec 28".
  static String _day(DateTime at) =>
      '${weekdayNames[at.weekday - 1].substring(0, 3)}, '
      '${logMonthNames[at.month - 1].substring(0, 3)} ${at.day}';

  String _moment(DateTime at) => '${_day(at)}, ${summary.clock(at)}';

  static String _monthName(DateTime month) =>
      '${logMonthNames[month.month - 1]} ${month.year}';

  static Iterable<(DateTime, List<T>)> _byMonth<T>(
    List<T> items,
    DateTime Function(T) timeOf,
  ) sync* {
    var start = 0;
    for (var i = 1; i <= items.length; i++) {
      final first = timeOf(items[start]);
      if (i < items.length &&
          timeOf(items[i]).month == first.month &&
          timeOf(items[i]).year == first.year) {
        continue;
      }
      yield (DateTime(first.year, first.month), items.sublist(start, i));
      start = i;
    }
  }
}

/// The doses of one medication at one time of the day, in one month.
class _DoseColumn {
  _DoseColumn(this.name, this.title, {required this.order});

  final String name;
  final String title;
  final int order;

  /// How wide it is beside the others.
  double share = 1;
  final Map<DateTime, List<SummaryDose>> cells = {};

  void add(SummaryDose dose) => (cells[dose.day] ??= []).add(dose);
}
