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
