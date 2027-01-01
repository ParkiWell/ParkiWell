import 'package:parkiwell/services/saved_symptom.dart';

/// The entries of stored `[time, symptom, severity]` rows.
List<SavedSymptom> symptomsOf(List<List<String>> rows) => [
  for (final (index, row) in rows.indexed) SavedSymptom.read('s$index', row),
];
