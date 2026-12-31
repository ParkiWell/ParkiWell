/// A stored symptom entry, read for the screens, the charts, and the plan of the
/// day.
library;

import 'package:flutter/foundation.dart';

import '../utils/log_timestamp.dart';
import 'custom_symptoms.dart';
import 'record_rows.dart';
import 'severity.dart';

export 'custom_symptoms.dart' show commonSymptoms, splitSymptom;
export 'severity.dart';

/// Builds the saved text from a chosen symptom and a note. Either one can
/// be missing. The text stays readable in an export: "Tremor: left hand".
String composeSymptom(String? symptom, String note) {
  final trimmed = note.trim();
  if (symptom == null) return trimmed;
  return trimmed.isEmpty ? symptom : '$symptom: $trimmed';
}

/// The name for all entries that are only a note. Earlier versions could save
/// them.
const String otherNotes = 'Other notes';

/// One saved symptom.
@immutable
class SavedSymptom {
  final String id;

  /// The time as saved. [at] is null when it cannot be read.
  final String storedTime;
  final DateTime? at;

  /// The symptom with its note, as saved.
  final String text;
  final String storedSeverity;

  const SavedSymptom({
    required this.id,
    required this.storedTime,
    required this.at,
    required this.text,
    required this.storedSeverity,
  });

  /// Reads one stored [row]. See [SymptomRow].
  factory SavedSymptom.read(String id, List<String> row) {
    final stored = SymptomRow(row);
    return SavedSymptom(
      id: id,
      storedTime: stored.time,
      at: parseLogTimestamp(stored.time),
      text: stored.symptom,
      storedSeverity: stored.severity,
    );
  }

  Severity get severity => Severity.read(storedSeverity);

  /// The common or custom symptom. Null for an entry that is only a note.
  String? get symptom => splitSymptom(text).symptom;

  /// What a list shows for the entry: its symptom, or the note alone.
  String get title => symptom ?? text;

  /// The name under which charts, filters, and counts put the entry. Notes
  /// without a symptom are together under [otherNotes].
  String get countedAs => symptom ?? otherNotes;

  /// The note beside the symptom. Null without one, and for an entry that is
  /// only a note, which is its [title].
  String? get note {
    final parts = splitSymptom(text);
    return parts.symptom == null || parts.note.isEmpty ? null : parts.note;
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

/// Entries that were logged together. [at] is null for a single entry whose
/// saved time cannot be read.
typedef SymptomMoment = ({DateTime? at, List<SavedSymptom> entries});

/// Splits entries that are already in time order into the ones that were logged
/// together. Those have the same saved time, and nothing else links them.
///
/// The entries of a moment are in the order in which the form offers the
/// symptoms. The account returns them in any order.
List<SymptomMoment> groupByTime(List<SavedSymptom> entries) {
  final groups = <SymptomMoment>[];
  for (final entry in entries) {
    final at = entry.at;
    if (at == null || groups.isEmpty || groups.last.at != at) {
      groups.add((at: at, entries: []));
    }
    groups.last.entries.add(entry);
  }
  final order = [...commonSymptoms, ...CustomSymptomStore.shared.known];
  int place(SavedSymptom entry) {
    final index = order.indexOf(entry.symptom ?? '');
    return index < 0 ? order.length : index;
  }

  for (final group in groups) {
    group.entries.sort((a, b) {
      final byPlace = place(a).compareTo(place(b));
      if (byPlace != 0) return byPlace;
      final byText = a.text.compareTo(b.text);
      return byText != 0 ? byText : a.id.compareTo(b.id);
    });
  }
  return groups;
}
