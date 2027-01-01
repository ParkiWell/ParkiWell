/// Compares the severity of a symptom after a recorded dose with other times.
library;

import 'custom_symptoms.dart' show symptomInSentence;
import 'saved_symptom.dart';

class MedicationAdherenceEvent {
  const MedicationAdherenceEvent({
    required this.medicationName,
    required this.scheduledAt,
    this.takenAt,
  });

  final String medicationName;
  final DateTime scheduledAt;
  final DateTime? takenAt;
}

/// The entries of one symptom on one side of a comparison.
class SeverityGroup {
  final Map<int, ({double total, int count})> _days = {};

  void _add(int day, int severity) {
    final known = _days[day];
    _days[day] = (
      total: (known?.total ?? 0) + severity,
      count: (known?.count ?? 0) + 1,
    );
  }

  int get days => _days.length;

  int get entries => _days.values.fold(0, (sum, day) => sum + day.count);

  /// The mean of the daily means, so a day with many entries does not
  /// outweigh the others.
  double get average =>
      _days.values.fold(0.0, (sum, day) => sum + day.total / day.count) / days;
}

/// The severity of [symptom] near a recorded dose, and at other times. It
/// describes records and says nothing about a cause.
class SeverityComparison {
  const SeverityComparison(this.symptom, this.near, this.other);

  final String symptom;

  /// Entries within a few hours after a recorded dose.
  final SeverityGroup near;
  final SeverityGroup other;
}

/// What a page shows of a [SeverityComparison]: the average severity within
/// [hours] after a dose and at other times, the same in [words], and how many
/// entries it is based on.
typedef DoseComparison = ({
  String symptom,
  double near,
  double other,
  int hours,
  String words,
  String sample,
});

class LongitudinalAnalyticsResult {
  const LongitudinalAnalyticsResult({
    this.comparison,
    this.summary,
    this.sample,
    this.hours = 4,
  });

  /// How long after a dose an entry counts as following it.
  final int hours;

  /// The comparison in the form that a page shows, or null when there is none.
  DoseComparison? get shown => switch ((comparison, summary, sample)) {
    (
      final SeverityComparison comparison,
      final String summary,
      final String sample,
    ) =>
      (
        symptom: comparison.symptom,
        near: comparison.near.average,
        other: comparison.other.average,
        hours: hours,
        words: summary,
        sample: sample,
      ),
    _ => null,
  };

  /// Null when no symptom has enough comparable days.
  final SeverityComparison? comparison;

  /// The comparison in words, or a statement that there are too few records.
  /// Null when the person has nothing to compare.
  final String? summary;

  /// How many entries [summary] compares. Null without a comparison.
  final String? sample;

  /// True when [summary] states a comparison.
  bool get hasMeaningfulData => comparison != null;
}

class LongitudinalAnalytics {
  const LongitudinalAnalytics({
    this.medicationWindow = const Duration(hours: 4),
  });

  /// How long after a recorded dose an entry counts as following it.
  final Duration medicationWindow;

  /// Days with entries that each side of a comparison needs. An average over
  /// fewer days says more about single days than about a pattern.
  static const int minimumDays = 5;

  /// Entries before the app says anything about comparing them.
  static const int _minimumEntries = 3;

  /// Compares one symptom at a time, because an average across different
  /// symptoms has no meaning. Notes without a symptom are left out for the same
  /// reason, and entries without a standard level because they have no number.
  LongitudinalAnalyticsResult analyze({
    required Iterable<SavedSymptom> symptoms,
    required Iterable<MedicationAdherenceEvent> medicationEvents,
  }) {
    final rated = [
      for (final entry in symptoms)
        if (entry.at case final at?)
          if (entry.symptom case final symptom?)
            if (entry.severity.level case final level?)
              (at: at, symptom: symptom, severity: level.rank),
    ]..sort((a, b) => a.at.compareTo(b.at));
    final taken = [for (final event in medicationEvents) ?event.takenAt]
      ..sort();

    if (rated.length < _minimumEntries || taken.isEmpty) {
      return const LongitudinalAnalyticsResult();
    }
    final comparison = _best(_groupByDose(rated, taken));
    return LongitudinalAnalyticsResult(
      comparison: comparison,
      summary: comparison == null
          ? "There aren't enough entries yet to show a pattern."
          : _describe(comparison),
      sample: comparison == null ? null : _sampleOf(comparison),
      hours: medicationWindow.inHours,
    );
  }

  /// Splits entries into those that follow a recorded dose and the others.
  ///
  /// The others count only on a day with a recorded dose. On a day without
  /// one the app does not know whether a dose was taken.
  Map<String, _Groups> _groupByDose(
    List<_Rated> entries,
    List<DateTime> taken,
  ) {
    final daysWithDose = taken.map(_dayKey).toSet();
    final groups = <String, _Groups>{};
    var last = -1;
    for (final entry in entries) {
      while (last + 1 < taken.length && !taken[last + 1].isAfter(entry.at)) {
        last += 1;
      }
      final day = _dayKey(entry.at);
      final follows =
          last >= 0 && entry.at.difference(taken[last]) <= medicationWindow;
      if (!follows && !daysWithDose.contains(day)) continue;
      groups.add(entry, day, near: follows);
    }
    return groups;
  }

  /// The symptom with the most days on its weaker side, or null when none
  /// has [minimumDays] on both.
  static SeverityComparison? _best(Map<String, _Groups> groups) {
    SeverityComparison? best;
    var bestDays = minimumDays - 1;
    for (final MapEntry(key: symptom, value: (:near, :other))
        in groups.entries) {
      final days = near.days < other.days ? near.days : other.days;
      if (days <= bestDays) continue;
      bestDays = days;
      best = SeverityComparison(symptom, near, other);
    }
    return best;
  }

  /// A calendar day in local time, as an ordered number. The daily plan and
  /// the trend chart use the same days.
  static int _dayKey(DateTime value) {
    final local = value.toLocal();
    return local.year * 10000 + local.month * 100 + local.day;
  }

  String _describe(SeverityComparison comparison) {
    final SeverityComparison(:symptom, :near, :other) = comparison;
    String score(SeverityGroup group) => group.average.toStringAsFixed(1);
    return 'On days when you recorded a dose as taken, the average severity of '
        '${symptomInSentence(symptom)} was ${score(near)} in the '
        '${medicationWindow.inHours} hours after a dose and ${score(other)} '
        'at other times. The scale runs from 1 (very mild) to 5 (very severe).';
  }

  static String _sampleOf(SeverityComparison comparison) =>
      'All dates, based on '
      '${comparison.near.entries + comparison.other.entries} entries';
}

/// An entry that can be compared.
typedef _Rated = ({DateTime at, String symptom, int severity});

typedef _Groups = ({SeverityGroup near, SeverityGroup other});

extension on Map<String, _Groups> {
  void add(_Rated entry, int day, {required bool near}) {
    final groups = putIfAbsent(
      entry.symptom,
      () => (near: SeverityGroup(), other: SeverityGroup()),
    );
    (near ? groups.near : groups.other)._add(day, entry.severity);
  }
}
