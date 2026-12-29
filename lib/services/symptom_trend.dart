/// Groups logged symptoms into days, weeks, or months for the trend chart.
library;

import '../utils/log_timestamp.dart';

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
    for (final row in log) {
      if (row.length < 2) continue;
      final at = parseLogTimestamp(row[0]);
      if (at == null) continue;
      final word = row.length > 2 ? row[2].trim().toLowerCase() : '';
      final number = severityWords.indexOf(word) + 1;
      final value = number > 0 ? number : int.tryParse(word);
      entries.add(
        SymptomEntry(
          at,
          row[1].trim(),
          value != null && value >= 1 && value <= 5 ? value : null,
        ),
      );
    }
    return entries..sort((a, b) => a.at.compareTo(b.at));
  }
}

enum TrendRange {
  twoWeeks('14 days', 'past 14 days'),
  threeMonths('3 months', 'past 3 months'),
  year('1 year', 'past 12 months');

  const TrendRange(this.label, this.phrase);

  final String label;
  final String phrase;
}

/// The entries of one day, week, or month.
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
  String get description {
    final logged = count == 1 ? '1 entry' : '$count entries';
    if (mildest == null) return logged;
    final low = severityWords[mildest! - 1];
    final high = severityWords[strongest! - 1];
    return low == high ? '$logged, $low' : '$logged, $low to $high';
  }
}

class SymptomTrend {
  final TrendRange range;
  final List<TrendBucket> buckets;

  /// Says what the chart shows. It describes the entries, because the app does
  /// not know about symptoms that were not logged.
  final String summary;

  const SymptomTrend._(this.range, this.buckets, this.summary);

  bool get isEmpty => buckets.every((bucket) => bucket.count == 0);

  factory SymptomTrend.build(
    List<SymptomEntry> entries,
    TrendRange range,
    DateTime now,
  ) {
    final buckets = _emptyBuckets(range, now);
    final shown = <SymptomEntry>[];
    for (final entry in entries) {
      for (final bucket in buckets) {
        if (entry.at.isBefore(bucket.start) || !entry.at.isBefore(bucket.end)) {
          continue;
        }
        bucket._add(entry);
        shown.add(entry);
        break;
      }
    }
    return SymptomTrend._(range, buckets, _summarize(shown, range));
  }

  /// The shortest range that holds an entry, so the chart does not open on
  /// an empty plot while older entries exist.
  static TrendRange bestRange(List<SymptomEntry> entries, DateTime now) {
    if (entries.isEmpty) return TrendRange.twoWeeks;
    final last = entries.last.at;
    for (final range in TrendRange.values) {
      if (!last.isBefore(_emptyBuckets(range, now).first.start)) return range;
    }
    return TrendRange.year;
  }

  static List<TrendBucket> _emptyBuckets(TrendRange range, DateTime now) {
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

  static String _summarize(List<SymptomEntry> entries, TrendRange range) {
    if (entries.isEmpty) return 'No symptoms logged in the ${range.phrase}.';

    final usual = _usualSeverity(entries);
    if (entries.length == 1) {
      return 'You logged 1 symptom entry in the ${range.phrase}'
          '${usual == null ? '' : ', rated $usual'}.';
    }

    final days = {
      for (final entry in entries)
        DateTime(entry.at.year, entry.at.month, entry.at.day),
    }.length;
    final when = range == TrendRange.twoWeeks
        ? 'on $days of the ${range.phrase}'
        : 'in the ${range.phrase}';
    final common = _mostCommon(entries);
    final details = [
      if (common != null)
        '${common[0].toUpperCase()}${common.substring(1)} was the most '
            'frequently recorded symptom',
      if (usual != null)
        '${common == null ? 'The' : 'the'} typical severity was $usual',
    ].join(', and ');
    return 'You logged ${entries.length} symptom entries $when.'
        '${details.isEmpty ? '' : ' $details.'}';
  }

  /// The middle severity in words, or null when no entry has one.
  static String? _usualSeverity(List<SymptomEntry> entries) {
    final sorted = entries.map((entry) => entry.severity).nonNulls.toList()
      ..sort();
    if (sorted.isEmpty) return null;
    final high = sorted[sorted.length ~/ 2];
    final low = sorted[(sorted.length - 1) ~/ 2];
    if (low == high) return severityWords[low - 1];
    return 'between ${severityWords[low - 1]} and ${severityWords[high - 1]}';
  }

  /// The symptom logged more often than any other, or null when there is a
  /// tie or the text is too long to quote in a sentence.
  static String? _mostCommon(List<SymptomEntry> entries) {
    final counts = <String, int>{};
    for (final entry in entries) {
      final name = _midSentence(entry.symptom);
      if (name.isNotEmpty) counts[name] = (counts[name] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final ranked = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final first = ranked.first;
    if (first.value < 2 || first.key.length > 28) return null;
    if (ranked.length > 1 && ranked[1].value == first.value) return null;
    return first.key;
  }

  /// Lowers the first letter of an ordinary word and leaves an
  /// abbreviation such as "REM sleep" alone.
  static String _midSentence(String text) {
    if (text.length < 2 || text[1] != text[1].toLowerCase()) return text;
    return text[0].toLowerCase() + text.substring(1);
  }
}
