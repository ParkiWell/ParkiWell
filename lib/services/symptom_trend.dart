/// Groups symptom entries into days, weeks, or months for the trend chart.
library;

import 'dart:math' as math;

import '../utils/words.dart';
import 'saved_symptom.dart';

enum TrendRange {
  twoWeeks('14 days', 'Last 14 days', 'day'),
  month('30 days', 'Last 30 days', 'day'),
  threeMonths('90 days', 'Last 90 days', 'week'),
  year('1 year', 'Last 12 months', 'month');

  const TrendRange(this.label, this.title, this.unit);

  final String label;
  final String title;

  /// What one [TrendBucket] of the range covers.
  final String unit;

  /// Local midnight of the first day in the range that ends on the day of
  /// [now].
  DateTime startAt(DateTime now) =>
      SymptomTrend._emptyBuckets(this, now).first.start;

  /// Local midnight of the first day of the period before. It has as many days as
  /// this one, and before the last 12 months it has 12 whole months.
  DateTime previousStartAt(DateTime now) {
    final start = startAt(now);
    if (this == TrendRange.year) return DateTime(start.year, start.month - 12);
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day + 1,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    return DateTime(start.year, start.month, start.day - days);
  }

  /// The period before, as the label of what was logged in it.
  String get previousTitle => switch (this) {
    TrendRange.year => 'Previous 12 months',
    _ => 'Previous $label',
  };
}

/// "1 entry", "3 entries".
String entryCount(int count) => counted(count, 'entry', 'entries');

/// "1 day", "3 days".
String dayCount(int count) => counted(count, 'day');

/// The number of calendar days that [times] fall on.
int distinctDays(Iterable<DateTime> times) =>
    {for (final at in times) DateTime(at.year, at.month, at.day)}.length;

/// The entries of one symptom in one day, week, or month.
class TrendBucket {
  final DateTime start;

  /// First moment after the bucket.
  final DateTime end;
  int count = 0;

  /// The lowest and the highest [SeverityLevel.rank]. Only a standard level can
  /// be drawn, so an entry with other words or without a rating adds to [count]
  /// alone.
  int? mildest;
  int? strongest;
  int _rated = 0;
  int _total = 0;

  TrendBucket(this.start, this.end);

  double? get average => _rated == 0 ? null : _total / _rated;

  void _add(SavedSymptom entry) {
    count += 1;
    final severity = entry.severity.level?.rank;
    if (severity == null) return;
    _rated += 1;
    _total += severity;
    if (mildest == null || severity < mildest!) mildest = severity;
    if (strongest == null || severity > strongest!) strongest = severity;
  }

  /// "3 entries, mild to severe", or "3 entries, 1 rated: mild" when the others
  /// have no standard level.
  String get description => [
    entryCount(count),
    if (_severityRange(mildest, strongest) case final range?)
      _rated == count ? range : '$_rated rated: $range',
  ].join(', ');
}

/// "mild to severe". Null when no entry has a level.
String? _severityRange(int? low, int? high) {
  if (low == null || high == null) return null;
  final first = SeverityLevel.values[low - 1].phrase;
  return low == high
      ? first
      : '$first to ${SeverityLevel.values[high - 1].phrase}';
}

/// What was recorded in a period, and the severity of one symptom over time.
///
/// The facts cover every symptom. The buckets hold a single one, because an
/// average across different symptoms has no meaning.
class SymptomTrend {
  final TrendRange range;

  /// Entries of every symptom in the period.
  final int total;

  /// How often each symptom was recorded in the period, most often first. The
  /// entries without a symptom are the last one, [otherNotes].
  final List<({String name, int count})> symptoms;

  /// The symptom in [buckets]. Null when the period has no entries and no
  /// symptom was asked for.
  final String? symptom;
  final List<TrendBucket> buckets;

  /// On how many days of the period something was logged.
  final int days;

  /// What was logged in the period before, such as "3 entries". It describes
  /// entries, because the app does not know about symptoms that were not logged.
  /// Null where the period before cannot be compared.
  final String? previous;

  /// Labels with values about [symptom]. Empty when it has no entries.
  final List<(String label, String value)> symptomFacts;

  const SymptomTrend._({
    required this.range,
    required this.total,
    required this.symptoms,
    required this.symptom,
    required this.buckets,
    required this.days,
    required this.previous,
    required this.symptomFacts,
  });

  /// True when nothing was recorded in the period.
  bool get isEmpty => total == 0;

  /// True when [symptom] has a severity to draw.
  bool get hasSeverity => buckets.any((bucket) => bucket.average != null);

  /// True when a day, week, or month has more than one level.
  bool get hasSeverityRange =>
      buckets.any((bucket) => bucket.mildest != bucket.strongest);

  /// Builds the trend for the period that ends on the day of [now]. Without
  /// a [symptom] the buckets hold the one recorded most often. An entry without a
  /// readable time is left out.
  factory SymptomTrend.build(
    List<SavedSymptom> entries,
    TrendRange range,
    DateTime now, {
    String? symptom,
  }) {
    final buckets = _emptyBuckets(range, now);
    final shown = [
      for (final entry in entries)
        if (entry.at case final at?
            when !at.isBefore(buckets.first.start) &&
                at.isBefore(buckets.last.end))
          entry,
    ]..sort((a, b) => a.at!.compareTo(b.at!));
    final symptoms = _count(shown);
    final charted = symptom ?? symptoms.firstOrNull?.name;
    final ofSymptom = [
      for (final entry in shown)
        if (entry.countedAs == charted) entry,
    ];
    final previous = _previous(entries, range, now);
    final previousOfSymptom = previous == null || ofSymptom.isEmpty
        ? null
        : [
            for (final entry in previous)
              if (entry.countedAs == charted) entry,
          ];
    for (final entry in ofSymptom) {
      buckets
          .lastWhere((bucket) => !entry.at!.isBefore(bucket.start))
          ._add(entry);
    }
    return SymptomTrend._(
      range: range,
      total: shown.length,
      symptoms: symptoms,
      symptom: charted,
      buckets: buckets,
      days: distinctDays(shown.map((entry) => entry.at!)),
      // With one symptom in both periods, its own facts have the same count.
      previous:
          previous == null ||
              shown.isNotEmpty &&
                  symptoms.length == 1 &&
                  previousOfSymptom?.length == previous.length
          ? null
          : _describePrevious(previous),
      symptomFacts: [
        ..._describeSymptom(ofSymptom),
        if (previousOfSymptom != null)
          (
            range.previousTitle,
            _describePrevious(
              previousOfSymptom,
              rating: _mostOften(previousOfSymptom),
            ),
          ),
      ],
    );
  }

  /// The entries of the period before. Null when the person began to log symptoms
  /// after its first day. Such a period has few entries because it was not logged
  /// in full, and next to this one it would read as a change of the symptoms.
  static List<SavedSymptom>? _previous(
    List<SavedSymptom> entries,
    TrendRange range,
    DateTime now,
  ) {
    final end = range.startAt(now);
    final start = range.previousStartAt(now);
    final secondDay = DateTime(start.year, start.month, start.day + 1);
    if (!entries.any((entry) => entry.at?.isBefore(secondDay) ?? false)) {
      return null;
    }
    return [
      for (final entry in entries)
        if (entry.at case final at?
            when !at.isBefore(start) && at.isBefore(end))
          entry,
    ];
  }

  /// "6 entries, most often moderate", or "10 entries, 3 rated, most often mild"
  /// when the others have no level. [rating] is what [_mostOften] says about the
  /// entries.
  static String _describePrevious(
    List<SavedSymptom> previous, {
    String? rating,
  }) {
    final rated = previous
        .where((entry) => entry.severity.level != null)
        .length;
    return [
      previous.isEmpty ? 'No entries' : entryCount(previous.length),
      if (rating != null) ...[
        if (rated < previous.length) '$rated rated',
        'most often $rating',
      ],
    ].join(', ');
  }

  /// Rated entries that a period needs before the app names the most frequent
  /// rating. One or two would only repeat single entries.
  static const int _fewestRated = 3;

  /// The most frequent level of [entries], which are all of one symptom. Two
  /// levels with the same count are both named, as in "mild or moderate".
  ///
  /// Null with fewer than [_fewestRated] levels, when more than two share the
  /// first place, and for notes, which are about different things.
  static String? _mostOften(List<SavedSymptom> entries) {
    if (entries.firstOrNull?.symptom == null) return null;
    final counts = <SeverityLevel, int>{};
    for (final entry in entries) {
      if (entry.severity.level case final level?) {
        counts[level] = (counts[level] ?? 0) + 1;
      }
    }
    if (counts.values.fold(0, (sum, count) => sum + count) < _fewestRated) {
      return null;
    }
    final most = counts.values.reduce(math.max);
    final leading = [
      for (final level in SeverityLevel.values)
        if (counts[level] == most) level.phrase,
    ];
    return leading.length > 2 ? null : leading.join(' or ');
  }

  /// The shortest range that holds an entry, so the chart does not open on
  /// an empty plot while older entries exist.
  static TrendRange bestRange(List<SavedSymptom> entries, DateTime now) {
    final last = latest(entries);
    if (last == null) return TrendRange.twoWeeks;
    for (final range in TrendRange.values) {
      if (!last.isBefore(range.startAt(now))) return range;
    }
    return TrendRange.year;
  }

  /// The time of the newest entry, or null when none has a readable time.
  static DateTime? latest(List<SavedSymptom> entries) => entries
      .map((entry) => entry.at)
      .nonNulls
      .fold(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  static List<TrendBucket> _emptyBuckets(TrendRange range, DateTime now) {
    // Calendar arithmetic, so a day of 23 or 25 hours keeps its midnights.
    DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
    switch (range) {
      case TrendRange.twoWeeks:
        return [for (var i = -13; i <= 0; i++) TrendBucket(day(i), day(i + 1))];
      case TrendRange.month:
        return [for (var i = -29; i <= 0; i++) TrendBucket(day(i), day(i + 1))];
      case TrendRange.threeMonths:
        // Weeks from Monday. The first one begins with the period, so it can be
        // shorter.
        const first = -89;
        final monday = DateTime.monday - now.weekday;
        return [
          for (var start = monday - 91; start <= monday; start += 7)
            if (start + 7 > first)
              TrendBucket(day(math.max(start, first)), day(start + 7)),
        ];
      case TrendRange.year:
        return [
          for (var i = -11; i <= 0; i++)
            TrendBucket(
              DateTime(now.year, now.month + i),
              DateTime(now.year, now.month + i + 1),
            ),
        ];
    }
  }

  /// Counts each symptom of [entries], which are oldest first. The most
  /// recent one leads among symptoms with the same count.
  static List<({String name, int count})> _count(List<SavedSymptom> entries) {
    final counts = <String, int>{};
    for (final entry in entries.reversed) {
      final name = entry.countedAs;
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final order = counts.keys.toList();
    final ranked = List<int>.generate(order.length, (index) => index)
      ..sort((a, b) {
        if (order[a] == otherNotes || order[b] == otherNotes) {
          return order[a] == otherNotes ? 1 : -1;
        }
        final byCount = counts[order[b]]!.compareTo(counts[order[a]]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return [
      for (final index in ranked)
        (name: order[index], count: counts[order[index]]!),
    ];
  }

  static List<(String, String)> _describeSymptom(List<SavedSymptom> entries) {
    if (entries.isEmpty) return const [];
    final days = distinctDays(entries.map((entry) => entry.at!));
    final rated = [for (final entry in entries) ?entry.severity.level?.rank]
      ..sort();
    final inOwnWords = entries
        .where((entry) => entry.severity is OwnWords)
        .length;
    final notRated = entries.length - rated.length - inOwnWords;
    return [
      (
        'Entries',
        entries.length == 1 ? '1' : '${entries.length} on ${dayCount(days)}',
      ),
      if (_severityRange(rated.firstOrNull, rated.lastOrNull) case final range?)
        ('Severity', sentence(range)),
      if (inOwnWords > 0) ('In your own words', entryCount(inOwnWords)),
      if (notRated == entries.length)
        ('Severity', 'Not rated')
      else if (notRated > 0)
        ('Not rated', entryCount(notRated)),
      // The line about the period before follows. With a single level, the
      // severity above says the same.
      if (rated.isNotEmpty && rated.first != rated.last)
        if (_mostOften(entries) case final rating?)
          ('Most often', sentence(rating)),
    ];
  }
}
