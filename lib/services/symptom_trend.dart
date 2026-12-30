/// Groups symptom entries into days, weeks, or months for the trend chart.
library;

import '../utils/log_timestamp.dart';
import 'record_rows.dart';

/// The severity words of the symptom form, weakest first. Severity n of a
/// [SymptomEntry] is item n - 1.
const List<String> severityWords = [
  'very mild',
  'mild',
  'moderate',
  'severe',
  'very severe',
];

/// One log entry with its time and severity read once.
class SymptomEntry {
  final DateTime at;
  final String symptom;

  /// 1 (very mild) to 5 (very severe). Null when the entry has no severity
  /// the scale knows.
  final int? severity;

  const SymptomEntry(this.at, this.symptom, this.severity);

  /// Reads the stored `[time, symptom, severity]` rows, oldest first. Rows
  /// without a readable time are left out.
  static List<SymptomEntry> parse(List<List<String>> log) {
    final entries = <SymptomEntry>[];
    for (final entry in log) {
      if (entry.length < 2) continue;
      final row = SymptomRow(entry);
      final at = parseLogTimestamp(row.time);
      if (at == null) continue;
      final word = row.severity.trim().toLowerCase();
      final number = severityWords.indexOf(word) + 1;
      final value = number > 0 ? number : int.tryParse(word);
      entries.add(
        SymptomEntry(
          at,
          row.symptom.trim(),
          value != null && value >= 1 && value <= 5 ? value : null,
        ),
      );
    }
    return entries..sort((a, b) => a.at.compareTo(b.at));
  }
}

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
  int? mildest;
  int? strongest;
  int _rated = 0;
  int _total = 0;

  TrendBucket(this.start, this.end);

  double? get average => _rated == 0 ? null : _total / _rated;

  void _add(SymptomEntry entry) {
    count += 1;
    final severity = entry.severity;
    if (severity == null) return;
    _rated += 1;
    _total += severity;
    if (mildest == null || severity < mildest!) mildest = severity;
    if (strongest == null || severity > strongest!) strongest = severity;
  }

  /// "3 entries, mild to severe".
  String get description =>
      [entryCount(count), ?_severityRange(mildest, strongest)].join(', ');
}

String? _severityRange(int? low, int? high) {
  if (low == null || high == null) return null;
  final first = severityWords[low - 1];
  return low == high ? first : '$first to ${severityWords[high - 1]}';
}

/// What was recorded in a period, and the severity of one symptom over time.
///
/// The facts cover every symptom. The buckets hold a single one, because an
/// average across different symptoms has no meaning.
class SymptomTrend {
  final TrendRange range;

  /// Entries of every symptom in the period.
  final int total;

  /// How often each symptom was recorded in the period, most often first.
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
  /// a [symptom] the buckets hold the one recorded most often.
  factory SymptomTrend.build(
    List<SymptomEntry> entries,
    TrendRange range,
    DateTime now, {
    String? symptom,
  }) {
    final buckets = _emptyBuckets(range, now);
    final shown = [
      for (final entry in entries)
        if (!entry.at.isBefore(buckets.first.start) &&
            entry.at.isBefore(buckets.last.end))
          entry,
    ];
    final symptoms = _count(shown);
    final charted = symptom ?? symptoms.firstOrNull?.name;
    final ofSymptom = [
      for (final entry in shown)
        if (entry.symptom == charted) entry,
    ];
    for (final entry in ofSymptom) {
      buckets
          .lastWhere((bucket) => !entry.at.isBefore(bucket.start))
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
  static TrendRange bestRange(List<SymptomEntry> entries, DateTime now) {
    if (entries.isEmpty) return TrendRange.twoWeeks;
    final last = entries.last.at;
    for (final range in TrendRange.values) {
      if (!last.isBefore(range.startAt(now))) return range;
    }
    return TrendRange.year;
  }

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
  static List<({String name, int count})> _count(List<SymptomEntry> entries) {
    final counts = <String, int>{};
    for (final entry in entries.reversed) {
      if (entry.symptom.isEmpty) continue;
      counts[entry.symptom] = (counts[entry.symptom] ?? 0) + 1;
    }
    final order = counts.keys.toList();
    final ranked = List<int>.generate(order.length, (index) => index)
      ..sort((a, b) {
        final byCount = counts[order[b]]!.compareTo(counts[order[a]]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return [
      for (final index in ranked)
        (name: order[index], count: counts[order[index]]!),
    ];
  }

  static List<String> _describe(
    List<SymptomEntry> entries,
    List<({String name, int count})> symptoms,
  ) {
    if (entries.isEmpty) return const ['No symptom entries in this period'];
    final days = distinctDays(entries.map((entry) => entry.at));
    final first = entries.first.at;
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
  /// place. Null when no symptom was recorded twice.
  static String? _mostRecorded(List<({String name, int count})> symptoms) {
    if (symptoms.isEmpty) return null;
    final most = symptoms.first.count;
    if (symptoms.length == 1) return 'Symptom: ${symptoms.first.name}';
    if (most < 2) return null;
    final first = [
      for (final symptom in symptoms)
        if (symptom.count == most) symptom.name,
    ];
    final names = switch (first) {
      [final only] => '$only ($most entries)',
      [final one, final other] => '$one and $other ($most entries each)',
      _ => '${first.length} symptoms ($most entries each)',
    };
    return 'Most frequently recorded: $names';
  }

  static List<String> _describeSymptom(List<SymptomEntry> entries) {
    if (entries.isEmpty) return const [];
    final days = distinctDays(entries.map((entry) => entry.at));
    final rated = entries.map((entry) => entry.severity).nonNulls.toList()
      ..sort();
    final severity = _severityRange(rated.firstOrNull, rated.lastOrNull);
    return [
      entries.length == 1
          ? '1 entry'
          : '${entries.length} entries on ${dayCount(days)}',
      severity == null
          ? 'No severity recorded'
          : severity[0].toUpperCase() + severity.substring(1),
    ];
  }
}
