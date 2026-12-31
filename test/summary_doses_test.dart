import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/summary/health_summary.dart';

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
      [for (final item in items) (item.label, item.hasSchedule)],
      [
        ('Levodopa (25-100 mg)', true),
        ('Levodopa (deleted from ParkiWell)', false),
      ],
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

  test('a renamed medication keeps the name of each record', () {
    expect(
      counts(
        read(
          [row('Levodopa XR', '', '07:00')],
          [
            event('m0', 'Levodopa', DateTime(2026, 12, 20, 7)),
            event('m0', 'Levodopa XR', DateTime(2026, 12, 22, 7)),
          ],
        ),
      ),
      [('Levodopa', 1, 0, 1), ('Levodopa XR', 1, 0, 1)],
    );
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
