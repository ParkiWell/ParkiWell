/// The words of a health summary, as headings, tables, and charts.
///
/// The PDF and the preview both draw these blocks, so a person sees in the app
/// what the file says.
library;

import 'dart:math' show max;

import '../motion_coach/motion_session_record.dart' show medianOf;
import '../services/dose_changes.dart' show isSameMedicationName;
import '../services/severity.dart' show NotRated, SeverityLevel;
import '../services/today_plan.dart' show DoseState;
import '../utils/date_words.dart';
import '../utils/words.dart' show sentence;
import 'foreign_text.dart' show isForeign, mostPictureLetters;
import 'health_summary.dart';
import 'summary_blocks.dart';
import 'summary_charts.dart';

export 'summary_blocks.dart';

/// How many dose times a table holds when one medication has more of them than
/// [describeSummary] is asked for. "Not recorded" then takes two lines.
const int mostDoseColumns = 8;

/// The width of the column with the days of the doses, in points.
const double doseDateWidth = 66;

/// Describes [summary]. [doseColumns] is how many dose times fit beside each
/// other on the page.
///
/// The totals of each kind of record come first. The records themselves follow
/// them, because a doctor reads the first page and looks up the rest.
List<SummaryBlock> describeSummary(
  HealthSummary summary, {
  double doseColumns = 6,
}) => _Words(summary, doseColumns).blocks().toList();

class _Words {
  _Words(this.summary, this.doseColumns);
  final HealthSummary summary;
  final double doseColumns;

  late final Map<String, List<SummaryResult>> _resultsByTitle = _byCount(
    summary.results ?? const [],
    (item) => item.title,
  );

  Iterable<SummaryBlock> blocks() sync* {
    yield* _opening();
    yield* _overview();
    if (summary.symptoms case final entries?) yield* _symptoms(entries);
    if (summary.schedules case final lines?) yield* _schedules(lines);
    if (summary.medications case final items?) yield* _doses(items);
    if (summary.sessions case final items?) yield* _practice(items);
    if (summary.results case final items?) yield* _results(items);
    if (!summary.listsEntries) return;
    if (summary.symptoms case final entries?) yield* _symptomEntries(entries);
    if (summary.medications case final items?) yield* _doseRecords(items);
    if (summary.sessions case final items?) yield* _practiceSessions(items);
    if (summary.results case final items?) yield* _resultRecords(items);
  }

  // Opening and overview

  Iterable<SummaryBlock> _opening() sync* {
    yield const SummaryHeading('Health summary', level: 1);
    yield SummaryFacts([
      if (summary.name case final name?)
        (label: 'Name', value: _shortened(name)),
      (label: 'Period', value: summary.period.label),
      (label: 'Created', value: longDate(summary.createdAt)),
      if (_kinds() case final kinds when kinds.isNotEmpty)
        (label: 'Includes', value: sentence(kinds.join(', '))),
      if (!summary.listsEntries)
        (label: 'Detail', value: 'Totals without individual dates and times'),
    ]);
    yield const SummaryText.note(
      'This summary contains information recorded in ParkiWell. It is not a '
      'clinical assessment.',
    );
    if (summary.mayBeIncomplete) {
      yield const SummaryText.note(
        'It covers the records available on this device. Some records may be '
        'missing.',
      );
    }
    if (summary.isEmpty) {
      yield const SummaryText('There are no records in this period.');
    }
  }

  List<String> _kinds() => [
    if (summary.symptoms case final entries?)
      entries.any((entry) => entry.note != null)
          ? 'symptoms with notes'
          : 'symptoms',
    if (summary.schedules != null) 'medications',
    if (summary.medications != null) 'doses',
    if (summary.sessions != null) 'practice sessions',
    if (summary.results != null) 'Motion Coach results',
  ];

  Iterable<SummaryBlock> _overview() sync* {
    final symptomDays = summary.symptoms == null
        ? null
        : _days(summary.symptoms!.map((entry) => entry.at));
    final medications = summary.medications;
    int doses(DoseState state) =>
        medications!.fold(0, (sum, item) => sum + item.count(state));
    // Without every schedule, the number would be too low. The table of the
    // doses says which one is unknown.
    final unrecorded = medications != null && knowsSchedules(medications)
        ? doses(DoseState.notRecorded)
        : null;
    final rows = [
      [
        if (symptomDays != null)
          (
            label: 'Days with symptom entries',
            value: '${_number(symptomDays)} of ${_number(summary.period.days)}',
          ),
        if (summary.sessions case final items?)
          (label: 'Practice sessions', value: _number(items.length)),
        if (summary.results case final items?)
          (label: 'Motion Coach results', value: _number(items.length)),
      ],
      if (medications != null)
        [
          (
            label: 'Doses recorded as taken',
            value: _number(doses(DoseState.taken)),
          ),
          (
            label: 'Doses recorded as skipped',
            value: _number(doses(DoseState.skipped)),
          ),
          if (unrecorded != null)
            (
              label: 'Scheduled doses without a record',
              value: _number(unrecorded),
            ),
        ],
    ].where((row) => row.isNotEmpty).toList();
    final figures = rows.expand((row) => row).length;
    // The section of a single kind of record begins with its number anyway.
    if (figures == 0 || figures == 1 && symptomDays == null) return;
    yield const SummaryHeading('Overview');
    yield SummaryFigures(rows);
    final gaps = [
      if (symptomDays != null && symptomDays < summary.period.days)
        'a day without a symptom entry may still have had symptoms',
      if ((unrecorded ?? 0) > 0)
        'a dose without a record may still have been taken',
    ];
    if (gaps.isNotEmpty) {
      yield SummaryText.note('${sentence(gaps.join(', and '))}.');
    }
  }

  // Totals

  /// Each label has room on one line.
  static final List<SummaryColumn> _severityColumns = [
    for (final (level, width) in [
      (SeverityLevel.veryMild, 52.0),
      (SeverityLevel.mild, 38.0),
      (SeverityLevel.moderate, 54.0),
      (SeverityLevel.severe, 46.0),
      (SeverityLevel.verySevere, 60.0),
    ])
      SummaryColumn.fixed(
        level.label,
        width,
        isNumber: true,
        group: 'Severity',
      ),
  ];

  /// How often each symptom had each severity, or one symptom in each month. The
  /// two kinds of entries without a level have a column only when there are any.
  SummaryTable _severityTable(
    Iterable<(String, SymptomCount)> counts, {
    String rowTitle = 'Symptom',
    String? title,
  }) {
    final hasOwnWords = counts.any((item) => item.$2.inOwnWords > 0);
    final hasUnrated = counts.any((item) => item.$2.unrated > 0);
    return SummaryTable(
      title: title,
      isDense: true,
      columns: [
        SummaryColumn(rowTitle, place: SummaryPlace.title),
        const SummaryColumn.fixed('Entries', 46, isNumber: true),
        const SummaryColumn.fixed('Days', 38, isNumber: true),
        ..._severityColumns,
        if (hasOwnWords)
          const SummaryColumn.fixed(
            'Own words',
            44,
            isNumber: true,
            group: 'Severity',
          ),
        if (hasUnrated)
          const SummaryColumn.fixed(
            'Not rated',
            42,
            isNumber: true,
            group: 'Severity',
          ),
      ],
      rows: [
        for (final (name, count) in counts)
          ..._rows([
            SummaryCell(name),
            SummaryCell(_number(count.entries)),
            SummaryCell(_number(count.days)),
            for (final level in SeverityLevel.values) _count(count.at(level)),
            if (hasOwnWords) _count(count.inOwnWords),
            if (hasUnrated) _count(count.unrated),
          ], counts: sentence(count.severities)),
      ],
    );
  }

  /// A zero is quieter than the other numbers.
  static SummaryCell _count(int count) =>
      SummaryCell(_number(count), isSoft: count == 0);

  Iterable<SummaryBlock> _symptoms(List<SummarySymptom> entries) sync* {
    yield const SummaryHeading('Symptoms');
    yield _severityTable([
      for (final count in countSymptoms(entries)) (count.name, count),
    ]);
    yield const SummaryText.note(
      'Severity is self-reported on a five-point scale from very mild to very '
      'severe.',
    );
    final undated = summary.undatedSymptoms;
    if (undated > 0) {
      yield SummaryText.note(
        undated == 1
            ? '1 entry without a readable date is not included.'
            : '${_number(undated)} entries without a readable date are not '
                  'included.',
      );
    }
    if (countsByMonth(summary.period)) {
      yield* _symptomMonths(entries);
      return;
    }
    // A mark stands for one entry on one day, which totals do not show.
    if (!summary.listsEntries) return;
    final found = severityPlots(entries, summary.period);
    if (found == null) return;
    final shown = {for (final plot in found.plots.plots) plot.title};
    final isRated = entries
        .where((entry) => shown.contains(entry.name))
        .every((entry) => entry.severity.level != null);
    yield const SummaryHeading('Severity over time', level: 3);
    yield SummaryText.note(
      [
        isRated
            ? 'Each mark is one entry. Days without a mark have no entry for '
                  'that symptom.'
            : 'Each mark is one rated entry. Days without a mark have no '
                  'rated entry for that symptom.',
        if (found.isPartial)
          'The charts show the $mostPlots symptoms with the most entries.',
      ].join(' '),
    );
    yield found.plots;
  }

  /// How the most recorded symptoms changed. It shows counts, because an
  /// average of words has no meaning.
  Iterable<SummaryBlock> _symptomMonths(List<SummarySymptom> entries) sync* {
    final names = [
      for (final count in countSymptoms(entries))
        if (count.entries > 1 && count.isSymptom) count.name,
    ].take(3);
    if (names.isEmpty) return;
    yield const SummaryHeading('Most recorded symptoms by month', level: 3);
    final spans = spansOf(summary.period);
    for (final name in names) {
      yield _severityTable(
        [
          for (final span in spans)
            (
              spanLabel(span, summary.period),
              countSymptoms([
                    for (final entry in entries)
                      if (entry.name == name && span.contains(entry.at)) entry,
                  ]).firstOrNull ??
                  SymptomCount(name, isSymptom: true),
            ),
        ],
        rowTitle: 'Month',
        title: name,
      );
    }
  }

  Iterable<SummaryBlock> _schedules(List<ScheduleLine> lines) sync* {
    final hasDetails = lines.any((line) => line.details.isNotEmpty);
    yield const SummaryHeading('Medications');
    yield SummaryTable(
      columns: [
        const SummaryColumn(
          'Medication',
          share: 1.5,
          place: SummaryPlace.title,
        ),
        if (hasDetails)
          const SummaryColumn(
            'Strength or instructions',
            share: 1.5,
            place: SummaryPlace.detail,
          ),
        const SummaryColumn('Schedule', share: 2.3, place: SummaryPlace.detail),
      ],
      rows: [
        for (final line in lines)
          ..._rows([
            SummaryCell(line.name),
            if (hasDetails) SummaryCell(line.details),
            SummaryCell(line.schedules.join('\n')),
          ]),
      ],
    );
    yield const SummaryText.note('As entered in ParkiWell.');
  }

  Iterable<SummaryBlock> _doses(List<MedicationDoses> items) sync* {
    yield const SummaryHeading('Doses');
    yield SummaryTable(
      columns: const [
        SummaryColumn('Medication', place: SummaryPlace.title),
        SummaryColumn.fixed('Taken', 64, isNumber: true),
        SummaryColumn.fixed('Skipped', 68, isNumber: true),
        SummaryColumn.fixed('Not recorded', 92, isNumber: true),
      ],
      rows: [
        for (final item in items)
          ..._rows([
            SummaryCell(item.label),
            _count(item.count(DoseState.taken)),
            _count(item.count(DoseState.skipped)),
            // A zero would say that every scheduled dose has a record.
            if (item.isScheduleUnknown)
              const SummaryCell('Unknown', isSoft: true)
            else if (item.isAsNeeded)
              const SummaryCell('As needed', isSoft: true)
            else if (item.hasScheduledDoses)
              _count(item.count(DoseState.notRecorded))
            else
              const SummaryCell('None scheduled', isSoft: true),
          ]),
      ],
    );
    for (final (applies, note) in [
      (
        true,
        '"Not recorded" means that ParkiWell has no entry for a scheduled '
            'dose. It does not mean that the dose was missed.',
      ),
      (
        items.any((item) => item.isAsNeeded),
        '"As needed" means that the medication has no scheduled doses.',
      ),
      (
        items.any((item) => item.isScheduleUnknown),
        '"Unknown" means that ParkiWell does not have the full schedule for '
            'this period.',
      ),
      (
        items.any(
          (item) => item.strength != null || item.isRepeated && !item.isDeleted,
        ),
        'The strength shown is the one currently entered in ParkiWell.',
      ),
      (
        items.any(
          (item) =>
              item.isAddedLate && !item.isScheduleUnknown && !item.isAsNeeded,
        ),
        'Days before a medication was added to ParkiWell are not counted.',
      ),
      (
        summary.schedules?.any(
              (line) => !items.any(
                (item) => isSameMedicationName(item.name, line.name),
              ),
            ) ??
            false,
        'A medication without a recorded dose in this period is not listed '
            'or counted here.',
      ),
    ]) {
      if (applies) yield SummaryText.note(note);
    }
    if (doseBars(items, summary.period) case final bars?) {
      final isComplete = knowsSchedules(items);
      yield SummaryHeading(
        '${isComplete ? 'Doses' : 'Recorded doses'} by '
        '${bars.rowTitle.toLowerCase()}',
        level: 3,
      );
      yield bars;
      if (!isComplete) {
        yield const SummaryText.note(
          'Doses without a record are not shown, because ParkiWell does not '
          'have every schedule for this period.',
        );
      }
    }
  }

  Iterable<SummaryBlock> _practice(List<SummarySession> items) sync* {
    yield const SummaryHeading('Practice');
    yield SummaryTable(
      columns: const [
        SummaryColumn('Activity', place: SummaryPlace.title),
        SummaryColumn.fixed('Sessions', 76, isNumber: true),
        SummaryColumn.fixed('Days', 60, isNumber: true),
      ],
      rows: [
        for (final MapEntry(:key, :value) in _byCount(
          items,
          (item) => item.kind,
        ).entries)
          SummaryRow([
            SummaryCell(key),
            SummaryCell(_number(value.length)),
            SummaryCell(_number(_days(value.map((item) => item.at)))),
          ]),
      ],
    );
    if (sessionBars(items, summary.period) case final bars?) {
      yield SummaryHeading(
        'Sessions by ${bars.rowTitle.toLowerCase()}',
        level: 3,
      );
      yield bars;
    }
  }

  Iterable<SummaryBlock> _results(List<SummaryResult> items) sync* {
    yield const SummaryHeading('Motion Coach');
    var leftOut = 0;
    SummaryCell range(List<SummaryResult> own) {
      final alike = comparableResults(own);
      leftOut += own.where((item) => item.ranges.isNotEmpty).length;
      leftOut -= alike.length;
      return _range([for (final item in alike) ...item.ranges]);
    }

    yield SummaryTable(
      columns: const [
        SummaryColumn('Exercise', place: SummaryPlace.title),
        SummaryColumn.fixed('Sessions', 76, isNumber: true),
        SummaryColumn.fixed('Repetitions', 84, isNumber: true),
        SummaryColumn.fixed('Range of motion', 110, isNumber: true),
      ],
      rows: [
        for (final MapEntry(key: title, value: own) in _resultsByTitle.entries)
          ..._rows([
            SummaryCell(title),
            SummaryCell(_number(own.map((item) => item.at).toSet().length)),
            SummaryCell(
              _number(own.fold(0, (sum, item) => sum + item.repetitions)),
            ),
            range(own),
          ]),
      ],
    );
    yield const SummaryText.note(
      "These measurements come from the camera of the person's phone. The range "
      'of motion is the median of all measured repetitions.',
    );
    yield const SummaryText.note(
      'The results describe individual exercise sessions and are not a clinical '
      'measurement.',
    );
    if (leftOut > 0) {
      yield SummaryText.note(
        leftOut == 1
            ? 'The range of motion leaves out 1 result, because an earlier '
                  'version of Motion Coach measured it differently.'
            : 'The range of motion leaves out ${_number(leftOut)} results, '
                  'because an earlier version of Motion Coach measured them '
                  'differently.',
      );
    }
    if (!summary.listsEntries) {
      if (items.any((item) => !item.isDateKnown)) yield _savedVideos;
      return;
    }
    final found = rangePlots(_resultsByTitle, summary.period);
    if (found == null) return;
    yield const SummaryHeading('Range of motion by session', level: 3);
    yield SummaryText.note(
      [
        'Each mark is one session. Sessions with fewer than 3 measured '
            'repetitions are not shown. Measurements can vary with the camera '
            'position and from day to day, so a difference does not necessarily '
            'reflect a change in ability.',
        if (found.isPartial)
          'The charts show the $mostPlots exercises with the most results.',
      ].join(' '),
    );
    yield found.plots;
  }

  static const SummaryText _savedVideos = SummaryText.note(
    'A result from a saved video is counted on the day when the video was added '
    'to ParkiWell.',
  );

  /// The median of [ranges], such as "45°".
  static SummaryCell _range(List<double> ranges) => switch (medianOf(ranges)) {
    null => const SummaryCell('Not measured', isSoft: true),
    final degrees => SummaryCell('${degrees.round()}°'),
  };

  // Records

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
          ..._momentColumns,
          if (hasNotes) ...const [
            SummaryColumn.fixed('Symptom', 104, place: SummaryPlace.title),
            SummaryColumn.fixed('Severity', 88, place: SummaryPlace.value),
            SummaryColumn('Note', place: SummaryPlace.detail),
          ] else ...const [
            SummaryColumn('Symptom', share: 1.4, place: SummaryPlace.title),
            SummaryColumn('Severity', place: SummaryPlace.value),
          ],
        ],
        rows: [
          for (final (index, entry) in items.indexed)
            ..._rows(
              [
                ..._moment(
                  entry.at,
                  after: index == 0 ? null : items[index - 1].at,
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
              hasNote: hasNotes,
            ),
        ],
      );
    }
  }

  static const List<SummaryColumn> _momentColumns = [
    SummaryColumn.fixed('Date', 78, place: SummaryPlace.detail),
    SummaryColumn.fixed('Time', 62, place: SummaryPlace.detail),
  ];

  /// The cells with the day and the time. What the row before, at [after],
  /// already says is quieter. It stays, because a new page can begin here.
  List<SummaryCell> _moment(DateTime at, {DateTime? after}) => [
    SummaryCell(_day(at), isSoft: after != null && dayOf(after) == dayOf(at)),
    SummaryCell(summary.clock(at), isSoft: at == after),
  ];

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
      'Each cell shows when the dose was taken. An empty cell means that '
      'ParkiWell has neither a scheduled dose nor a record for that time.',
      isAboutCells: true,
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

  /// About how many letters fit above one dose time.
  static const int _nameLength = 10;

  /// Puts the medications side by side where they fit. The columns of one
  /// medication stay together unless it has too many of them. A long name above
  /// few columns, and a long title, make them wider, so that no word breaks.
  List<List<_DoseColumn>> _packed(List<_DoseColumn> columns) {
    final byName = <String, List<_DoseColumn>>{};
    for (final column in columns) {
      (byName[column.name] ??= []).add(column);
    }
    final tables = <({List<_DoseColumn> columns, double used})>[];
    double shareFor(String text) =>
        text
            .split(RegExp(r'\s'))
            .fold(0, (most, word) => max(most, word.length)) /
        _nameLength;
    double shareOf(Iterable<_DoseColumn> columns) =>
        columns.fold(0, (sum, column) => sum + column.share);
    for (final MapEntry(key: name, value: own) in byName.entries) {
      for (final column in own) {
        column.share = max(
          shareFor(name) / own.length,
          shareFor(column.title),
        ).clamp(1.0, 3.0);
      }
      final needed = shareOf(own);
      // An earlier table can still have room for a medication with few doses.
      final place = tables.indexWhere(
        (table) => table.used + needed <= doseColumns,
      );
      if (place >= 0) {
        final (columns: beside, :used) = tables[place];
        tables[place] = (columns: beside..addAll(own), used: used + needed);
        continue;
      }
      for (var i = 0; i < own.length; i += mostDoseColumns) {
        final part = own.skip(i).take(mostDoseColumns).toList();
        tables.add((columns: part, used: shareOf(part)));
      }
    }
    return [for (final table in tables) table.columns];
  }

  SummaryTable _doseTable(List<_DoseColumn> columns) {
    final days = {for (final column in columns) ...column.cells.keys}.toList()
      ..sort();
    return SummaryTable(
      isDense: true,
      columns: [
        const SummaryColumn.fixed(
          'Date',
          doseDateWidth,
          place: SummaryPlace.title,
        ),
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
    String words({required bool isFull}) => [
      for (final dose in doses)
        switch (dose.state) {
          DoseState.taken when isFull && dose.takenAt != null =>
            'Taken at ${_takenText(dose)}',
          DoseState.taken => _takenText(dose),
          DoseState.skipped => 'Skipped',
          DoseState.notRecorded => 'Not recorded',
          // A dose of today whose time has not come.
          DoseState.scheduled => 'Scheduled',
        },
    ].join(', ');
    return SummaryCell(
      words(isFull: false),
      full: words(isFull: true),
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
          ..._momentColumns,
          SummaryColumn('Session', share: 1.4, place: SummaryPlace.title),
          SummaryColumn('Activity', place: SummaryPlace.detail),
        ],
        rows: [
          for (final (index, item) in sessions.indexed)
            ..._rows([
              ..._moment(
                item.at,
                after: index == 0 ? null : sessions[index - 1].at,
              ),
              SummaryCell(item.title),
              SummaryCell(item.kind),
            ]),
        ],
      );
    }
  }

  Iterable<SummaryBlock> _resultRecords(List<SummaryResult> items) sync* {
    yield const SummaryHeading('Motion Coach results');
    for (final (month, results) in _byMonth(items, (item) => item.at)) {
      if (!summary.period.isOneMonth) {
        yield SummaryHeading(_monthName(month), level: 3);
      }
      yield SummaryTable(
        columns: const [
          ..._momentColumns,
          SummaryColumn('Exercise', place: SummaryPlace.title),
          SummaryColumn.fixed('Repetitions', 84, isNumber: true),
          SummaryColumn.fixed('Range of motion', 110, isNumber: true),
        ],
        rows: [
          for (final (index, item) in results.indexed)
            ..._rows([
              ..._moment(
                item.at,
                after: index == 0 ? null : results[index - 1].at,
              ),
              SummaryCell(
                item.isDateKnown ? item.title : '${item.title} (saved video)',
              ),
              SummaryCell(_number(item.repetitions)),
              _range(item.ranges),
            ]),
        ],
      );
    }
    if (items.any((item) => !item.isDateKnown)) {
      yield const SummaryText.note(
        'For a saved video, the date and time show when it was added to '
        'ParkiWell.',
      );
    }
  }

  // Long texts

  /// How much of a cell stands in one row, in letters. A restored record can
  /// hold ten thousand of them, and a row cannot continue on the next page.
  static const int _longestCell = 290;

  /// The same for the last cell of a row with a note, which is wider.
  static const int _longestNote = 700;

  /// About how many letters a line of the narrowest such column has.
  static const int _lineLength = 24;

  /// One row, or several when a cell is too long for one. Each of them begins
  /// with the first cell. The last cell has more room when [hasNote] is true.
  static Iterable<SummaryRow> _rows(
    List<SummaryCell> cells, {
    bool isJoined = false,
    bool hasNote = false,
    String? counts,
  }) sync* {
    final parts = [
      for (final (index, cell) in cells.indexed)
        _parts(
          cell.text,
          hasNote && index == cells.length - 1 ? _longestNote : _longestCell,
        ),
    ];
    final count = parts.fold(1, (most, own) => max(most, own.length));
    yield SummaryRow(
      [
        for (final (index, cell) in cells.indexed)
          parts[index].length == 1
              ? cell
              : SummaryCell(
                  parts[index].first,
                  isStrong: cell.isStrong,
                  isSoft: cell.isSoft,
                ),
      ],
      isJoined: isJoined || count > 1,
      counts: counts,
    );
    for (var row = 1; row < count; row++) {
      yield SummaryRow([
        for (final (index, own) in parts.indexed)
          row < own.length
              ? SummaryCell(own[row])
              : index == 0
              ? SummaryCell('${own.first} (continued)', isSoft: true)
              : const SummaryCell(''),
      ], isJoined: isJoined || row + 1 < count);
    }
  }

  /// [text] in pieces of at most [longest] letters. A new line counts as a full
  /// one, and a wide letter, such as a Chinese one, counts as two.
  static List<String> _parts(String text, int longest) {
    if (text.length < longest ~/ _lineLength) return [text];
    final parts = <String>[];
    var start = 0;
    var space = 0;
    var size = 0;
    var i = 0;
    for (final rune in text.runes) {
      size += rune == 0x0A ? _lineLength : (rune > 0x10FF ? 2 : 1);
      if (size > longest) {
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

  /// "1,466".
  static String _number(int value) => value.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (match) => '${match[1]},',
  );

  /// "Mon, Dec 28".
  static String _day(DateTime at) =>
      '${weekdayNames[at.weekday - 1].substring(0, 3)}, '
      '${logMonthNames[at.month - 1].substring(0, 3)} ${at.day}';

  static String _monthName(DateTime month) =>
      '${logMonthNames[month.month - 1]} ${month.year}';

  /// [items] under what [nameOf] says, the largest group first.
  static Map<String, List<T>> _byCount<T>(
    List<T> items,
    String Function(T) nameOf,
  ) {
    final groups = <String, List<T>>{};
    for (final item in items) {
      (groups[nameOf(item)] ??= []).add(item);
    }
    return Map.fromEntries(
      groups.entries.toList()..sort((a, b) {
        final byCount = b.value.length.compareTo(a.value.length);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      }),
    );
  }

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
