/// How severe a symptom was, in the forms that a stored entry can have.
library;

import 'package:flutter/foundation.dart' show immutable;

/// The five standard levels, the mildest first.
enum SeverityLevel {
  veryMild('Very Mild', 'Very mild', 'Barely noticeable'),
  mild('Mild', 'Mild', 'Noticeable, but has little effect on daily activities'),
  moderate('Moderate', 'Moderate', 'Has some effect on daily activities'),
  severe('Severe', 'Severe', 'Makes daily activities significantly harder'),
  verySevere(
    'Very Severe',
    'Very severe',
    'Makes some daily activities extremely difficult or impossible',
  );

  const SeverityLevel(this.stored, this.label, this.feeling);

  /// Saved with each entry. Every version of the app reads it, so its spelling
  /// must not change.
  final String stored;
  final String label;
  final String feeling;

  /// 1 to 5.
  int get rank => index + 1;

  /// The [label] inside a sentence.
  String get phrase => label.toLowerCase();
}

/// What the stored text of a severity says. The text alone decides between the
/// three cases, because an earlier version of the app keeps no other field when
/// it changes an entry.
///
/// Only a [StandardSeverity] can be drawn, averaged, or compared.
@immutable
sealed class Severity {
  const Severity();

  /// Reads the text that is stored with an entry, or one that a person typed. A
  /// bare number is no level: nobody knows which scale it belongs to.
  factory Severity.read(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const NotRated();
    final lower = trimmed.toLowerCase();
    for (final level in SeverityLevel.values) {
      if (level.stored.toLowerCase() == lower) return StandardSeverity(level);
    }
    return OwnWords(trimmed);
  }

  /// The longest text to store, counted as [String.length]. No version of the
  /// app restores an entry with a longer one from a backup file.
  static const int maximumLength = 40;

  /// Whether [typed] is a number alone. A form does not accept one, because
  /// earlier versions show "4" as "Severe".
  static bool isOnlyNumber(String typed) => num.tryParse(typed.trim()) != null;

  /// The text to store.
  String get stored;

  /// The standard level, or null for the other two cases.
  SeverityLevel? get level => null;

  /// On a line of its own: "Mild", "“worse than usual”", or "Not rated".
  String get label;

  /// Inside a sentence: "mild", "“worse than usual”", or "not rated".
  String get phrase => label.toLowerCase();

  @override
  bool operator ==(Object other) => other is Severity && other.stored == stored;

  @override
  int get hashCode => stored.hashCode;
}

/// One of the five levels.
class StandardSeverity extends Severity {
  const StandardSeverity(this.level);

  @override
  final SeverityLevel level;

  @override
  String get stored => level.stored;

  @override
  String get label => level.label;
}

/// The severity in the words of the person.
class OwnWords extends Severity {
  const OwnWords(this.words);

  final String words;

  @override
  String get stored => words;

  @override
  String get label => '“$words”';

  @override
  String get phrase => label;
}

/// An entry without a severity.
class NotRated extends Severity {
  const NotRated();

  @override
  String get stored => '';

  @override
  String get label => 'Not rated';
}
