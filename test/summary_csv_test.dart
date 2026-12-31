import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/services/today_plan.dart' show DoseState;
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/summary_csv.dart';

void main() {
  final now = DateTime(2026, 12, 30, 14, 40);

  String cell(String name, String note) => const LineSplitter().convert(
    buildSummaryCsv(
      HealthSummary(
        period: SummaryPeriod.lastDays(14, now),
        createdAt: now,
        is24Hour: false,
        includesNotes: true,
        symptoms: [
          SummarySymptom(
            at: DateTime(2026, 12, 29, 9, 5),
            name: name,
            severity: const StandardSeverity(SeverityLevel.mild),
            note: note,
          ),
        ],
      ),
    ),
  )[1];

  test('a cell never starts a formula', () {
    for (final start in [
      '=',
      '+',
      '-',
      '@',
      '\t=',
      ' =',
      '\uFF1D',
      '\u00A0=',
    ]) {
      expect(cell('Tremor', '${start}SUM(A1)'), contains("'${start}SUM(A1)"));
      expect(cell('${start}SUM(A1)', ''), contains("'${start}SUM(A1)"));
    }
    expect(cell('Tremor', 'better = good'), endsWith(',better = good'));
  });

  test('commas, quotes, and lines stay inside their cell', () {
    expect(
      cell('Tremor', 'left, "worst"\nlater'),
      startsWith(
        'Symptom,2026-12-29,09:05,Tremor,Mild,2,,,,,,,"left, ""worst""',
      ),
    );
  });

  test('one line for each record, with dates that a spreadsheet reads', () {
    final summary = HealthSummary(
      period: SummaryPeriod.lastDays(14, now),
      createdAt: now,
      is24Hour: false,
      symptoms: [
        SummarySymptom(
          at: DateTime(2026, 12, 29, 9, 5),
          name: 'Tremor',
          severity: const OwnWords('worse, than "ever"'),
        ),
        SummarySymptom(
          at: DateTime(2026, 12, 29, 9, 5),
          name: null,
          severity: const NotRated(),
        ),
      ],
      medications: [
        MedicationDoses('Levodopa', details: '25-100 mg')
          ..isRepeated = true
          ..doses.addAll([
            // Taken after midnight.
            SummaryDose(
              DateTime(2026, 12, 28),
              23 * 60,
              DoseState.taken,
              DateTime(2026, 12, 29, 0, 10),
            ),
            SummaryDose(DateTime(2026, 12, 29), 420, DoseState.skipped, null),
            SummaryDose(
              DateTime(2026, 12, 29),
              660,
              DoseState.notRecorded,
              null,
            ),
            // A dose that is still to come is no record.
            SummaryDose(
              DateTime(2026, 12, 30),
              1200,
              DoseState.scheduled,
              null,
            ),
          ]),
      ],
      sessions: [
        (
          at: DateTime(2026, 12, 29, 16),
          title: 'Speak loudly',
          kind: 'Speech video',
        ),
      ],
      results: [
        (
          at: DateTime(2026, 12, 30, 8, 30),
          isDateKnown: false,
          title: 'Arm raises',
          repetitions: 8,
          score: null,
        ),
      ],
    );
    final text = buildSummaryCsv(summary);
    expect(text, startsWith('\uFEFFType,Date,Time,Name,Severity,'));
    expect(text, endsWith('\r\n'));
    expect(text.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(const LineSplitter().convert(text).skip(1), [
      'Dose,2026-12-29,00:10,Levodopa (25-100 mg),,,Taken,2026-12-28,23:00,,,,',
      'Dose,2026-12-29,,Levodopa (25-100 mg),,,Skipped,2026-12-29,07:00,,,,',
      'Symptom,2026-12-29,09:05,Tremor,"worse, than ""ever""",,,,,,,,',
      'Symptom,2026-12-29,09:05,Other notes,Not rated,,,,,,,,',
      'Dose,2026-12-29,,Levodopa (25-100 mg),,,Not recorded,'
          '2026-12-29,11:00,,,,',
      'Practice,2026-12-29,16:00,Speak loudly,,,,,,Speech video,,,',
      'Motion Coach result (video added),2026-12-30,08:30,Arm raises,'
          ',,,,,,8,,',
    ]);
  });
}
