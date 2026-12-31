/// Names for the positions in the stored rows of symptoms and medications.
///
/// The app keeps these records as lists of text. The types here wrap such a
/// list without a copy, so that code asks for a field by its name. Rows from
/// earlier versions can be shorter, and a field they lack reads as empty.
library;

import 'dart:convert';

import 'dose_changes.dart' show readMoment;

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

/// Days and dose times that a medication had until a moment.
typedef EarlierSchedule = ({DateTime until, String days, String times});

/// One medication: `[name, details, days]`, and the dose times when it has any.
///
/// Three more cells say since when the schedule applies, which ones it replaced,
/// and when the person stopped the medication. All of them are times on the
/// clock of the person, without a time zone. A row ends with its last cell that
/// has a value, so one from an earlier version stays as it is.
extension type const MedicationRow(List<String> _row) implements List<String> {
  factory MedicationRow.of({
    required String name,
    required String details,
    required String days,
    required String times,
    DateTime? startsAt,
    List<EarlierSchedule> earlier = const [],
    DateTime? endsAt,
  }) {
    final row = <String>[
      name,
      details,
      days,
      times,
      startsAt?.toIso8601String() ?? '',
      if (earlier.isEmpty) '' else jsonEncode(_storedEarlier(earlier)),
      endsAt?.toIso8601String() ?? '',
    ];
    while (row.length > 3 && row.last.isEmpty) {
      row.removeLast();
    }
    return MedicationRow(row);
  }

  /// Reads the form of the cache, the queue, the account, and a backup file.
  factory MedicationRow.fromRecord(Map<dynamic, dynamic> record) {
    String field(String name) => record[name]?.toString() ?? '';
    return MedicationRow.of(
      name: field('name'),
      details: field('details'),
      days: field('days'),
      times: field('times'),
      startsAt: _localTime(record['starts_at']),
      earlier: _readEarlier(record['earlier']),
      endsAt: _localTime(record['ends_at']),
    );
  }

  String get name => _cell(_row, 0);
  String get details => _cell(_row, 1);

  /// The days in words: "Everyday", "Every Monday, Friday", or [asNeeded].
  String get days => _cell(_row, 2);

  /// The [days] of a medication that is taken when it is needed. It has no
  /// times. The text names no weekday, so no version of the app plans a dose or a
  /// reminder for it.
  static const String asNeeded = 'As needed';

  /// Whether the medication is taken when it is needed and has no schedule.
  bool get isAsNeeded => days.trim().toLowerCase() == asNeeded.toLowerCase();

  /// The dose times, such as "08:00,13:30". Empty without set times.
  String get times => _cell(_row, 3);

  /// The fields with [startsAt], [earlier], and [endsAt].
  static const Set<String> dateFields = {'starts_at', 'earlier', 'ends_at'};

  /// The first moment for which the app may ask for a dose. Null for a
  /// medication that an earlier version added.
  DateTime? get startsAt => _localTime(_cell(_row, 4));

  /// The schedules before the present one, oldest first. Each applies until its
  /// own moment, and the present one after the last of them. Empty days mean
  /// that the medication was stopped for that time.
  List<EarlierSchedule> get earlier {
    final text = _cell(_row, 5);
    return text.isEmpty ? const [] : _readEarlier(jsonDecode(text));
  }

  /// When the person stopped the medication. Null while it is in use.
  DateTime? get endsAt => _localTime(_cell(_row, 6));

  /// It does not depend on the time. After a flight to the west, the local time
  /// of a stop can be hours ahead.
  bool get isStopped => endsAt != null;

  /// The fields that the queue and the account store. The account keeps them as
  /// one text, so a new field needs no change of the database, and an earlier
  /// version of the app ignores it.
  Map<String, dynamic> toPayload() => <String, dynamic>{
    'name': name,
    'details': details,
    'days': days,
    'times': times,
    if (startsAt case final at?) 'starts_at': at.toIso8601String(),
    if (earlier case final items when items.isNotEmpty)
      'earlier': _storedEarlier(items),
    if (endsAt case final at?) 'ends_at': at.toIso8601String(),
  };

  Map<String, dynamic> toRecord(String id) => <String, dynamic>{
    'id': id,
    ...toPayload(),
  };

  static List<Map<String, String>> _storedEarlier(
    List<EarlierSchedule> items,
  ) => [
    for (final item in items)
      {
        'until': item.until.toIso8601String(),
        'days': item.days,
        'times': item.times,
      },
  ];

  static List<EarlierSchedule> _readEarlier(Object? value) => [
    if (value is List)
      for (final item in value)
        if (item is Map)
          if (_localTime(item['until']) case final until?)
            (
              until: until,
              days: item['days']?.toString() ?? '',
              times: item['times']?.toString() ?? '',
            ),
  ]..sort((a, b) => a.until.compareTo(b.until));

  static DateTime? _localTime(Object? value) => readMoment(value)?.toLocal();
}

String _cell(List<String> row, int index) =>
    index < row.length ? row[index] : '';
