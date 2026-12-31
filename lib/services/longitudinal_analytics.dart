/// Compares the severity of a symptom between two kinds of records.
library;

import 'dart:math' as math;

import '../utils/log_timestamp.dart';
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

class TherapyObservation {
  const TherapyObservation({
    required this.completedAt,
    required this.therapyType,
  });

  final DateTime completedAt;
  final String therapyType;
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

  /// The first and last day with an entry, as numbers such as 20261228.
  int get firstDay => _days.keys.reduce(math.min);
  int get lastDay => _days.keys.reduce(math.max);

  int get entries => _days.values.fold(0, (sum, day) => sum + day.count);

  /// The mean of the daily means, so a day with many entries does not
  /// outweigh the others.
  double get average =>
      _days.values.fold(0.0, (sum, day) => sum + day.total / day.count) / days;
}

/// What the severity of one symptom is compared with.
enum ComparisonKind { doses, practice }

/// The severity of [symptom] near a recorded dose or practice session, and
/// at other times. It describes records and says nothing about a cause.
class SeverityComparison {
  const SeverityComparison(this.kind, this.symptom, this.near, this.other);

  final ComparisonKind kind;
  final String symptom;

  /// Entries within a few hours after a recorded dose, or on a day with a
  /// practice session.
  final SeverityGroup near;
  final SeverityGroup other;
}

class LongitudinalAnalyticsResult {
  const LongitudinalAnalyticsResult({
    this.comparison,
    this.summary,
    this.sample,
  });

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
  /// Doses come before practice sessions when both have enough records.
  LongitudinalAnalyticsResult analyze({
    required Iterable<SavedSymptom> symptoms,
    required Iterable<MedicationAdherenceEvent> medicationEvents,
    required Iterable<TherapyObservation> therapySessions,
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
    final practiced = [for (final item in therapySessions) item.completedAt]
      ..sort();

    if (rated.length < _minimumEntries ||
        (taken.isEmpty && practiced.isEmpty)) {
      return const LongitudinalAnalyticsResult();
    }
    final comparison =
        _best(ComparisonKind.doses, _groupByDose(rated, taken)) ??
        _best(ComparisonKind.practice, _groupByPractice(rated, practiced));
    return LongitudinalAnalyticsResult(
      comparison: comparison,
      summary: comparison == null
          ? "There aren't enough entries yet to show a pattern."
          : _describe(comparison),
      sample: comparison == null ? null : _sampleOf(comparison),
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

  /// Splits entries by whether their day has a practice session. Days before
  /// the first session are left out, because practice was not recorded yet.
  Map<String, _Groups> _groupByPractice(
    List<_Rated> entries,
    List<DateTime> practiced,
  ) {
    final groups = <String, _Groups>{};
    if (practiced.isEmpty) return groups;
    final days = practiced.map(_dayKey).toSet();
    final first = _dayKey(practiced.first);
    for (final entry in entries) {
      final day = _dayKey(entry.at);
      if (day < first) continue;
      groups.add(entry, day, near: days.contains(day));
    }
    return groups;
  }

  /// The symptom with the most days on its weaker side, or null when none
  /// has [minimumDays] on both.
  static SeverityComparison? _best(
    ComparisonKind kind,
    Map<String, _Groups> groups,
  ) {
    SeverityComparison? best;
    var bestDays = minimumDays - 1;
    for (final MapEntry(key: symptom, value: (:near, :other))
        in groups.entries) {
      final days = near.days < other.days ? near.days : other.days;
      if (days <= bestDays) continue;
      bestDays = days;
      best = SeverityComparison(kind, symptom, near, other);
    }
    return best;
  }

  /// A calendar day in local time, as an ordered number. The daily plan and
  /// the trend chart use the same days.
  static int _dayKey(DateTime value) {
    final local = value.toLocal();
    return local.year * 10000 + local.month * 100 + local.day;
  }

  static String _dateOf(int day, {bool hasYear = true}) =>
      '${logMonthNames[day ~/ 100 % 100 - 1]} ${day % 100}'
      '${hasYear ? ', ${day ~/ 10000}' : ''}';

  String _describe(SeverityComparison comparison) {
    final SeverityComparison(:kind, :symptom, :near, :other) = comparison;
    final (first, second) = switch (kind) {
      ComparisonKind.doses => (
        'in the ${medicationWindow.inHours} hours after a dose you recorded as '
            'taken',
        'at other times on days with a dose you recorded as taken',
      ),
      ComparisonKind.practice => (
        'on days with a practice session',
        'on days without one',
      ),
    };
    String score(SeverityGroup group) => group.average.toStringAsFixed(1);
    return '$symptom had an average severity of ${score(near)} $first and '
        '${score(other)} $second. On this scale, 1 is very mild and 5 is very '
        'severe.';
  }

  static String _sampleOf(SeverityComparison comparison) {
    final SeverityComparison(:near, :other) = comparison;
    String size(SeverityGroup group) =>
        '${group.entries} entries on ${group.days} days';
    final from = math.min(near.firstDay, other.firstDay);
    final to = math.max(near.lastDay, other.lastDay);
    final isOneYear = from ~/ 10000 == to ~/ 10000;
    return 'Based on ${size(near)} and ${size(other)}, '
        '${_dateOf(from, hasYear: !isOneYear)} to ${_dateOf(to)}.';
  }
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
