import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/summary_csv.dart';
import 'package:parkiwell/summary/summary_document.dart';

void main() {
  final now = DateTime(2026, 12, 23, 12);
  final period = SummaryPeriod.lastDays(7, now);
  MedicationRow row(String name, String details, String times) =>
      MedicationRow.of(
        name: name,
        details: details,
        days: 'Everyday',
        times: times,
        startsAt: DateTime(2026, 12, 20),
      );
  Map<String, dynamic> event(
    String id,
    String name,
    DateTime slot, {
    String status = 'taken',
    DateTime? taken,
  }) => {
    'id': '$id$slot',
    'schedule_id': id,
    'medication_name': name,
    'scheduled_at': slot.toUtc().toIso8601String(),
    'taken_at': (taken ?? slot).toUtc().toIso8601String(),
    'status': status,
  };
  List<MedicationDoses> read(
    List<MedicationRow> rows,
    List<Map<String, dynamic>> events,
  ) => readDoses(
    schedule: rows,
    scheduleIds: [for (final (index, _) in rows.indexed) 'm$index'],
    log: DoseLog.read(events),
    period: period,
    now: now,
  );
  List<(String, int, int, int)> counts(List<MedicationDoses> items) => [
    for (final item in items)
      (
        item.label,
        item.count(DoseState.taken),
        item.count(DoseState.skipped),
        item.count(DoseState.notRecorded),
      ),
  ];

  test('two strengths of one medication stay apart', () {
    expect(
      counts(
        read(
          [
            row('Carbidopa-Levodopa', '25-100 mg', '07:00'),
            row('Carbidopa-Levodopa', 'ER 50-200 mg', '22:00'),
          ],
          [
            event('m0', 'Carbidopa-Levodopa', DateTime(2026, 12, 22, 7)),
            event('m1', 'Carbidopa-Levodopa', DateTime(2026, 12, 22, 22)),
          ],
        ),
      ),
      [
        ('Carbidopa-Levodopa (25-100 mg)', 1, 0, 3),
        ('Carbidopa-Levodopa (ER 50-200 mg)', 1, 0, 2),
      ],
    );
  });

  test('a deleted medication says that its schedule is gone', () {
    final items = read(
      [row('Levodopa', '25-100 mg', '07:00')],
      [
        event('m0', 'Levodopa', DateTime(2026, 12, 22, 7)),
        event('gone', 'Levodopa', DateTime(2026, 12, 18, 7)),
      ],
    );
    expect(
      [for (final item in items) (item.label, item.isDeleted)],
      [
        ('Levodopa (25-100 mg)', false),
        ('Levodopa (deleted from ParkiWell)', true),
      ],
    );
  });

  test('the strength stands with the name', () {
    String labelOf(String name, String details) => read(
      [row(name, details, '07:00')],
      [event('m0', name, DateTime(2026, 12, 22, 7))],
    ).single.label;
    for (final (details, strength) in [
      ('25-100 mg', '25-100 mg'),
      ('25-100 mg, 1 tablet', '25-100 mg'),
      ('ER 50-200 mg at night', 'ER 50-200 mg'),
      ('50-200 mg ER at night', '50-200 mg ER'),
      ('12.5-50 mg', '12.5-50 mg'),
      ('100-25 mg', '100-25 mg'),
      ('25 mg/100 mg one tablet', '25 mg/100 mg'),
      ('25 mg/50 mg', '25 mg/50 mg'),
      ('25/100', '25/100'),
      ('25-100', '25-100'),
      ('25/100, 2 tablets', '25/100'),
      ('50/200/200 (one tablet)', '50/200/200'),
      ('0.5mg with breakfast', '0.5mg'),
      ('10 mg/24 h patch', '10 mg/24 h'),
      ('1,000 IU', '1,000 IU'),
      ('12.5 \u00B5g\nwith water', '12.5 \u00B5g'),
    ]) {
      expect(labelOf('Levodopa', details), 'Levodopa ($strength)');
    }
    // An amount, an instruction, a range, and a choice are no strength. Neither
    // is one that nobody can be sure of.
    for (final details in [
      '',
      '1 tablet with food',
      '1/2 tablet',
      '1 glass of water',
      '5 ml',
      '1 tablet, 25-100',
      '1-2 tablets',
      '2 x 50 mg',
      'Madopar 125, 1 capsule',
      'no more than 4000 mg a day',
      'every 4-6 hours',
      '30-60 minutes before meals',
      '30-45 min before eating',
      '10-12 hours apart',
      '10-12',
      '12/31',
      '12/15/2026',
      '10/12/2026, with food',
      '25/100 tablets',
      '5-10 mg as needed',
      '1,5-3 mg',
      '500-1,000 mg',
      '50 mg or 100 mg',
      '50 or 100 mg',
      '25-100 mg or 50-200 mg',
      '25/100 mg and 50/200 mg at night',
      '25 mg/100 mg or 50 mg/200 mg',
      '25-100 mg or 50-200',
      '100 mg in the morning, 200 mg at night',
      '5 mg/kg',
    ]) {
      expect(labelOf('Levodopa', details), 'Levodopa', reason: details);
    }
    expect(labelOf('Sinemet 25/100', '25/100'), 'Sinemet 25/100');
  });

  test('the report says that the strength is the present one', () {
    String wordsOf(List<MedicationDoses> items) => [
      for (final block in describeSummary(
        HealthSummary(
          period: period,
          createdAt: now,
          is24Hour: false,
          medications: items,
        ),
      ))
        if (block is SummaryText) block.text,
    ].join('\n');
    const sentence =
        'The strength beside a name is the current one in ParkiWell.';
    final events = [event('m0', 'Levodopa', DateTime(2026, 12, 22, 7))];
    expect(
      wordsOf(read([row('Levodopa', '100 mg', '07:00')], events)),
      contains(sentence),
    );
    expect(
      wordsOf(read([row('Levodopa', 'with food', '07:00')], events)),
      isNot(contains('strength')),
    );
  });

  test('a medication without a recorded dose is left out', () {
    expect(read([row('Rasagiline', '', '08:00')], const []), isEmpty);
  });

  test('a skipped dose, a dose without a record, and one of later today', () {
    final item = read(
      [row('Levodopa', '', '07:00,19:00')],
      [event('m0', 'Levodopa', DateTime(2026, 12, 21, 7), status: 'skipped')],
    ).single;
    expect(item.count(DoseState.skipped), 1);
    expect(item.count(DoseState.taken), 0);
    // December 20 to 22 with two doses each, and this morning, less one.
    expect(item.count(DoseState.notRecorded), 6);
    expect(item.count(DoseState.scheduled), 1);
  });

  test('a renamed medication is one, with its earlier names', () {
    final renamed = read(
      [row('Levodopa XR', '50 mg', '07:00')],
      [
        event('m0', 'Levodopa', DateTime(2026, 12, 20, 7)),
        event('m0', 'levodopa xr', DateTime(2026, 12, 22, 7)),
      ],
    );
    expect(counts(renamed), [
      ('Levodopa XR (50 mg, earlier name: Levodopa)', 2, 0, 2),
    ]);
    expect(renamed.single.shortLabel, 'Levodopa XR');

    // The records are all that is left of a deleted one.
    expect(
      [
        for (final item in read(
          [row('Levodopa', '50 mg', '07:00')],
          [
            event('m0', 'Levodopa', DateTime(2026, 12, 22, 7)),
            event('gone', 'Sinemet', DateTime(2026, 12, 18, 7)),
            event('gone', 'Madopar', DateTime(2026, 12, 19, 7)),
            event('gone', 'Levodopa', DateTime(2026, 12, 20, 7)),
          ],
        ))
          item.label,
      ],
      [
        'Levodopa (50 mg)',
        'Levodopa (deleted from ParkiWell, earlier names: Sinemet, Madopar)',
      ],
    );
  });

  group('a medication of a version that stored no dates', () {
    List<MedicationDoses> withoutDates(List<Map<String, dynamic>> events) =>
        read([
          MedicationRow.of(
            name: 'Levodopa',
            details: '',
            days: 'Everyday',
            times: '08:00,20:00',
          ),
        ], events);
    HealthSummary summary(List<MedicationDoses> items) => HealthSummary(
      period: period,
      createdAt: now,
      is24Hour: false,
      medications: items,
    );
    String wordsOf(HealthSummary summary) => [
      for (final block in describeSummary(summary))
        if (block is SummaryText) block.text,
    ].join('\n');
    List<String> lastRow(HealthSummary summary) => [
      for (final cell in describeSummary(
        summary,
      ).whereType<SummaryTable>().first.rows.single.cells)
        cell.text,
    ];

    test('has no number for the doses that nobody knows of', () {
      // The person records the morning dose and never the evening one.
      final all = summary(
        withoutDates([
          for (var day = 1; day <= 23; day++)
            event('m0', 'Levodopa', DateTime(2026, 12, day, 8)),
        ]),
      );
      expect(lastRow(all), ['Levodopa', '7', '0', 'Unknown']);
      expect(
        wordsOf(all),
        allOf(
          contains(
            '"Unknown" means that ParkiWell does not have the medication\'s '
            'full schedule for this period.',
          ),
          contains(
            'An empty cell means that ParkiWell has no record for that time and '
            'does not know of a scheduled dose.',
          ),
          isNot(contains("Days before a medication's schedule")),
        ),
      );
      final csv = buildSummaryCsv(all).split('\r\n');
      expect(
        csv[1],
        'Medication,,,Levodopa,,,Unknown,,,,,,ParkiWell does not have this '
        "medication's full schedule for this period. Some doses without a "
        'record may be missing from this file.',
      );
      expect(csv.where((line) => line.startsWith('Dose,')), hasLength(7));
    });

    test('has an empty cell where nobody knows of a dose', () {
      // The evening dose of the days before its first record is unknown.
      final all = summary(
        withoutDates([
          for (var day = 17; day <= 23; day++)
            event('m0', 'Levodopa', DateTime(2026, 12, day, 8)),
          for (final day in [21, 22])
            event('m0', 'Levodopa', DateTime(2026, 12, day, 20)),
        ]),
      );
      expect(lastRow(all).last, 'Unknown');
      expect(
        [
          for (final row in describeSummary(
            all,
          ).whereType<SummaryTable>().last.rows)
            row.cells.last.text.replaceAll('\u00A0', ' '),
        ],
        ['', '', '', '', '8:00 PM', '8:00 PM', 'Scheduled'],
      );
      expect(wordsOf(all), isNot(contains('no dose scheduled')));
    });

    test('has one when its records prove the schedule', () {
      final all = summary(
        withoutDates([
          for (var day = 1; day <= 15; day++)
            for (final hour in [8, 20])
              event('m0', 'Levodopa', DateTime(2026, 12, day, hour)),
          event('m0', 'Levodopa', DateTime(2026, 12, 18, 8)),
        ]),
      );
      // Two doses on each of six days and this morning, less the one recorded.
      expect(lastRow(all), ['Levodopa', '1', '0', '12']);
      expect(wordsOf(all), isNot(contains('Unknown')));
      expect(buildSummaryCsv(all), isNot(contains('Unknown')));
    });
  });

  test('a dose for any time of today is still to come', () {
    final item = read(
      [row('Levodopa', '', '')],
      [event('m0', 'Levodopa', DateTime(2026, 12, 20, 8, 0, 1))],
    ).single;
    expect(item.count(DoseState.notRecorded), 2);
    expect(item.count(DoseState.scheduled), 1);
  });

  group('without a scheduled dose', () {
    final since = DateTime(2026, 12);
    MedicationRow taken(
      String days, {
      String times = '',
      List<EarlierSchedule> earlier = const [],
    }) => MedicationRow.of(
      name: 'Acetaminophen',
      details: '500 mg',
      days: days,
      times: times,
      startsAt: since,
      earlier: earlier,
    );
    // A dose without a scheduled time has a part of a second.
    Map<String, dynamic> dose(int day, {String id = 'm0'}) =>
        event(id, 'Acetaminophen', DateTime(2026, 12, day, 14, 0, 0, 1));

    HealthSummary summary(
      List<MedicationRow> rows,
      List<Map<String, dynamic>> events,
    ) => HealthSummary(
      period: period,
      createdAt: now,
      is24Hour: false,
      medications: read(rows, events),
    );
    List<SummaryTable> tables(HealthSummary summary) =>
        describeSummary(summary).whereType<SummaryTable>().toList();
    List<String> firstRow(HealthSummary summary) => [
      for (final cell in tables(summary).first.rows.first.cells) cell.text,
    ];
    List<String> columns(HealthSummary summary) => [
      for (final column in tables(summary)[1].columns)
        column.title.replaceAll('\u00A0', ' '),
    ];
    String words(HealthSummary summary) => [
      for (final block in describeSummary(summary))
        if (block is SummaryText) block.text,
    ].join('\n');
    const explanation =
        '"As needed" means that the medication has no scheduled doses.';

    test('a medication for when it is needed says so', () {
      final asNeeded = summary(
        [taken(MedicationRow.asNeeded)],
        [dose(18), dose(21), dose(21)],
      );
      expect(firstRow(asNeeded), [
        'Acetaminophen (500 mg)',
        '2',
        '0',
        'As needed',
      ]);
      expect(words(asNeeded), contains(explanation));
      expect(columns(asNeeded), ['Date', 'As needed']);
      // The spreadsheet names no date for which it was scheduled.
      expect(
        buildSummaryCsv(asNeeded),
        contains('Dose,2026-12-18,14:00,Acetaminophen (500 mg),,,Taken,,,,,,'),
      );
    });

    test('a change to as needed keeps the count of the days before it', () {
      final changed = summary(
        [
          taken(
            MedicationRow.asNeeded,
            earlier: [
              (until: DateTime(2026, 12, 20), days: 'Everyday', times: '08:00'),
            ],
          ),
        ],
        [event('m0', 'Acetaminophen', DateTime(2026, 12, 18, 8)), dose(21)],
      );
      // December 17 and 19 have no record.
      expect(firstRow(changed), ['Acetaminophen (500 mg)', '2', '0', '2']);
      expect(words(changed), isNot(contains(explanation)));
      expect(columns(changed), ['Date', '8:00 AM', 'As needed']);
    });

    test('days in words that name no weekday are no schedule', () {
      final inWords = summary([taken('when my hands are stiff')], [dose(18)]);
      expect(firstRow(inWords), [
        'Acetaminophen (500 mg)',
        '1',
        '0',
        'None scheduled',
      ]);
      expect(columns(inWords), ['Date', 'No set time']);
    });

    test('a zero stands for scheduled doses that all have a record', () {
      final anyTime = summary(
        [taken('Every Friday')],
        // December 18 is the only Friday of the period.
        [dose(18)],
      );
      expect(firstRow(anyTime), ['Acetaminophen (500 mg)', '1', '0', '0']);
      expect(columns(anyTime), ['Date', 'No set time']);
    });

    test('a dose beside the scheduled ones has its own column', () {
      final beside = summary(
        [taken('Everyday', times: '08:00')],
        [event('m0', 'Acetaminophen', DateTime(2026, 12, 18, 8)), dose(18)],
      );
      expect(columns(beside), ['Date', '8:00 AM', 'Unscheduled']);
      expect(
        buildSummaryCsv(beside),
        contains('Dose,2026-12-18,14:00,Acetaminophen (500 mg),,,Taken,,,,,,'),
      );
    });

    test('nobody knows it for a deleted medication', () {
      final deleted = summary(const [], [dose(18, id: 'gone')]);
      expect(firstRow(deleted), ['Acetaminophen', '1', '0', 'Unknown']);
      expect(words(deleted), contains('"Unknown" means'));
    });
  });

  test('periods have the length that they name', () {
    expect(SummaryPeriod.lastDays(14, now).days, 14);
    expect(SummaryPeriod.lastDays(30, now).days, 30);
    for (var i = 0; i < 1500; i++) {
      final day = DateTime(2026, 1, 1 + i);
      expect(SummaryPeriod.lastMonths(3, day).days, inInclusiveRange(89, 92));
      expect(
        SummaryPeriod.lastMonths(12, day).days,
        inInclusiveRange(365, 366),
      );
    }
    expect(
      SummaryPeriod(DateTime(2025, 12, 31), DateTime(2026, 1, 2)).label,
      'December 31, 2025 to January 2, 2026',
    );
  });
}
