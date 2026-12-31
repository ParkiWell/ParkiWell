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
      ('Entries', '4 on 1 day'),
      ('Severity', 'Very mild to very severe'),
      ('In your own words', '2 entries'),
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
      expect((result.total, result.days), (3, 2));
      expect(result.previous, 'No entries');
      expect(result.symptoms, [
        (name: 'Tremor', count: 2),
        (name: 'Stiffness', count: 1),
      ]);
      // The chart leaves out the very mild stiffness.
      expect(result.symptom, 'Tremor');
      expect(result.symptomFacts, [
        ('Entries', '2 on 1 day'),
        ('Severity', 'Moderate to severe'),
        ('Previous 14 days', 'No entries'),
      ]);
      expect(result.buckets.map((bucket) => bucket.count).toSet(), {0, 2});
    });

    test('notes without a symptom are no symptom', () {
      final alone = trend([
        ['09:00, 20 December 2026', 'Fell on the stairs', 'Severe'],
        ['10:00, 20 December 2026', 'Fell on the stairs', 'Severe'],
      ]);
      expect(alone.symptoms, [(name: otherNotes, count: 2)]);
      expect((alone.total, alone.days), (2, 1));

      final mixed = trend([
        ['09:00, 20 December 2026', 'Fell on the stairs', 'Severe'],
        ['10:00, 20 December 2026', 'Slept badly', 'Severe'],
        ['11:00, 20 December 2026', 'Tired after lunch', 'Severe'],
        ['12:00, 20 December 2026', 'Tremor: left', 'Mild'],
        ['13:00, 20 December 2026', 'Tremor', 'Mild'],
      ]);
      expect(mixed.symptom, 'Tremor', reason: 'A symptom leads the chart.');
      expect(mixed.symptoms.last, (name: otherNotes, count: 3));
      expect((mixed.total, mixed.days), (5, 1));
    });

    test('a severity in own words is no missing one', () {
      List<(String, String)> facts(List<String> severities) => trend([
        for (final severity in severities)
          ['09:00, 20 December 2026', 'Tremor', severity],
      ]).symptomFacts;
      expect(facts(['', '']).skip(1), [('Severity', 'Not rated')]);
      expect(facts(['', 'Worse']).skip(1), [
        ('In your own words', '1 entry'),
        ('Not rated', '1 entry'),
      ]);
      expect(facts(['', 'Mild']).skip(1), [
        ('Severity', 'Mild'),
        ('Not rated', '1 entry'),
      ]);
    });

    test('the latest symptom leads among those with the same count', () {
      expect(
        trend([
          ['09:00, 20 December 2026', 'Tremor', 'Mild'],
          ['09:00, 21 December 2026', 'Pain', 'Mild'],
        ]).symptoms.map((symptom) => symptom.name),
        ['Pain', 'Tremor'],
      );
    });

    test('one entry is one', () {
      final result = trend([
        ['09:00, 20 December 2026', 'Tremor', 'Moderate'],
      ]);
      expect((result.total, result.days, result.previous), (1, 1, null));
      expect(result.symptomFacts, [('Entries', '1'), ('Severity', 'Moderate')]);
    });

    test('a period without entries says so', () {
      final result = trend([
        ['09:00, 1 October 2026', 'Tremor', 'Moderate'],
      ]);
      expect(result.isEmpty, isTrue);
      expect((result.total, result.days), (0, 0));
      expect(result.previous, 'No entries');
    });

    test('the period before is as long as this one', () {
      // The 30 days are November 24 to December 23.
      final result = SymptomTrend.build(
        entries([
          ['09:00, 24 November 2026', 'Tremor', 'Mild'],
          ['09:00, 23 November 2026', 'Tremor', 'Mild'],
          ['09:00, 25 October 2026', 'Tremor', 'Mild'],
          ['09:00, 24 October 2026', 'Tremor', 'Mild'],
        ]),
        TrendRange.month,
        now,
      );
      expect(result.symptomFacts.last, ('Previous 30 days', '2 entries'));
      // The same count twice would tell nothing.
      expect(result.previous, isNull);
      for (final range in TrendRange.values) {
        if (range == TrendRange.year) continue;
        final start = range.startAt(now);
        final days = DateTime(2026, 12, 24).difference(start).inHours / 24;
        expect(
          start.difference(range.previousStartAt(now)).inHours / 24,
          closeTo(days, 0.1),
        );
      }
    });

    test('twelve whole months stand before the last twelve', () {
      // On the first of a month, the last 12 months have only 335 days.
      for (final now in [DateTime(2026, 12, 1, 12), DateTime(2026, 12, 31)]) {
        expect(TrendRange.year.startAt(now), DateTime(2026));
        expect(TrendRange.year.previousStartAt(now), DateTime(2025));
        final result = SymptomTrend.build(
          entries([
            ['09:00, 20 November 2026', 'Tremor', 'Mild'],
            for (final day in [5, 6, 7])
              ['09:00, $day January 2025', 'Tremor', 'Severe'],
            ['09:00, 31 December 2024', 'Tremor', 'Mild'],
          ]),
          TrendRange.year,
          now,
        );
        expect(result.symptomFacts.last, (
          'Previous 12 months',
          '3 entries, most often severe',
        ));
      }
      expect(
        TrendRange.year.previousStartAt(DateTime(2027, 3, 31)),
        DateTime(2025, 4),
      );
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

  group('the two periods', () {
    /// The last 30 days are November 24 to December 23, and the 30 days before
    /// them October 25 to November 23.
    SymptomTrend month({
      required List<String> ratings,
      List<String> before = const [],
      List<List<String>> others = const [],
      String firstEntry = '09:00, 1 October 2026',
    }) => SymptomTrend.build(
      entries([
        for (final (index, rating) in ratings.indexed)
          ['09:00, ${1 + index} December 2026', 'Tremor', rating],
        for (final (index, rating) in before.indexed)
          ['09:00, ${1 + index} November 2026', 'Tremor', rating],
        ...others,
        [firstEntry, 'Tremor', 'Very Severe'],
      ]),
      TrendRange.month,
      now,
      symptom: 'Tremor',
    );

    test('each have their most frequent rating, and no judgment', () {
      final facts = month(
        ratings: ['Mild', 'Mild', 'Severe', 'Mild'],
        before: ['Moderate', 'Mild', 'Moderate', 'Severe', 'Moderate', 'Mild'],
      ).symptomFacts;
      expect(facts, [
        ('Entries', '4 on 4 days'),
        ('Severity', 'Mild to severe'),
        ('Most often', 'Mild'),
        ('Previous 30 days', '6 entries, most often moderate'),
      ]);
      expect(
        facts.join(' ').toLowerCase(),
        isNot(matches('better|worse|improved|trend')),
      );
    });

    test('with fewer than three ratings have only a number of entries', () {
      expect(
        month(
          ratings: ['Mild', 'Severe'],
          before: ['Moderate', 'Moderate'],
        ).symptomFacts,
        [
          ('Entries', '2 on 2 days'),
          ('Severity', 'Mild to severe'),
          ('Previous 30 days', '2 entries'),
        ],
      );
      // Entries without a level do not add up to three.
      expect(
        month(
          ratings: ['Mild', 'Severe', '', 'Worse than usual', '4'],
          before: ['Moderate', 'Moderate', '', 'Terrible', ''],
        ).symptomFacts,
        [
          ('Entries', '5 on 5 days'),
          ('Severity', 'Mild to severe'),
          ('In your own words', '2 entries'),
          ('Not rated', '1 entry'),
          ('Previous 30 days', '5 entries'),
        ],
      );
    });

    test('count only the levels among other entries', () {
      expect(
        month(
          ratings: ['Mild', 'Mild', 'Severe', '', '', '', 'Bad', 'Bad', 'Bad'],
          before: ['Severe', 'Severe', 'Mild', '', '', '', ''],
        ).symptomFacts,
        containsAllInOrder([
          ('Most often', 'Mild'),
          // Nothing else says that most of these have no rating.
          ('Previous 30 days', '7 entries, 3 rated, most often severe'),
        ]),
      );
    });

    test('name both ratings of a tie, the milder first, and no three', () {
      expect(
        month(
          ratings: ['Severe', 'Mild', 'Severe', 'Mild', 'Moderate'],
          before: ['Very Severe', 'Moderate', 'Very Severe', 'Moderate'],
        ).symptomFacts,
        containsAllInOrder([
          ('Most often', 'Mild or severe'),
          ('Previous 30 days', '4 entries, most often moderate or very severe'),
        ]),
      );
      expect(
        month(
          ratings: ['Severe', 'Mild', 'Moderate'],
          before: ['Severe', 'Mild', 'Moderate'],
        ).symptomFacts,
        [
          ('Entries', '3 on 3 days'),
          ('Severity', 'Mild to severe'),
          ('Previous 30 days', '3 entries'),
        ],
      );
    });

    test('do not say one single level twice', () {
      expect(
        month(
          ratings: ['Mild', 'Mild', 'Mild'],
          before: ['Moderate', 'Moderate', 'Moderate'],
        ).symptomFacts,
        [
          ('Entries', '3 on 3 days'),
          ('Severity', 'Mild'),
          ('Previous 30 days', '3 entries, most often moderate'),
        ],
      );
    });

    test('are about one symptom, beside the number of all entries', () {
      final result = month(
        ratings: ['Mild', 'Mild', 'Mild'],
        before: ['Mild', 'Mild', 'Mild'],
        others: [
          for (final day in [1, 2, 3, 4])
            ['12:00, $day November 2026', 'Pain', 'Very Severe'],
        ],
      );
      expect(result.previous, '7 entries');
      expect(result.symptomFacts.last, (
        'Previous 30 days',
        '3 entries, most often mild',
      ));
    });

    test('give notes without a symptom no rating', () {
      final result = SymptomTrend.build(
        entries([
          for (final day in [1, 2, 3])
            ['09:00, $day December 2026', 'Fell on the stairs', 'Mild'],
          ['10:00, 3 December 2026', 'Slept badly', 'Severe'],
          for (final day in [1, 2, 3])
            ['09:00, $day November 2026', 'Slept badly', 'Severe'],
          ['09:00, 1 October 2026', 'Tremor', 'Mild'],
        ]),
        TrendRange.month,
        now,
      );
      expect(result.symptom, otherNotes);
      expect(result.symptomFacts, [
        ('Entries', '4 on 3 days'),
        ('Severity', 'Mild to severe'),
        ('Previous 30 days', '3 entries'),
      ]);
    });

    test('are compared only when the records cover both in full', () {
      // The records of the first weeks begin in the middle of the period
      // before, on its second day, or on its first one.
      for (final (first, isCovered) in [
        ('09:00, 10 November 2026', false),
        ('00:00, 26 October 2026', false),
        ('23:59, 25 October 2026', true),
        ('09:00, 24 October 2026', true),
      ]) {
        final result = month(
          ratings: ['Mild', 'Mild', 'Severe'],
          before: ['Moderate', 'Moderate', 'Moderate'],
          firstEntry: first,
          others: [
            ['12:00, 1 December 2026', 'Pain', 'Mild'],
          ],
        );
        expect(result.previous, isCovered ? isNotNull : isNull, reason: first);
        expect(
          result.symptomFacts.last.$1,
          isCovered ? 'Previous 30 days' : 'Most often',
          reason: first,
        );
        expect(result.symptomFacts, contains(('Most often', 'Mild')));
      }
    });

    test('need records of any symptom, and a readable time', () {
      List<(String, String)> facts(List<String> earlier) => SymptomTrend.build(
        entries([
          ['09:00, 20 December 2026', 'Tremor', 'Mild'],
          earlier,
        ]),
        TrendRange.month,
        now,
      ).symptomFacts;
      expect(facts(['09:00, 1 October 2026', 'Pain', 'Mild']).last, (
        'Previous 30 days',
        'No entries',
      ));
      expect(facts(['last year', 'Tremor', 'Mild']), [
        ('Entries', '1'),
        ('Severity', 'Mild'),
      ]);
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
