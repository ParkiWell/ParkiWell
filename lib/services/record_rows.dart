/// Names for the positions in the stored rows of symptoms and medications.
///
/// The app keeps these records as lists of text. The types here wrap such a
/// list without a copy, so that code asks for a field by its name. Rows from
/// earlier versions can be shorter, and a field they lack reads as empty.
library;

/// One symptom entry: `[time, symptom, severity]`.
extension type const SymptomRow(List<String> _row) implements List<String> {
  SymptomRow.of({
    required String time,
    required String symptom,
    required String severity,
  }) : _row = <String>[time, symptom, severity];

  /// Reads the form of the cache, the queue, and a backup file.
  SymptomRow.fromRecord(Map<dynamic, dynamic> record)
    : _row = <String>[
        for (final field in const ['time', 'symptom', 'severity'])
          record[field]?.toString() ?? '',
      ];

  /// The date and time as the app writes it. See `parseLogTimestamp`.
  String get time => _cell(_row, 0);

  /// The symptom, with the note of the person after it.
  String get symptom => _cell(_row, 1);
  String get severity => _cell(_row, 2);

  Map<String, dynamic> toRecord(String id) => <String, dynamic>{
    'id': id,
    'time': time,
    'symptom': symptom,
    'severity': severity,
  };
}

/// One medication: `[name, details, days]`, and the dose times when it has any.
extension type const MedicationRow(List<String> _row) implements List<String> {
  MedicationRow.of({
    required String name,
    required String details,
    required String days,
    required String times,
  }) : _row = <String>[name, details, days, if (times.isNotEmpty) times];

  /// Reads the form of the cache, the queue, and a backup file.
  factory MedicationRow.fromRecord(Map<dynamic, dynamic> record) {
    String field(String name) => record[name]?.toString() ?? '';
    return MedicationRow.of(
      name: field('name'),
      details: field('details'),
      days: field('days'),
      times: field('times'),
    );
  }

  String get name => _cell(_row, 0);
  String get details => _cell(_row, 1);

  /// The days in words, such as "Everyday" or "Every Monday, Friday".
  String get days => _cell(_row, 2);

  /// The dose times, such as "08:00,13:30". Empty without set times.
  String get times => _cell(_row, 3);

  Map<String, dynamic> toRecord(String id) => <String, dynamic>{
    'id': id,
    'name': name,
    'details': details,
    'days': days,
    'times': times,
  };
}

String _cell(List<String> row, int index) =>
    index < row.length ? row[index] : '';
