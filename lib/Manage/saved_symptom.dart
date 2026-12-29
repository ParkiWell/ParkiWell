import 'package:flutter/foundation.dart';

import '../services/custom_symptoms.dart';
import '../singleton.dart';
import '../utils/log_timestamp.dart';

/// The five levels of a symptom.
enum Severity {
  veryMild('Very Mild', 'Very mild', 'Barely noticeable'),
  mild('Mild', 'Mild', 'Noticeable, easy to set aside'),
  moderate('Moderate', 'Moderate', 'Hard to ignore'),
  severe('Severe', 'Severe', 'Got in the way'),
  verySevere('Very Severe', 'Very severe', 'Stopped what I was doing');

  const Severity(this.stored, this.label, this.feeling);

  /// Saved with each entry and read by the trend analysis, so its spelling
  /// must not change.
  final String stored;
  final String label;
  final String feeling;

  /// 1 to 5.
  int get level => index + 1;

  /// Reads a saved value. Older entries hold the level as a number.
  static Severity? parse(String value) {
    final text = value.trim().toLowerCase();
    for (final severity in values) {
      if (severity.stored.toLowerCase() == text ||
          '${severity.level}' == text) {
        return severity;
      }
    }
    return null;
  }
}

/// Common changes to choose from, in plain words.
const List<String> commonSymptoms = [
  'Tremor',
  'Stiffness',
  'Slowness',
  'Balance',
  'Freezing',
  'Tiredness',
  'Sleep',
  'Mood',
  'Pain',
];

/// Builds the saved text from a chosen symptom and a note. Either one can
/// be missing. The text stays readable in an export: "Tremor: left hand".
String composeSymptom(String? symptom, String note) {
  final trimmed = note.trim();
  if (symptom == null) return trimmed;
  return trimmed.isEmpty ? symptom : '$symptom: $trimmed';
}

/// Splits saved text back into a symptom and a note. Text that does not
/// start with a common symptom or one the person added is all note.
({String? symptom, String note}) splitSymptom(String text) {
  for (final symptom in commonSymptoms.followedBy(
    CustomSymptomStore.shared.known,
  )) {
    if (text == symptom) return (symptom: symptom, note: '');
    if (text.startsWith('$symptom: ')) {
      return (symptom: symptom, note: text.substring(symptom.length + 2));
    }
  }
  return (symptom: null, note: text);
}

/// One saved symptom.
@immutable
class SavedSymptom {
  final String id;

  /// The time as saved. [at] is null when it cannot be read.
  final String storedTime;
  final DateTime? at;
  final String text;
  final String storedSeverity;

  const SavedSymptom({
    required this.id,
    required this.storedTime,
    required this.at,
    required this.text,
    required this.storedSeverity,
  });

  Severity? get severity => Severity.parse(storedSeverity);

  /// The saved value stands in for a level this version does not know.
  String get severityLabel => severity?.label ?? storedSeverity;

  String get title => splitSymptom(text).symptom ?? text;

  String? get note {
    final parts = splitSymptom(text);
    return parts.symptom == null || parts.note.isEmpty ? null : parts.note;
  }

  static SavedSymptom? find(Singleton singleton, String id) {
    final index = singleton.logIDs.indexOf(id);
    return index < 0 ? null : _read(singleton, index);
  }

  /// Entries in stored order, which is newest first. [limit] avoids parsing
  /// the whole log for a short preview.
  static List<SavedSymptom> readAll(Singleton singleton, {int? limit}) {
    final available = singleton.log.length < singleton.logIDs.length
        ? singleton.log.length
        : singleton.logIDs.length;
    final count = limit == null || limit > available ? available : limit;
    return [for (var i = 0; i < count; i++) _read(singleton, i)];
  }

  static SavedSymptom _read(Singleton singleton, int index) {
    final row = singleton.log[index];
    return SavedSymptom(
      id: singleton.logIDs[index],
      storedTime: row.isEmpty ? '' : row[0],
      at: row.isEmpty ? null : parseLogTimestamp(row[0]),
      text: row.length > 1 ? row[1] : '',
      storedSeverity: row.length > 2 ? row[2] : '',
    );
  }
}

/// Entries of one calendar day. [day] is null for entries whose saved time
/// cannot be read.
typedef SymptomDay = ({DateTime? day, List<SavedSymptom> entries});

/// Splits entries that are already in time order at each day boundary.
List<SymptomDay> groupByDay(List<SavedSymptom> entries) {
  final groups = <SymptomDay>[];
  for (final entry in entries) {
    final at = entry.at;
    final day = at == null ? null : DateTime(at.year, at.month, at.day);
    if (groups.isEmpty || groups.last.day != day) {
      groups.add((day: day, entries: []));
    }
    groups.last.entries.add(entry);
  }
  return groups;
}

/// How many days in a row have an entry, ending today or yesterday.
int loggingStreak(Iterable<SavedSymptom> entries, DateTime now) {
  final days = {
    for (final entry in entries)
      if (entry.at case final at?) DateTime(at.year, at.month, at.day),
  };
  DateTime daysAgo(int count) => DateTime(now.year, now.month, now.day - count);

  final start = days.contains(daysAgo(0)) ? 0 : 1;
  var streak = 0;
  while (days.contains(daysAgo(start + streak))) {
    streak += 1;
  }
  return streak;
}
