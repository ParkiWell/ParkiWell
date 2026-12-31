import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/saved_symptom.dart' show otherNotes;
import 'package:parkiwell/services/symptom_trend.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/utils/date_words.dart';

import 'symptoms.dart';

void main() {
  final now = DateTime(2026, 12, 23, 12);

  const entries = symptomsOf;

  test('only standard levels are drawn, and unreadable times are left out', () {
    final trend = SymptomTrend.build(
      entries([
        ['09:00, 23 December 2026', 'Tremor', 'Very Severe'],
        ['08:00, 23 December 2026', 'Tremor', 'very mild'],
        ['07:00, 23 December 2026', 'Tremor', 'unknown'],
        ['06:00, 23 December 2026', 'Tremor', '4'],
        ['yesterday', 'Tremor', 'Mild'],
      ]),
      TrendRange.twoWeeks,
      now,
    );
    final day = trend.buckets.last;
    expect((trend.total, day.count), (4, 4));
    expect((day.mildest, day.average, day.strongest), (1, 3.0, 5));
    expect(day.description, '4 entries, 2 rated: very mild to very severe');
    expect(trend.symptomFacts, [
      '4 entries on 1 day',
      'Severity: Very mild to very severe',
      '2 entries in your own words',
    ]);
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
    // The period has 90 days, so its first week can be shorter.
    expect(
      DateUtils.addDaysToDate(weeks.first.start, 89),
      DateUtils.dateOnly(now),
    );
    expect(weeks.skip(1).every((week) => week.start.weekday == 1), isTrue);
    for (final (index, week) in weeks.indexed.skip(1)) {
      expect(week.start, weeks[index - 1].end);
    }
    expect(weeks.last.start, DateTime(2026, 12, 21));

    final months = SymptomTrend.build([], TrendRange.year, now).buckets;
    expect(months.first.start, DateTime(2026, 1));
    expect(months.last.end, DateTime(2027, 1));
  });

  group('the facts', () {
    SymptomTrend trend(List<List<String>> log, [String? symptom]) =>
        SymptomTrend.build(
          entries(log),
          TrendRange.twoWeeks,
          now,
          symptom: symptom,
        );

    test('they give the entries, the days, and the leading symptom', () {
      final result = trend([
        ['09:00, 22 December 2026', 'Tremor', 'Moderate'],
        ['15:00, 22 December 2026', 'Tremor', 'Severe'],
        ['15:00, 20 December 2026', 'Stiffness', 'Very mild'],
        ['15:00, 1 October 2026', 'Stiffness', 'Mild'],
        ['16:00, 1 October 2026', 'Stiffness', 'Mild'],
      ]);
      expect(result.facts, [
        '3 symptom entries',
        'Symptoms recorded on 2 days',
        'No entries in the 14 days before that',
        'Most recorded symptom: Tremor, 2 entries',
      ]);
      // The chart leaves out the very mild stiffness.
      expect(result.symptom, 'Tremor');
      expect(result.symptomFacts, [
        '2 entries on 1 day',
        'Severity: Moderate to severe',
        'No entries in the 14 days before that',
      ]);
      expect(result.buckets.map((bucket) => bucket.count).toSet(), {0, 2});
    });

    test('notes without a symptom are no symptom', () {
      final alone = trend([
        ['09:00, 20 December 2026', 'Fell on the stairs', 'Severe'],
        ['10:00, 20 December 2026', 'Fell on the stairs', 'Severe'],
      ]);
      expect(alone.symptoms, [(name: otherNotes, count: 2)]);
      expect(alone.facts, ['2 symptom entries', 'Symptoms recorded on 1 day']);

      final mixed = trend([
        ['09:00, 20 December 2026', 'Fell on the stairs', 'Severe'],
        ['10:00, 20 December 2026', 'Slept badly', 'Severe'],
        ['11:00, 20 December 2026', 'Tired after lunch', 'Severe'],
        ['12:00, 20 December 2026', 'Tremor: left', 'Mild'],
        ['13:00, 20 December 2026', 'Tremor', 'Mild'],
      ]);
      expect(mixed.symptom, 'Tremor', reason: 'A symptom leads the chart.');
      expect(mixed.symptoms.last, (name: otherNotes, count: 3));
      expect(mixed.facts, ['5 symptom entries', 'Symptoms recorded on 1 day']);
    });

    test('a severity in own words is no missing one', () {
      List<String> facts(List<String> severities) => trend([
        for (final severity in severities)
          ['09:00, 20 December 2026', 'Tremor', severity],
      ]).symptomFacts;
      expect(facts(['', '']).skip(1), ['Severity: Not rated']);
      expect(facts(['', 'Worse']).skip(1), [
        '1 entry in your own words',
        '1 entry not rated',
      ]);
      expect(facts(['', 'Mild']).skip(1), [
        'Severity: Mild',
        '1 entry not rated',
      ]);
    });

    test('a tie names both symptoms, and no three', () {
      List<List<String>> twice(List<String> names) => [
        for (final name in names)
          for (final day in [20, 21])
            ['09:00, $day December 2026', name, 'Mild'],
      ];
      expect(
        trend(twice(['Tremor', 'Pain'])).facts.last,
        'Most recorded symptoms: Pain and Tremor, 2 entries each',
      );
      expect(
        trend(twice(['Tremor', 'Pain', 'Mood'])).facts.last,
        'Symptoms recorded on 2 days',
      );
    });

    test('no symptom leads when each one was recorded once', () {
      expect(
        trend([
          ['09:00, 20 December 2026', 'Tremor', 'Mild'],
          ['09:00, 21 December 2026', 'Pain', 'Mild'],
        ]).facts,
        ['2 symptom entries', 'Symptoms recorded on 2 days'],
      );
    });

    test('one entry has its date', () {
      final result = trend([
        ['09:00, 20 December 2026', 'Tremor', 'Moderate'],
      ]);
      expect(result.facts, [
        '1 symptom entry',
        'Recorded on December 20',
        'Symptom: Tremor',
      ]);
      expect(result.symptomFacts, ['1 entry', 'Severity: Moderate']);
    });

    test('a period without entries says so', () {
      final result = trend([
        ['09:00, 1 October 2026', 'Tremor', 'Moderate'],
      ]);
      expect(result.isEmpty, isTrue);
      expect(result.facts, [
        'No symptom entries in this period',
        'No entries in the 14 days before that',
      ]);
    });

    test('the period before is as long as this one', () {
      List<String> month(List<List<String>> log) =>
          SymptomTrend.build(entries(log), TrendRange.month, now).facts;
      // The 30 days are November 24 to December 23.
      expect(
        month([
          ['09:00, 24 November 2026', 'Tremor', 'Mild'],
          ['09:00, 23 November 2026', 'Tremor', 'Mild'],
          ['09:00, 25 October 2026', 'Tremor', 'Mild'],
          ['09:00, 24 October 2026', 'Tremor', 'Mild'],
        ]),
        contains('2 entries in the 30 days before that'),
      );
      // Someone who has just begun has no earlier period to compare with.
      expect(
        month([
          ['09:00, 20 December 2026', 'Tremor', 'Mild'],
        ]).join(),
        isNot(contains('before')),
      );
      for (final range in TrendRange.values) {
        final start = range.startAt(now);
        final days = DateTime(2026, 12, 24).difference(start).inHours / 24;
        expect(
          start.difference(range.previousStartAt(now)).inHours / 24,
          closeTo(days, 0.1),
        );
      }
    });

    test('a symptom that was asked for stays when it has no entries', () {
      final result = trend([
        ['09:00, 20 December 2026', 'Tremor', 'Moderate'],
      ], 'Pain');
      expect(result.symptom, 'Pain');
      expect(result.symptomFacts, isEmpty);
      expect(result.hasSeverity, isFalse);
      expect(result.isEmpty, isFalse);
    });
  });

  test('entries around midnight stay on their own local day', () {
    final trend = SymptomTrend.build(
      entries([
        ['23:59, 9 December 2026', 'Tremor', 'Mild'],
        ['00:00, 10 December 2026', 'Tremor', 'Mild'],
        ['23:59, 22 December 2026', 'Tremor', 'Mild'],
        ['00:00, 23 December 2026', 'Tremor', 'Mild'],
      ]),
      TrendRange.twoWeeks,
      now,
    );
    expect(trend.total, 3, reason: 'December 9 is before the 14 days');
    expect(trend.buckets.first.count, 1);
    expect(trend.buckets[12].count, 1);
    expect(trend.buckets[13].count, 1);
  });

  // The clocks change on March 8 and November 1, 2026 in the United States,
  // and on March 29 and October 25 in Europe.
  for (final change in [(3, 8), (3, 29), (10, 25), (11, 1)]) {
    test('days keep their midnights when the clocks change: $change', () {
      final (month, day) = change;
      final after = DateTime(2026, month, day + 1, 12);
      String at(String time, int offset) {
        final date = DateTime(2026, month, day + offset);
        return '$time, ${date.day} '
            '${logMonthNames[date.month - 1]} ${date.year}';
      }

      final log = [
        [at('23:59', -1), 'Tremor', 'Mild'],
        [at('00:00', 0), 'Tremor', 'Mild'],
        [at('03:30', 0), 'Tremor', 'Mild'],
        [at('23:59', 0), 'Tremor', 'Mild'],
        [at('00:00', 1), 'Tremor', 'Mild'],
      ];
      final trend = SymptomTrend.build(
        entries(log),
        TrendRange.twoWeeks,
        after,
      );
      expect(trend.buckets.every((bucket) => bucket.start.hour == 0), isTrue);
      expect(
        [for (final bucket in trend.buckets.skip(11)) bucket.count],
        [1, 3, 1],
      );
      // Home counts the same entry as one of today.
      final plan = TodayPlan.build(
        schedule: const [],
        scheduleIds: const [],
        doses: DoseLog.empty,
        symptoms: entries(log),
        recoverySessions: const [],
        movementGoal: 0,
        speechGoal: 0,
        now: after,
      );
      expect(plan.symptoms, hasLength(trend.buckets.last.count));
    });
  }

  test('the chart opens on the shortest range that has an entry', () {
    TrendRange best(String time) => SymptomTrend.bestRange(
      entries([
        [time, 'Tremor', 'Mild'],
      ]),
      now,
    );
    expect(best('09:00, 20 December 2026'), TrendRange.twoWeeks);
    expect(best('09:00, 30 November 2026'), TrendRange.month);
    expect(best('09:00, 20 November 2026'), TrendRange.threeMonths);
    expect(best('09:00, 20 May 2026'), TrendRange.year);
  });
}
