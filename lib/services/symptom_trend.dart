/// Groups symptom entries into days, weeks, or months for the trend chart.
library;

import '../utils/log_timestamp.dart';
import '../utils/words.dart';
import 'saved_symptom.dart';

enum TrendRange {
  twoWeeks('14 days', 'Last 14 days', 'day'),
  threeMonths('3 months', 'Last 3 months', 'week'),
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
}

/// "1 entry", "3 entries".
String entryCount(int count) => count == 1 ? '1 entry' : '$count entries';

/// "1 day", "3 days".
String dayCount(int count) => count == 1 ? '1 day' : '$count days';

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
    ?_severityRange(mildest, strongest, rated: _rated, count: count),
  ].join(', ');
}

/// "mild to severe", or "2 rated: mild to severe" when only [rated] of [count]
/// entries have a level. Null when none has one.
String? _severityRange(
  int? low,
  int? high, {
  required int rated,
  required int count,
}) {
  if (low == null || high == null) return null;
  final first = SeverityLevel.values[low - 1].phrase;
  final range = low == high
      ? first
      : '$first to ${SeverityLevel.values[high - 1].phrase}';
  return rated == count ? range : '$rated rated: $range';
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

  /// Short lines about the entries of the period. They describe entries,
  /// because the app does not know about symptoms that were not recorded.
  final List<String> facts;

  /// Short facts about [symptom]. Empty when it has no entries.
  final List<String> symptomFacts;

  const SymptomTrend._({
    required this.range,
    required this.total,
    required this.symptoms,
    required this.symptom,
    required this.buckets,
    required this.facts,
    required this.symptomFacts,
  });

  /// True when nothing was recorded in the period.
  bool get isEmpty => total == 0;

  /// True when [symptom] has a severity to draw.
  bool get hasSeverity => buckets.any((bucket) => bucket.average != null);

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
      facts: _describe(shown, symptoms),
      symptomFacts: _describeSymptom(ofSymptom),
    );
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
      case TrendRange.threeMonths:
        // Whole weeks from Monday. The current week is the last one.
        final monday = DateTime.monday - now.weekday;
        return [
          for (var i = -12; i <= 0; i++)
            TrendBucket(day(monday + i * 7), day(monday + i * 7 + 7)),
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

  static List<String> _describe(
    List<SavedSymptom> entries,
    List<({String name, int count})> symptoms,
  ) {
    if (entries.isEmpty) return const ['No symptom entries in this period'];
    final days = distinctDays(entries.map((entry) => entry.at!));
    final first = entries.first.at!;
    return [
      if (entries.length == 1) ...[
        '1 symptom entry',
        'Recorded on ${logMonthNames[first.month - 1]} ${first.day}',
      ] else ...[
        '${entries.length} symptom entries',
        'Recorded on ${dayCount(days)}',
      ],
      ?_mostRecorded(symptoms),
    ];
  }

  /// Names the symptom recorded most often, or both when two share the first
  /// place. Null when no symptom was recorded twice, and when most entries are
  /// only notes.
  static String? _mostRecorded(List<({String name, int count})> symptoms) {
    final lead = symptoms.firstOrNull;
    if (lead == null || lead.name == otherNotes) return null;
    final most = lead.count;
    if (symptoms.length == 1) return 'Symptom: ${lead.name}';
    if (most < 2 || symptoms.last.count > most) return null;
    final first = [
      for (final symptom in symptoms)
        if (symptom.count == most && symptom.name != otherNotes) symptom.name,
    ];
    final names = switch (first) {
      [final only] => '$only ($most entries)',
      [final one, final other] => '$one and $other ($most entries each)',
      _ => '${first.length} symptoms ($most entries each)',
    };
    return 'Most frequently recorded: $names';
  }

  static List<String> _describeSymptom(List<SavedSymptom> entries) {
    if (entries.isEmpty) return const [];
    final days = distinctDays(entries.map((entry) => entry.at!));
    final rated = [for (final entry in entries) ?entry.severity.level?.rank]
      ..sort();
    final inOwnWords = entries
        .where((entry) => entry.severity is OwnWords)
        .length;
    final severity = _severityRange(
      rated.firstOrNull,
      rated.lastOrNull,
      rated: rated.length,
      count: entries.length,
    );
    return [
      entries.length == 1
          ? '1 entry'
          : '${entries.length} entries on ${dayCount(days)}',
      if (severity != null)
        sentence(severity)
      else if (inOwnWords > 0)
        '$inOwnWords in your own words'
      else
        'No severity recorded',
    ];
  }
}
