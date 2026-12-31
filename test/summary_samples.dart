import 'dart:math';

import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/summary/health_summary.dart';

/// Made-up records with the proportions of `tool/demo_app.dart`.
class Samples {
  Samples(this.now, {required int days, this.entriesPerDay = 1.0}) {
    final random = Random(7);
    final today = DateTime(now.year, now.month, now.day);
    final change = today.subtract(Duration(days: days ~/ 3));
    final start = today.subtract(Duration(days: days + 5));
    schedule = [
      MedicationRow.of(
        name: 'Carbidopa-Levodopa',
        details: '25-100 mg, 1 tablet',
        days: 'Everyday',
        times: '07:00,11:00,15:00,19:00',
        startsAt: start,
        earlier: [
          if (days > 40)
            (until: change, days: 'Everyday', times: '07:00,13:00,19:00'),
        ],
      ),
      MedicationRow.of(
        name: 'Rasagiline',
        details: '1 mg with breakfast',
        days: 'Everyday',
        times: '08:00',
        startsAt: start,
      ),
      MedicationRow.of(
        name: 'Vitamin D',
        details: '1000 IU',
        days: 'Every Monday, Wednesday, Friday',
        times: '08:00',
        startsAt: start,
      ),
      MedicationRow.of(
        name: 'Acetaminophen',
        details: '500 mg for pain',
        days: MedicationRow.asNeeded,
        times: '',
        startsAt: start,
      ),
    ];
    var count = 0;
    void takeNow(String id, String name, DateTime at) {
      if (at.isAfter(now)) return;
      final taken = at.add(const Duration(milliseconds: 1));
      events.add({
        'id': 'e${count++}',
        'schedule_id': id,
        'medication_name': name,
        'scheduled_at': taken.toUtc().toIso8601String(),
        'taken_at': taken.toUtc().toIso8601String(),
        'status': 'taken',
      });
    }

    void dose(String id, String name, DateTime slot) {
      final chance = random.nextInt(24);
      if (slot.isAfter(now) || chance == 0) return;
      final skipped = chance == 1;
      final taken = slot.add(Duration(minutes: random.nextInt(35) - 5));
      events.add({
        'id': 'e${count++}',
        'schedule_id': id,
        'medication_name': name,
        'scheduled_at': slot.toUtc().toIso8601String(),
        'scheduled_local': slot.toIso8601String(),
        'taken_at': skipped
            ? null
            : (taken.isAfter(now) ? now : taken).toUtc().toIso8601String(),
        'status': skipped ? 'skipped' : 'taken',
      });
    }

    const names = [
      'Tremor',
      'Stiffness',
      'Slowness',
      'Tiredness',
      'Balance',
      'Freezing',
      'Handwriting',
      'Sleep',
    ];
    const notes = [
      'Left hand, while holding a cup',
      'After a short night',
      'Got better an hour after the morning dose',
      'Dr. Peña asked me to watch this in the evenings, mostly after dinner '
          'when I sit down to read',
      'Better today',
    ];
    for (var offset = days - 1; offset >= 0; offset--) {
      final day = DateTime(now.year, now.month, now.day - offset);
      DateTime at(int hour, [int minute = 0]) =>
          DateTime(day.year, day.month, day.day, hour, minute);
      final earlier = days > 40 && day.isBefore(change);
      for (final hour in earlier ? [7, 13, 19] : [7, 11, 15, 19]) {
        dose('a', 'Carbidopa-Levodopa', at(hour));
      }
      dose('b', 'Rasagiline', at(8));
      if (day.weekday.isOdd && day.weekday < 6) dose('c', 'Vitamin D', at(8));
      // A dose outside the schedule.
      if (random.nextInt(18) == 0) {
        takeNow('a', 'Carbidopa-Levodopa', at(21, 40));
      }
      if (offset % 3 == 2) takeNow('d', 'Acetaminophen', at(13, offset % 50));
      var occasions = entriesPerDay.floor();
      if (random.nextDouble() < entriesPerDay - occasions) occasions++;
      final hours = {
        for (var i = 0; i < occasions; i++) 8 + random.nextInt(13),
      }.toList()..sort();
      for (final hour in hours) {
        final time = at(hour, random.nextInt(60));
        if (time.isAfter(now)) continue;
        final together = 1 + (random.nextInt(3) == 0 ? random.nextInt(3) : 0);
        final first = random.nextInt(names.length);
        for (var i = 0; i < together; i++) {
          final kind = random.nextInt(14);
          symptoms.add(
            SummarySymptom(
              at: time,
              name: random.nextInt(40) == 0
                  ? null
                  : names[(first + i * (1 + first % 3)) % names.length],
              severity: switch (kind) {
                0 => const NotRated(),
                1 => const OwnWords('worse than last week'),
                _ => StandardSeverity(
                  SeverityLevel.values[min(4, random.nextInt(3) + kind ~/ 10)],
                ),
              },
              note: random.nextInt(5) == 0
                  ? notes[random.nextInt(notes.length)]
                  : null,
            ),
          );
        }
      }
      if (random.nextInt(10) < 6 && at(17).isBefore(now)) {
        final (title, kind) = const [
          ('Seated arm raise', 'Motion Coach exercise'),
          ('Morning mobility', 'Motion Coach routine'),
          ('Daily movement routine', 'Movement video'),
          ('Speak loudly', 'Speech video'),
          ('Walk in the park', 'Other movement'),
        ][random.nextInt(5)];
        final time = at(16, random.nextInt(60));
        sessions.add((at: time, title: title, kind: kind));
        if (kind == 'Motion Coach exercise') {
          final isDateKnown = random.nextInt(9) > 0;
          final repetitions = 5 + random.nextInt(8);
          results.add(
            SummaryResult(
              at: time,
              isDateKnown: isDateKnown,
              title: title,
              repetitions: repetitions,
              score: random.nextInt(8) == 0 ? null : 60 + random.nextInt(35),
              ranges: [
                for (var i = 0; i < repetitions; i++) 60.0 + (i * 7) % 11,
              ],
            ),
          );
        }
      }
    }
  }

  final DateTime now;
  final double entriesPerDay;
  late final List<MedicationRow> schedule;
  final List<Map<String, dynamic>> events = [];
  final List<SummarySymptom> symptoms = [];
  final List<SummarySession> sessions = [];
  final List<SummaryResult> results = [];

  int get records => events.length + symptoms.length + sessions.length;

  /// Everything of [period]. Tests take the parts that they need with
  /// [HealthSummary.only].
  HealthSummary summary(SummaryPeriod period, {String name = 'Jordan Lee'}) =>
      HealthSummary(
        period: period,
        createdAt: now,
        is24Hour: false,
        name: name,
        symptoms: [
          for (final entry in symptoms)
            if (period.contains(entry.at)) entry,
        ],
        includesNotes: true,
        medications: readDoses(
          schedule: schedule,
          scheduleIds: const ['a', 'b', 'c', 'd'],
          log: DoseLog.read(events),
          period: period,
          now: now,
        ),
        schedules: const [
          (
            name: 'Carbidopa-Levodopa',
            details: '25-100 mg, 1 tablet',
            schedules: ['Every day at 7:00 AM, 11:00 AM, 3:00 PM, and 7:00 PM'],
          ),
          (
            name: 'Rasagiline',
            details: '1 mg with breakfast',
            schedules: ['Every day at 8:00 AM'],
          ),
          (
            name: 'Vitamin D',
            details: '1000 IU',
            schedules: ['Monday, Wednesday, and Friday at 8:00 AM'],
          ),
          (
            name: 'Acetaminophen',
            details: '500 mg for pain',
            schedules: ['As needed'],
          ),
        ],
        sessions: [
          for (final item in sessions)
            if (period.contains(item.at)) item,
        ],
        results: [
          for (final item in results)
            if (period.contains(item.at)) item,
        ],
      );
}

/// The parts that are on at first.
final Set<SummaryPart> usualParts = {
  for (final part in SummaryPart.values)
    if (part.isOnAtFirst) part,
};
