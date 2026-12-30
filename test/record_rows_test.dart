import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/record_rows.dart';

void main() {
  test('a medication without set times is stored with three cells', () {
    final row = MedicationRow.of(
      name: 'Levodopa',
      details: '1 tablet',
      days: 'Everyday',
      times: '',
    );
    expect(row, ['Levodopa', '1 tablet', 'Everyday']);
    expect(row.times, isEmpty);
  });

  test('a row keeps its values through the stored form', () {
    const record = {
      'id': 'm1',
      'name': 'Levodopa',
      'details': '1 tablet',
      'days': 'Everyday',
      'times': '08:00,13:30',
    };
    final row = MedicationRow.fromRecord(record);
    expect(row, ['Levodopa', '1 tablet', 'Everyday', '08:00,13:30']);
    expect(row.toRecord('m1'), record);

    const entry = {
      'id': 's1',
      'time': '08:00, 1 March 2026',
      'symptom': 'Tremor',
      'severity': 'Mild',
    };
    expect(SymptomRow.fromRecord(entry).toRecord('s1'), entry);
  });

  test('the dates of a schedule keep their values and fixed places', () {
    final record = {
      'id': 'm1',
      'name': 'Levodopa',
      'details': '',
      'days': 'Everyday',
      'times': '',
      'starts_at': '2026-12-01T07:00:00.000',
      'earlier': [
        {
          'until': '2026-12-20T00:00:00.000',
          'days': 'Every Monday',
          'times': '08:00,13:30',
        },
      ],
      'ends_at': '2026-12-29T12:00:00.000',
    };
    final row = MedicationRow.fromRecord(record);
    expect(row, hasLength(7));
    expect(row.startsAt, DateTime(2026, 12, 1, 7));
    expect(row.earlier.single.times, '08:00,13:30');
    expect(row.isStoppedAt(DateTime(2026, 12, 29, 12)), isTrue);
    expect(row.toRecord('m1'), record);

    // Only the dates that have a value are stored.
    final started = MedicationRow.fromRecord({
      ...record,
      'earlier': null,
      'ends_at': null,
    });
    expect(started, hasLength(5));
    expect(started.toPayload().keys, [
      'name',
      'details',
      'days',
      'times',
      'starts_at',
    ]);
  });

  test('dates that cannot be read are left out', () {
    final row = MedicationRow.fromRecord(const {
      'name': 'Levodopa',
      'days': 'Everyday',
      'starts_at': 'soon',
      'earlier': [
        {'until': null, 'days': 'Everyday', 'times': '08:00'},
        'damaged',
      ],
      'ends_at': 3,
    });
    expect(row, ['Levodopa', '', 'Everyday']);
    expect(row.isStoppedAt(DateTime(2030)), isFalse);
  });

  test('a field that an earlier version did not store reads as empty', () {
    const short = MedicationRow(['Levodopa']);
    expect((short.details, short.days, short.times), ('', '', ''));
    expect(SymptomRow.fromRecord(const {'time': '08:00'}), ['08:00', '', '']);
  });

  test('a row is the stored list and not a copy of it', () {
    final stored = ['08:00, 1 March 2026', 'Tremor', 'Mild'];
    final row = SymptomRow(stored);
    stored[2] = 'Severe';
    expect(row.severity, 'Severe');
  });
}
