import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/home/dose_words.dart';
import 'package:parkiwell/services/saved_symptom.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/utils/words.dart';

import 'symptoms.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('symptoms', () {
    testWidgets('times follow the clock setting of the device', (tester) async {
      for (final is24Hour in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(alwaysUse24HourFormat: is24Hour),
              child: Builder(
                builder: (context) {
                  for (final hour in [0, 7, 12, 19]) {
                    final time = DateTime(2026, 3, 9, hour, 5);
                    // The format of the framework, on one line.
                    expect(
                      clockTime(context, time),
                      TimeOfDay.fromDateTime(
                        time,
                      ).format(context).replaceFirst(' ', '\u00A0'),
                    );
                  }
                  return Text(clockTime(context, DateTime(2026, 3, 9, 19, 29)));
                },
              ),
            ),
          ),
        );
        expect(find.text(is24Hour ? '19:29' : '7:29\u00A0PM'), findsOneWidget);
      }
    });

    test('a chosen symptom and a note survive the trip through one text', () {
      expect(composeSymptom('Tremor', ''), 'Tremor');
      expect(composeSymptom('Tremor', ' left hand '), 'Tremor: left hand');
      expect(composeSymptom(null, 'Felt dizzy'), 'Felt dizzy');
      expect(splitSymptom('Tremor: left: hand'), (
        symptom: 'Tremor',
        note: 'left: hand',
      ));
      expect(splitSymptom('Tremors at night'), (
        symptom: null,
        note: 'Tremors at night',
      ));
    });

    test('the five stored severities keep their exact spelling', () {
      expect(
        [for (final item in SeverityLevel.values) item.stored],
        ['Very Mild', 'Mild', 'Moderate', 'Severe', 'Very Severe'],
      );
    });

    test('a stored severity is a level, own words, or not rated', () {
      Severity read(String text) => Severity.read(text);
      expect(read(' very severe').level, SeverityLevel.verySevere);
      expect(read('VERY MILD'), read('Very Mild'));
      expect((read('mild').label, read('mild').phrase), ('Mild', 'mild'));

      final own = read(' Worse than usual ');
      expect(own, isA<OwnWords>());
      expect((own.level, own.stored), (null, 'Worse than usual'));
      expect(own.label, '“Worse than usual”');
      expect(own.phrase, '“Worse than usual”');

      for (final empty in ['', '  ']) {
        final none = read(empty);
        expect(none, isA<NotRated>());
        expect((none.level, none.stored), (null, ''));
        expect((none.label, none.phrase), ('Not rated', 'not rated'));
      }
    });

    test('a number alone is no level', () {
      // Nobody knows whether "4" was 4 of 5 or 4 of 10.
      for (final number in ['1', '4', '9', '2.5']) {
        expect(Severity.read(number), isA<OwnWords>(), reason: number);
        expect(Severity.isOnlyNumber(number), isTrue, reason: number);
      }
      expect(Severity.isOnlyNumber('About 6 of 10'), isFalse);
      expect(Severity.isOnlyNumber(''), isFalse);
    });

    test('an entry without a symptom is counted with the other notes', () {
      SavedSymptom entry(String text) => SavedSymptom.read('a', ['', text, '']);
      final note = entry('Fell on the stairs');
      expect((note.symptom, note.title), (null, 'Fell on the stairs'));
      expect((note.countedAs, note.note), (otherNotes, null));
      final tremor = entry('Tremor: left hand');
      expect((tremor.countedAs, tremor.title), ('Tremor', 'Tremor'));
      expect(tremor.note, 'left hand');
    });

    test('entries with one time belong together, in the order of the form', () {
      final groups = groupByTime(
        symptomsOf([
          ['09:15, 30 December 2026', 'Tiredness', 'Mild'],
          ['09:15, 30 December 2026', 'Fell on the stairs', ''],
          ['09:15, 30 December 2026', 'Tremor', ''],
          ['09:14, 30 December 2026', 'Tremor', 'Mild'],
          ['some time', 'Pain', 'Mild'],
          ['some time', 'Mood', 'Mild'],
        ]),
      );
      expect(
        [
          for (final group in groups)
            (
              group.at?.minute,
              [for (final entry in group.entries) entry.title],
            ),
        ].toString(),
        [
          (15, ['Tremor', 'Tiredness', 'Fell on the stairs']),
          (14, ['Tremor']),
          // Two unreadable times say nothing about each other.
          (null, ['Pain']),
          (null, ['Mood']),
        ].toString(),
      );
    });

    test('entries group by day', () {
      SavedSymptom entry(DateTime? at) => SavedSymptom(
        id: '$at',
        storedTime: '',
        at: at,
        text: 'Tremor',
        storedSeverity: 'Mild',
      );
      final entries = [
        entry(DateTime(2026, 3, 9, 20)),
        entry(DateTime(2026, 3, 9, 8)),
        // The clocks change on March 8 in the United States.
        entry(DateTime(2026, 3, 8, 8)),
        entry(DateTime(2026, 3, 7, 8)),
        entry(DateTime(2026, 3, 1, 8)),
        entry(null),
      ];
      final days = groupByDay(entries);
      expect([for (final day in days) day.entries.length], [2, 1, 1, 1, 1]);
      expect(days.last.day, isNull);
    });
  });

  test('days have one form for headings and one for lines', () {
    final now = DateTime(2026, 3, 9, 12);
    expect(dayLabel(DateTime(2026, 3, 9, 1), now), 'Today');
    expect(dayLabel(DateTime(2026, 3, 8, 23), now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 3, 4), now), 'Wednesday, March 4');
    expect(dayLabel(DateTime(2026, 2, 1), now), 'Sunday, February 1');
    expect(dayLabel(DateTime(2025, 2, 1), now), 'Saturday, February 1, 2025');
    expect(dayLabel(null, now), 'Date unknown');

    expect(shortDayLabel(DateTime(2026, 3, 9, 1), now), 'Today');
    expect(shortDayLabel(DateTime(2026, 3, 4), now), 'Wed, Mar 4');
    expect(shortDayLabel(DateTime(2025, 2, 1), now), 'Feb 1, 2025');
    expect(shortDayLabel(null, now), 'Date unknown');
  });

  test('a list of items reads as a sentence', () {
    expect(joinWords([]), '');
    expect(joinWords(['a']), 'a');
    expect(joinWords(['a', 'b']), 'a and b');
    expect(joinWords(['a', 'b', 'c']), 'a, b, and c');
  });

  test('the counts of a day name only what was recorded', () {
    expect(doseCounts(taken: 1, skipped: 0), '1 dose taken');
    expect(doseCounts(taken: 5, skipped: 0), '5 doses taken');
    expect(doseCounts(taken: 4, skipped: 1), '4 doses taken, 1 skipped');
    expect(doseCounts(taken: 0, skipped: 1), '1 dose skipped');
    expect(doseCounts(taken: 0, skipped: 2), '2 doses skipped');
  });

  group('medications', () {
    test('days and times are stored in week and clock order', () {
      expect(storedDays({5, 1, 3}), 'Every Monday, Wednesday, Friday');
      expect(storedDays({7, 6, 5, 4, 3, 2, 1}), 'Everyday');
      expect(
        storedTimes(const [
          TimeOfDay(hour: 18, minute: 5),
          TimeOfDay(hour: 8, minute: 0),
        ]),
        '08:00,18:05',
      );
    });

    MedicationDay dayOf(List<PlannedDose> doses) => MedicationDay(doses);
    PlannedDose dose(String id, int? hour, {bool? taken}) {
      final slot = hour == null ? null : DateTime(2026, 3, 9, hour);
      return PlannedDose(
        scheduleId: id,
        name: id,
        slot: slot,
        record: taken == null
            ? null
            : DoseRecord(
                taken: taken,
                scheduledAt: slot ?? DateTime(2026, 3, 9, 7),
              ),
      );
    }

    test('the next moment groups doses that share a time', () {
      final day = dayOf([
        dose('a', 8, taken: true),
        dose('b', 13),
        dose('c', 13),
        dose('d', 20),
      ]);
      final due = doseMomentOf(day.doses, DateTime(2026, 3, 9, 13))!;
      expect(due.phase, DosePhase.due);
      expect([for (final item in due.doses) item.scheduleId], ['b', 'c']);
      expect(
        doseMomentOf(day.doses, DateTime(2026, 3, 9, 9))!.phase,
        DosePhase.later,
      );
    });

    test('the dose due now leads, and an earlier open one follows', () {
      final day = dayOf([dose('a', 8), dose('b', 13)]);
      final now = DateTime(2026, 3, 9, 13);
      expect(doseMomentOf(day.doses, now)!.doses.single.scheduleId, 'b');

      final after = dayOf([dose('a', 8), dose('b', 13, taken: true)]);
      final next = doseMomentOf(after.doses, now)!;
      expect(next.doses.single.scheduleId, 'a');
      expect(next.phase, DosePhase.overdue);
    });

    test('a dose without a set time comes before a wait', () {
      final day = dayOf([dose('a', 20), dose('b', null)]);
      final next = doseMomentOf(day.doses, DateTime(2026, 3, 9, 9))!;
      expect(next.phase, DosePhase.anytime);
      expect(next.doses.single.scheduleId, 'b');
    });

    test('nothing is next once every dose has an answer', () {
      final day = dayOf([
        dose('a', 8, taken: true),
        dose('b', 9, taken: false),
      ]);
      expect(doseMomentOf(day.doses, DateTime(2026, 3, 9, 13)), isNull);
      expect(day.isComplete, isTrue);
      expect(day.takenCount, 1);
    });

    test('the history leaves out cleared answers and older duplicates', () {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final singleton = Singleton();
      addTearDown(singleton.medicationEvents.clear);
      Map<String, dynamic> event(String at, String status, String stamp) => {
        'schedule_id': 'a',
        'scheduled_at': at,
        'taken_at': status == 'taken' ? at : null,
        'status': status,
        'client_updated_at': stamp,
      };
      singleton.medicationEvents
        ..clear()
        ..addAll([
          event(
            '2026-03-08T13:00:00.000Z',
            'skipped',
            '2026-03-08T13:02:00.000Z',
          ),
          // The server returns the same moment in another format.
          event(
            '2026-03-08T13:00:00+00:00',
            'taken',
            '2026-03-08T13:01:00+00:00',
          ),
          event('2026-03-09T13:00:00.000Z', 'taken', '1'),
          event('2026-03-07T13:00:00.000Z', 'scheduled', '1'),
        ]);
      final history = doseHistory(singleton, 'a');
      expect([for (final record in history) record.taken], [true, false]);
    });
  });
}
