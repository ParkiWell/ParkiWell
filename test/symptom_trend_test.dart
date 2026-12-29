import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/symptom_trend.dart';

void main() {
  final now = DateTime(2026, 12, 23, 12);

  List<SymptomEntry> entries(List<List<String>> log) => SymptomEntry.parse(log);

  test('entries keep the severity scale and drop unreadable times', () {
    final parsed = entries([
      ['09:00, 23 December 2026', 'Tremor', 'Very Severe'],
      ['08:00, 23 December 2026', 'Tremor', 'very mild'],
      ['07:00, 23 December 2026', 'Tremor', 'unknown'],
      ['yesterday', 'Tremor', 'Mild'],
    ]);
    expect(parsed.map((entry) => entry.severity), [null, 1, 5]);
  });

  test('a day keeps its mildest, average, and strongest entry', () {
    final trend = SymptomTrend.build(
      entries([
        ['09:00, 22 December 2026', 'Tremor', 'Mild'],
        ['15:00, 22 December 2026', 'Tremor', 'Severe'],
      ]),
      TrendRange.twoWeeks,
      now,
    );
    expect(trend.buckets, hasLength(14));
    final day = trend.buckets[12];
    expect(day.start, DateTime(2026, 12, 22));
    expect((day.mildest, day.average, day.strongest), (2, 3.0, 4));
    expect(day.description, '2 entries, mild to severe');
    expect(trend.buckets.last.average, isNull);
  });

  test('an entry without a severity counts and draws no mark', () {
    final trend = SymptomTrend.build(
      entries([
        ['09:00, 22 December 2026', 'Tremor', ''],
      ]),
      TrendRange.twoWeeks,
      now,
    );
    expect(trend.isEmpty, isFalse);
    expect(trend.buckets[12].average, isNull);
    expect(trend.buckets[12].description, '1 entry');
  });

  test('weeks start on Monday and months on the first', () {
    final weeks = SymptomTrend.build([], TrendRange.threeMonths, now).buckets;
    expect(weeks, hasLength(13));
    expect(weeks.every((week) => week.start.weekday == 1), isTrue);
    expect(weeks.last.start, DateTime(2026, 12, 21));

    final months = SymptomTrend.build([], TrendRange.year, now).buckets;
    expect(months.first.start, DateTime(2026, 1));
    expect(months.last.end, DateTime(2027, 1));
  });

  test('the sentence says how many, how often, and how strong', () {
    final log = [
      ['09:00, 22 December 2026', 'Tremor', 'Moderate'],
      ['15:00, 22 December 2026', 'Tremor', 'Severe'],
      ['15:00, 20 December 2026', 'Stiffness', 'Moderate'],
      ['15:00, 1 October 2026', 'Stiffness', 'Mild'],
    ];
    String summary(TrendRange range) =>
        SymptomTrend.build(entries(log), range, now).summary;
    expect(
      summary(TrendRange.twoWeeks),
      'You logged 3 symptom entries on 2 of the past 14 days. Tremor was the '
      'most frequently recorded symptom, and the typical severity was '
      'moderate.',
    );
    // Tremor and stiffness tie, so neither one is named.
    expect(
      summary(TrendRange.threeMonths),
      'You logged 4 symptom entries in the past 3 months. The typical severity '
      'was moderate.',
    );
    expect(
      SymptomTrend.build(
        entries([log.first]),
        TrendRange.twoWeeks,
        now,
      ).summary,
      'You logged 1 symptom entry in the past 14 days, rated moderate.',
    );
    expect(
      SymptomTrend.build([], TrendRange.year, now).summary,
      'No symptoms logged in the past 12 months.',
    );
  });

  test('the chart opens on the shortest range that has an entry', () {
    TrendRange best(String time) => SymptomTrend.bestRange(
      entries([
        [time, 'Tremor', 'Mild'],
      ]),
      now,
    );
    expect(best('09:00, 20 December 2026'), TrendRange.twoWeeks);
    expect(best('09:00, 20 November 2026'), TrendRange.threeMonths);
    expect(best('09:00, 20 May 2026'), TrendRange.year);
  });
}
