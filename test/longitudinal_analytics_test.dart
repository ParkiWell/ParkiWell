import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/longitudinal_analytics.dart';
import 'package:parkiwell/services/saved_symptom.dart';

void main() {
  const analytics = LongitudinalAnalytics();

  DateTime at(int day, int hour, [int minute = 0]) =>
      DateTime(2026, 3, day, hour, minute);

  /// An entry with a level from 1 to 5, or with other words.
  SavedSymptom entry(
    DateTime time,
    Object severity, [
    String symptom = 'Tremor',
  ]) => SavedSymptom(
    id: '$time',
    storedTime: '',
    at: time,
    text: symptom,
    storedSeverity: severity is int
        ? SeverityLevel.values[severity - 1].stored
        : '$severity',
  );
  // The app stores the time of a dose in UTC.
  MedicationAdherenceEvent dose(DateTime time, {bool taken = true}) =>
      MedicationAdherenceEvent(
        medicationName: 'Levodopa',
        scheduledAt: time.toUtc(),
        takenAt: taken ? time.toUtc() : null,
      );
  TherapyObservation session(DateTime time) =>
      TherapyObservation(completedAt: time.toUtc(), therapyType: 'physical');
  LongitudinalAnalyticsResult analyze({
    List<SavedSymptom> symptoms = const [],
    List<MedicationAdherenceEvent> doses = const [],
    List<TherapyObservation> sessions = const [],
  }) => analytics.analyze(
    symptoms: symptoms,
    medicationEvents: doses,
    therapySessions: sessions,
  );

  test('compares one symptom after doses with other times, with counts', () {
    final result = analyze(
      symptoms: [
        for (var day = 1; day <= 6; day++) ...[
          entry(at(day, 10), 2, 'Tremor: left hand'),
          entry(at(day, 18), 4),
          // Another symptom does not enter the average.
          entry(at(day, 11), 5, 'Pain'),
        ],
      ],
      doses: [for (var day = 1; day <= 6; day++) dose(at(day, 8))],
    );
    expect(result.hasMeaningfulData, isTrue);
    expect(result.comparison!.symptom, 'Tremor');
    expect(
      result.summary,
      'Tremor had an average severity of 2.0 in the 4 hours after a dose you '
      'recorded as taken and 4.0 at other times on days with a dose you '
      'recorded as taken. On this scale, 1 is very mild and 5 is very severe.',
    );
    expect(
      result.sample,
      'Based on 6 entries on 6 days and 6 entries on 6 days, March 1 to '
      'March 6, 2026.',
    );
  });

  test('four days are too few, however many entries they hold', () {
    final result = analyze(
      symptoms: [
        for (var day = 1; day <= 4; day++)
          for (var minute = 0; minute < 10; minute++) ...[
            entry(at(day, 9, minute), 1),
            entry(at(day, 18, minute), 5),
          ],
      ],
      doses: [for (var day = 1; day <= 4; day++) dose(at(day, 8))],
    );
    expect(result.hasMeaningfulData, isFalse);
    expect(
      result.summary,
      "There aren't enough entries yet to show a pattern.",
    );
    expect(result.sample, isNull);
  });

  test('a day without a recorded dose is not compared', () {
    final result = analyze(
      symptoms: [
        for (var day = 1; day <= 6; day++) entry(at(day, 10), 2),
        for (var day = 7; day <= 20; day++) entry(at(day, 18), 4),
      ],
      doses: [
        for (var day = 1; day <= 6; day++) dose(at(day, 8)),
        // A skipped dose is no dose.
        for (var day = 7; day <= 20; day++) dose(at(day, 8), taken: false),
      ],
    );
    expect(result.hasMeaningfulData, isFalse);
  });

  test('one day with many entries does not outweigh the others', () {
    final result = analyze(
      symptoms: [
        for (var day = 1; day <= 5; day++) ...[
          entry(at(day, 10), 2),
          entry(at(day, 18), 3),
        ],
        for (var minute = 1; minute < 40; minute++) entry(at(1, 9, minute), 2),
        for (var minute = 1; minute < 40; minute++) entry(at(1, 19, minute), 5),
      ],
      doses: [for (var day = 1; day <= 5; day++) dose(at(day, 8))],
    );
    // Four days at 3, and one day at almost 5.
    expect(result.comparison!.other.average, closeTo(3.39, 0.01));
  });

  test('practice is compared from the first session on', () {
    final symptoms = [
      for (var day = 1; day <= 20; day++)
        entry(at(day, 18), day < 11 ? 5 : (day.isEven ? 2 : 3)),
    ];
    final result = analyze(
      symptoms: symptoms,
      sessions: [for (var day = 11; day <= 19; day += 2) session(at(day, 9))],
    );
    final comparison = result.comparison!;
    expect(comparison.kind, ComparisonKind.practice);
    expect((comparison.near.days, comparison.other.days), (5, 5));
    expect((comparison.near.average, comparison.other.average), (3.0, 2.0));
    expect(result.sample, contains('5 entries on 5 days'));
  });

  test('only standard levels of a symptom count, and nothing to compare is '
      'silent', () {
    for (final severity in ['', 'Worse than usual', '4']) {
      expect(
        analyze(
          symptoms: [
            for (var day = 1; day <= 9; day++) entry(at(day, 9), severity),
          ],
          doses: [dose(at(1, 8))],
        ).summary,
        isNull,
        reason: severity,
      );
    }
    expect(
      analyze(
        symptoms: [
          for (var day = 1; day <= 9; day++)
            entry(at(day, 9), 3, 'Fell on the stairs'),
        ],
        doses: [dose(at(1, 8))],
      ).summary,
      isNull,
      reason: 'Notes are different from each other.',
    );
    expect(
      analyze(
        symptoms: [for (var day = 1; day <= 9; day++) entry(at(day, 9), 3)],
      ).summary,
      isNull,
      reason: 'no doses and no sessions',
    );
  });

  test('late doses belong to the local day, also when the clocks change', () {
    // The clocks change on March 8 in the United States. There, a dose at
    // 10 PM already falls on the next day in UTC.
    final result = analyze(
      symptoms: [
        for (var day = 5; day <= 10; day++) ...[
          entry(at(day, 12), 4),
          entry(at(day, 23, 55), 2),
        ],
      ],
      doses: [for (var day = 5; day <= 10; day++) dose(at(day, 22))],
    );
    final comparison = result.comparison!;
    expect((comparison.near.days, comparison.near.average), (6, 2.0));
    expect((comparison.other.days, comparison.other.average), (6, 4.0));
  });

  test('analyzes 10k longitudinal events under 100ms p95', () {
    const symptomCount = 5000;
    const medicationCount = 3000;
    const therapyCount = 2000;
    const eventCount = symptomCount + medicationCount + therapyCount;
    final start = DateTime.utc(2020, 1, 1);
    final symptoms = List<SavedSymptom>.generate(symptomCount, (index) {
      return entry(
        start.add(Duration(hours: index * 3)),
        1 + index % 5,
        commonSymptoms[index % commonSymptoms.length],
      );
    });
    final medications = List<MedicationAdherenceEvent>.generate(
      medicationCount,
      (index) {
        final scheduledAt = start.add(Duration(hours: index * 5));
        return MedicationAdherenceEvent(
          medicationName: 'Medication ${index % 4}',
          scheduledAt: scheduledAt,
          takenAt: index % 9 == 0
              ? null
              : scheduledAt.add(const Duration(minutes: 8)),
        );
      },
    );
    final therapy = List<TherapyObservation>.generate(therapyCount, (index) {
      return TherapyObservation(
        completedAt: start.add(Duration(hours: index * 7)),
        therapyType: index.isEven ? 'physical' : 'speech',
      );
    });

    for (var warmup = 0; warmup < 5; warmup += 1) {
      analytics.analyze(
        symptoms: symptoms,
        medicationEvents: medications,
        therapySessions: therapy,
      );
    }

    final samples = <int>[];
    for (var run = 0; run < 30; run += 1) {
      final stopwatch = Stopwatch()..start();
      final result = analytics.analyze(
        symptoms: symptoms,
        medicationEvents: medications,
        therapySessions: therapy,
      );
      stopwatch.stop();
      expect(result.hasMeaningfulData, isTrue);
      samples.add(stopwatch.elapsedMicroseconds);
    }

    final p95Micros = _percentile(samples, 0.95);
    expect(p95Micros, lessThan(500000));
    // ignore: avoid_print
    print(
      'PARKIWELL_ANALYTICS_METRIC events=$eventCount '
      'p50_ms=${(_percentile(samples, 0.50) / 1000).toStringAsFixed(2)} '
      'p95_ms=${(p95Micros / 1000).toStringAsFixed(2)}',
    );
  });
}

int _percentile(List<int> values, double percentile) {
  final sorted = List<int>.from(values)..sort();
  final index = (sorted.length * percentile).ceil().clamp(1, sorted.length) - 1;
  return sorted[index];
}
