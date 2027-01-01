import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/summary_charts.dart';
import 'package:parkiwell/summary/summary_document.dart';

import 'summary_samples.dart';

void main() {
  final now = DateTime(2026, 12, 30, 14, 40);
  final december = SummaryPeriod(DateTime(2026, 12), DateTime(2026, 12, 30));

  HealthSummary summary({
    SummaryPeriod? period,
    List<SummarySymptom>? symptoms,
    List<MedicationDoses>? medications,
    List<ScheduleLine>? schedules,
    List<SummarySession>? sessions,
    List<SummaryResult>? results,
    bool listsEntries = true,
    bool includesNotes = false,
    String? name,
  }) => HealthSummary(
    period: period ?? december,
    createdAt: now,
    is24Hour: false,
    name: name,
    symptoms: symptoms,
    includesNotes: includesNotes,
    medications: medications,
    schedules: schedules,
    sessions: sessions,
    results: results,
    listsEntries: listsEntries,
  );

  SummarySymptom entry(
    int day,
    SeverityLevel? level, {
    int hour = 9,
    String name = 'Tremor',
    String? note,
  }) => SummarySymptom(
    at: DateTime(2026, 12, day, hour),
    name: name,
    severity: level == null ? const NotRated() : StandardSeverity(level),
    note: note,
  );
  SummaryDose dose(int day, DoseState state) =>
      SummaryDose(DateTime(2026, 12, day), 480, state, null);
  SummaryResult result(
    int day,
    double range, {
    String title = 'Arm raises',
    int measured = 4,
    bool isDateKnown = true,
    String measuring = 'b',
  }) => SummaryResult(
    at: DateTime(2026, 12, day, 16),
    isDateKnown: isDateKnown,
    title: title,
    repetitions: 5,
    score: 88,
    ranges: List.filled(measured, range),
    measuring: measuring,
  );

  List<String> headings(HealthSummary summary) => [
    for (final block in describeSummary(summary))
      if (block is SummaryHeading) block.text,
  ];
  List<String> notes(HealthSummary summary) => [
    for (final block in describeSummary(summary))
      if (block is SummaryText) block.text,
  ];
  List<SummaryFact> figures(HealthSummary summary) => [
    for (final block in describeSummary(summary))
      if (block is SummaryFigures) ...block.rows.expand((row) => row),
  ];
  List<List<String>> rows(SummaryTable table) => [
    for (final row in table.rows) [for (final cell in row.cells) cell.text],
  ];

  /// The first table after the heading [title].
  SummaryTable tableOf(HealthSummary summary, String title) =>
      describeSummary(summary)
          .skipWhile((block) => block is! SummaryHeading || block.text != title)
          .whereType<SummaryTable>()
          .first;

  group('the opening', () {
    test('names the period, the date, and what is included', () {
      final all = summary(
        name: 'Jordan Lee',
        symptoms: [entry(3, SeverityLevel.mild, note: 'Left hand')],
        includesNotes: true,
        medications: [
          MedicationDoses('Levodopa')..doses.add(dose(3, DoseState.taken)),
        ],
      );
      final blocks = describeSummary(all);
      expect((blocks.first as SummaryHeading).text, 'Health summary');
      expect((blocks[1] as SummaryFacts).facts, [
        (label: 'Name', value: 'Jordan Lee'),
        (label: 'Period', value: 'December 1 to December 30, 2026'),
        (label: 'Created', value: 'December 30, 2026'),
        (label: 'Includes', value: 'Symptoms with notes, doses'),
      ]);
    });

    test('says when it has totals only, and when it has no records', () {
      final totals = describeSummary(
        summary(symptoms: [entry(3, SeverityLevel.mild)], listsEntries: false),
      );
      expect((totals[1] as SummaryFacts).facts.last, (
        label: 'Detail',
        value: 'Totals without individual dates and times',
      ));
      expect(
        notes(summary()),
        contains('There are no records in this period.'),
      );
    });
  });

  group('the overview', () {
    final medications = [
      MedicationDoses('Levodopa', details: '')
        ..doses.addAll([
          dose(1, DoseState.taken),
          dose(2, DoseState.taken),
          dose(3, DoseState.skipped),
          dose(4, DoseState.notRecorded),
          dose(5, DoseState.scheduled),
        ]),
    ];

    test('counts doses apart and says what a gap means', () {
      final all = summary(
        symptoms: [
          entry(3, SeverityLevel.mild),
          entry(3, SeverityLevel.severe, hour: 15),
          entry(9, null),
        ],
        medications: medications,
      );
      expect(figures(all), [
        (label: 'Days with symptom entries', value: '2 of 30'),
        (label: 'Doses recorded as taken', value: '2'),
        (label: 'Doses recorded as skipped', value: '1'),
        (label: 'Scheduled doses without a record', value: '1'),
      ]);
      expect(
        notes(all),
        contains(
          'A day without a symptom entry does not necessarily mean there were no '
          'symptoms. A dose without a record may still have been taken.',
        ),
      );
      expect(
        notes(summary(medications: medications)),
        contains('A dose without a record may still have been taken.'),
      );
    });

    test('has no number for doses that nobody can count', () {
      final all = summary(
        medications: [
          ...medications,
          // Its schedule went with it.
          MedicationDoses('Sinemet', details: null)
            ..doses.add(dose(9, DoseState.taken)),
        ],
      );
      expect(
        [for (final figure in figures(all)) figure.label],
        ['Doses recorded as taken', 'Doses recorded as skipped'],
      );
      expect(notes(all).join(), isNot(contains('may still have been taken')));
      expect(headings(all), contains('Recorded doses by week'));
      expect(
        notes(all),
        contains(
          'Doses without a record are not shown, because ParkiWell does not '
          'have every schedule for this period.',
        ),
      );
    });

    test('says nothing that a single section says as well', () {
      expect(
        headings(summary(results: [result(3, 70)])),
        isNot(contains('Overview')),
      );
      expect(
        headings(summary(symptoms: [entry(3, null)])),
        contains('Overview'),
      );
    });

    test('never calls a dose missed and gives no share of taken doses', () {
      final all = Samples(now, days: 90).summary(december);
      final words = [
        for (final block in describeSummary(all))
          switch (block) {
            SummaryHeading(:final text) || SummaryText(:final text) => text,
            SummaryFigures(:final rows) => '$rows',
            SummaryFacts(:final facts) => '$facts',
            SummaryTable(:final columns) => [
              for (final column in columns) column.label,
              ...rows(block).expand((row) => row),
            ].join('\n'),
            SummaryBars(:final series) => '$series',
            SummaryPlots(:final plots) => [
              for (final plot in plots) plot.description,
            ].join('\n'),
          },
      ].join('\n');
      expect(words, isNot(contains('%')));
      expect(words, isNot(contains('score')));
      expect(words, isNot(matches(RegExp('improv|worsen|adheren'))));
      expect(
        words.replaceAll('It does not mean that the dose was missed.', ''),
        isNot(contains('missed')),
      );
      // The same rules as for every text of the app.
      expect(words, isNot(matches(RegExp('[\u00B7\u2013\u2014;!]'))));
    });
  });

  group('symptoms', () {
    test('have a column for each severity, and two more when needed', () {
      final entries = [
        entry(1, SeverityLevel.mild),
        entry(2, SeverityLevel.mild),
        entry(3, SeverityLevel.verySevere),
        entry(4, SeverityLevel.moderate, name: 'Sleep'),
      ];
      final table = tableOf(summary(symptoms: entries), 'Symptoms');
      expect(
        [for (final column in table.columns) column.label],
        [
          'Symptom',
          'Entries',
          'Days',
          for (final level in SeverityLevel.values) 'Severity, ${level.label}',
        ],
      );
      expect(rows(table), [
        ['Tremor', '3', '3', '0', '2', '0', '0', '1'],
        ['Sleep', '1', '1', '0', '0', '1', '0', '0'],
      ]);
      expect(
        table.rows.first.counts!.replaceAll('\u00A0', ' '),
        '2 mild, 1 very severe',
      );

      final more = tableOf(
        summary(
          symptoms: [
            ...entries,
            entry(5, null),
            SummarySymptom(
              at: DateTime(2026, 12, 6),
              name: 'Sleep',
              severity: const OwnWords('awful'),
            ),
          ],
        ),
        'Symptoms',
      );
      expect(
        [for (final column in more.columns.skip(8)) column.title],
        ['Own words', 'Not rated'],
      );
      expect(rows(more).first.last, '1');
    });

    test('have one mark for each rated entry and none for other days', () {
      final all = summary(
        symptoms: [
          entry(2, SeverityLevel.mild),
          entry(2, SeverityLevel.mild, hour: 15),
          entry(9, SeverityLevel.verySevere),
          entry(12, null),
          entry(30, SeverityLevel.veryMild),
        ],
      );
      final plots = describeSummary(all).whereType<SummaryPlots>().single;
      expect(plots.days, 30);
      expect(plots.plots.single.levels, [
        for (final level in SeverityLevel.values) level.label,
      ]);
      expect(plots.plots.single.marks, [
        (day: 1, level: 0.25, index: 0, count: 2),
        (day: 1, level: 0.25, index: 1, count: 2),
        (day: 8, level: 1.0, index: 0, count: 1),
        (day: 29, level: 0.0, index: 0, count: 1),
      ]);
      expect(
        plots.plots.single.description,
        'Chart of 4 entries for Tremor from December 2 to December 30, very '
        'mild to very severe. The symptom entries below list each of them.',
      );
      // An entry without a rating has no mark, so the words must not call its
      // day a day without an entry.
      expect(
        notes(all),
        contains(
          'Each mark represents one rated entry. Days without a mark have no rated '
          'entry '
          'for that symptom.',
        ),
      );
    });

    test('have no plot with too few days, and none in totals', () {
      final few = [
        entry(2, SeverityLevel.mild),
        entry(2, SeverityLevel.severe, hour: 15),
        entry(9, SeverityLevel.mild),
      ];
      expect(severityPlots(few, december), isNull);
      final enough = [...few, entry(12, SeverityLevel.mild)];
      expect(severityPlots(enough, december), isNotNull);
      expect(
        describeSummary(
          summary(symptoms: enough, listsEntries: false),
        ).whereType<SummaryPlots>(),
        isEmpty,
      );
    });

    test('show the three most recorded ones and say so', () {
      final found = severityPlots([
        for (final (index, name) in [
          'Tremor',
          'Sleep',
          'Balance',
          'Stiffness',
        ].indexed)
          for (var day = 1; day <= 8 - index; day++)
            entry(day, SeverityLevel.mild, name: name),
      ], december)!;
      expect(
        [for (final plot in found.plots.plots) plot.title],
        ['Tremor', 'Sleep', 'Balance'],
      );
      expect(found.isPartial, isTrue);
    });
  });

  test('the months of a symptom include the ones without an entry', () {
    final year = SummaryPeriod.lastMonths(12, now);
    final entries = [
      // The only day of December 2025 in this period.
      SummarySymptom(
        at: DateTime(2025, 12, 31, 9),
        name: 'Tremor',
        severity: const StandardSeverity(SeverityLevel.mild),
      ),
      entry(3, SeverityLevel.severe),
    ];
    for (final listsEntries in [true, false]) {
      final table = tableOf(
        summary(period: year, symptoms: entries, listsEntries: listsEntries),
        'Most recorded symptoms by month',
      );
      expect(table.title, 'Tremor');
      expect(table.rows, hasLength(12));
      expect(rows(table).first.take(3), ['Dec 31 to Jan 31, 2026', '1', '1']);
      expect(rows(table)[1].take(3), ['February 2026', '0', '0']);
      expect(table.rows[1].counts, 'No entries');
      expect(rows(table).last.take(3), ['Dec 1 to 30, 2026', '1', '1']);
    }
  });

  test('the dates below a plot keep an even distance', () {
    final plots = severityPlots([
      for (var day = 1; day <= 5; day++) entry(day, SeverityLevel.mild),
    ], december)!.plots;
    List<String> shown(double width) {
      final placed = plots.placeDates(
        left: 50,
        right: 50 + width,
        widthOf: (label) => 28,
        gap: 8,
      );
      for (var i = 0; i < placed.length; i++) {
        expect(placed[i].start, inInclusiveRange(50, 50 + width - 28));
        if (i > 0) {
          expect(placed[i].start, greaterThan(placed[i - 1].start + 28));
        }
      }
      return [for (final date in placed) date.label];
    }

    expect(shown(400), ['Dec 1', 'Dec 8', 'Dec 15', 'Dec 22', 'Dec 29']);
    expect(shown(150), ['Dec 1', 'Dec 15', 'Dec 29']);
    expect(shown(80), ['Dec 1', 'Dec 22']);
    expect(shown(40), ['Dec 1']);
  });

  group('weeks', () {
    test('run from Monday to Sunday inside the period', () {
      expect(
        [for (final span in spansOf(december)) (span.from.day, span.to.day)],
        [(1, 6), (7, 13), (14, 20), (21, 27), (28, 30)],
      );
      final year = SummaryPeriod.lastMonths(12, now);
      final months = spansOf(year);
      expect(months, hasLength(12));
      // The period begins on the last day of a month, and no single day stands
      // alone.
      expect(months.first.days, 32);
      for (final spans in [months, spansOf(december)]) {
        for (var i = 1; i < spans.length; i++) {
          expect(spans[i].from, spans[i - 1].end);
        }
      }
    });

    test('keep taken, skipped, and unrecorded doses apart', () {
      final bars = doseBars([
        MedicationDoses('Levodopa', details: '')
          ..doses.addAll([
            for (var day = 1; day <= 8; day++) dose(day, DoseState.taken),
            dose(9, DoseState.skipped),
            dose(10, DoseState.notRecorded),
            dose(30, DoseState.scheduled),
          ]),
      ], december)!;
      expect(
        [for (final item in bars.series) (item.label, item.fill)],
        [
          ('Taken', SummaryFill.solid),
          ('Skipped', SummaryFill.striped),
          ('Not recorded', SummaryFill.empty),
        ],
      );
      expect(
        [for (final row in bars.rows) (row.label, '${row.values}')],
        [
          ('Dec 1 to 6', '[6, 0, 0]'),
          ('Dec 7 to 13', '[2, 1, 1]'),
          ('Dec 14 to 20', '[0, 0, 0]'),
          ('Dec 21 to 27', '[0, 0, 0]'),
          // A dose that is still to come says nothing about a record.
          ('Dec 28 to 30', '[0, 0, 0]'),
        ],
      );
      expect(bars.most, 6);
    });

    test('have names that also hold over a change of the month', () {
      List<String> labels(SummaryPeriod period) => [
        for (final row in sessionBars([
          for (final day in [period.from, period.to, period.to])
            (at: day, title: 'Walk', kind: 'Other physical activity'),
        ], period)!.rows)
          row.label,
      ];
      expect(
        labels(SummaryPeriod(DateTime(2026, 11, 28), DateTime(2026, 12, 8))),
        ['Nov 28 to 29', 'Nov 30 to Dec 6', 'Dec 7 to 8'],
      );
      final months = labels(SummaryPeriod.lastMonths(12, now));
      expect(months.first, 'Dec 31 to Jan 31, 2026');
      expect(months[1], 'February 2026');
      expect(months.last, 'Dec 1 to 30, 2026');
    });

    test('never show the count of a single day', () {
      for (var length = 2; length < 400; length++) {
        for (var start = 1; start <= 7; start++) {
          final from = DateTime(2026, 2, start);
          final spans = spansOf(
            SummaryPeriod(from, DateTime(2026, 2, start + length - 1)),
          );
          expect(spans.every((span) => span.days > 1), isTrue);
          expect(spans.fold(0, (sum, span) => sum + span.days), length);
        }
      }
    });

    test('are left out for a few sessions and for a single week', () {
      SummarySession session(int day) => (
        at: DateTime(2026, 12, day),
        title: 'Walk',
        kind: 'Other physical activity',
      );
      expect(sessionBars([session(1), session(9)], december), isNull);
      expect(
        sessionBars([session(8), session(9), session(10)], december),
        isNull,
      );
    });
  });

  group('Motion Coach', () {
    test('has the median range and no match score', () {
      final all = summary(
        results: [
          result(2, 60, measured: 3),
          result(5, 70, measured: 4),
          result(9, 82, title: 'Sit to stand', measured: 0),
        ],
      );
      expect(rows(tableOf(all, 'Motion Coach')), [
        ['Arm raises', '2', '10', '70°'],
        ['Sit to stand', '1', '5', 'Not measured'],
      ]);
      final records = tableOf(all, 'Motion Coach results');
      expect(
        [for (final column in records.columns) column.title],
        ['Date', 'Time', 'Exercise', 'Repetitions', 'Range of motion'],
      );
      expect(rows(records).first.last, '60°');
    });

    test('compares only sessions that were measured alike', () {
      final results = [
        result(1, 20, measuring: 'a'),
        result(2, 60),
        result(5, 70),
        result(8, 64, isDateKnown: false),
        result(9, 75, measured: 2),
        result(12, 80),
      ];
      final plots = describeSummary(
        summary(results: results),
      ).whereType<SummaryPlots>().single;
      expect(
        [for (final mark in plots.plots.single.marks) mark.day],
        [1, 4, 11],
      );
      expect(plots.plots.single.levels, ['0°', '20°', '40°', '60°', '80°']);
      expect(plots.plots.single.marks.last.level, 1);
      expect(
        notes(summary(results: results)),
        contains(
          'One session was excluded from the range-of-motion results because it '
          'used an earlier measurement method.',
        ),
      );
      // Two sessions say nothing about a course.
      expect(
        describeSummary(
          summary(results: results.take(3).toList()),
        ).whereType<SummaryPlots>(),
        isEmpty,
      );
    });

    test('says when the date is the one of a saved video', () {
      const added = 'when the video was added to ParkiWell.';
      expect(
        notes(
          summary(results: [result(2, 60, isDateKnown: false)]),
        ).where((text) => text.endsWith(added)),
        hasLength(1),
      );
      expect(
        notes(
          summary(results: [result(2, 60)]),
        ).where((text) => text.endsWith(added)),
        isEmpty,
      );
    });
  });

  test('a listed medication without a recorded dose is explained', () {
    ScheduleLine line(String name) =>
        (name: name, details: '', schedules: ['Every day']);
    const note =
        'Medications without a recorded dose in this period are not included in '
        'these totals.';
    final medications = [
      MedicationDoses('Levodopa', details: '')
        ..doses.add(dose(3, DoseState.taken)),
    ];
    expect(
      notes(
        summary(
          medications: medications,
          schedules: [line('levodopa'), line('Rasagiline')],
        ),
      ),
      contains(note),
    );
    expect(
      notes(summary(medications: medications, schedules: [line('Levodopa')])),
      isNot(contains(note)),
    );
    // Without any details, the list has no column for them.
    expect(
      tableOf(
        summary(schedules: [line('Levodopa')]),
        'Medications',
      ).columns.map((column) => column.title),
      ['Medication', 'Schedule'],
    );
  });

  test('a repeated day is quiet and stays, because a page can begin there', () {
    final table = tableOf(
      summary(
        symptoms: [
          entry(3, SeverityLevel.mild),
          entry(3, SeverityLevel.mild, name: 'Sleep'),
          entry(3, SeverityLevel.mild, hour: 15),
          entry(4, SeverityLevel.mild),
        ],
      ),
      'Symptom entries',
    );
    expect(
      [
        for (final row in table.rows)
          (row.cells[0].text, row.cells[0].isSoft, row.cells[1].isSoft),
      ],
      [
        ('Thu, Dec 3', false, false),
        ('Thu, Dec 3', true, true),
        ('Thu, Dec 3', true, false),
        ('Fri, Dec 4', false, false),
      ],
    );
  });
}
