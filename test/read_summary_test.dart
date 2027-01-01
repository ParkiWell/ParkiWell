import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart'
    show exerciseName;
import 'package:parkiwell/motion_coach/motion_session_record.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/read_summary.dart';
import 'package:parkiwell/summary/summary_document.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final singleton = Singleton();
  final now = DateTime(2026, 12, 30, 14, 40);
  final period = SummaryPeriod.lastDays(30, now);

  void clear() {
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
    singleton.recoverySessions.clear();
    singleton.name = '[Name]';
  }

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    clear();
    addTearDown(clear);
  });

  void addSymptom(String time, String text, String severity) {
    singleton.logIDs.add('s${singleton.log.length}');
    singleton.log.add([time, text, severity]);
  }

  void addMedication(MedicationRow row) {
    singleton.scheduleIDs.add('m${singleton.schedule.length}');
    singleton.schedule.add(row);
  }

  void addDose(String id, String name, DateTime slot) =>
      singleton.medicationEvents.add({
        'id': '$id$slot',
        'schedule_id': id,
        'medication_name': name,
        'scheduled_at': slot.toUtc().toIso8601String(),
        'taken_at': slot.toUtc().toIso8601String(),
        'status': 'taken',
      });

  HealthSummary read({
    List<MotionSessionRecord> results = const [],
    SummaryPeriod? of,
  }) => SummaryRecords.read(singleton, results).summarize(
    of ?? period,
    now: now,
    is24Hour: false,
    describe: (days, times) => '$days $times'.trim(),
  );

  test('symptoms keep their name, their severity, and their note apart', () {
    final time = formatLogTimestamp(DateTime(2026, 12, 20, 9, 5));
    // The app stores the newest entry first.
    addSymptom(
      formatLogTimestamp(DateTime(2026, 12, 28, 18)),
      'Stiffness',
      'Very Mild',
    );
    addSymptom(time, 'Could not sleep\tat all', '');
    addSymptom(time, 'Sleep: up at 3', '4');
    addSymptom(time, 'Tremor: left hand', 'worse than usual');
    addSymptom(
      formatLogTimestamp(DateTime(2026, 11, 30, 23, 59)),
      'Tremor',
      'Mild',
    );
    addSymptom('some day', 'Tremor', 'Mild');

    final summary = read();
    expect(
      [
        for (final entry in summary.symptoms!)
          (entry.at.day, entry.label, entry.severity, entry.note),
      ],
      [
        // One moment, in the order of the form, and the note alone at its end.
        (20, 'Tremor', const OwnWords('worse than usual'), 'left hand'),
        (20, 'Sleep', const OwnWords('4'), 'up at 3'),
        (20, 'Other notes', const NotRated(), 'Could not sleep at all'),
        (28, 'Stiffness', const StandardSeverity(SeverityLevel.veryMild), null),
      ],
    );
    expect(summary.undatedSymptoms, 1);
    // A note never comes along with the name that it is counted under.
    expect(
      summary
          .only({SummaryPart.symptoms})
          .symptoms!
          .map((entry) => (entry.label, entry.note)),
      [
        ('Tremor', null),
        ('Sleep', null),
        ('Other notes', null),
        ('Stiffness', null),
      ],
    );
  });

  test('the report names entries without a rating in words', () {
    String severityOf(List<String> ratings) {
      singleton.log.clear();
      singleton.logIDs.clear();
      for (final (index, rating) in ratings.indexed) {
        addSymptom(
          formatLogTimestamp(DateTime(2026, 12, 20 + index, 9)),
          'Tremor',
          rating,
        );
      }
      return countSymptoms(
        read().symptoms!,
      ).single.severities.replaceAll('\u00A0', ' ');
    }

    expect(severityOf(['']), '1 entry without a rating');
    expect(severityOf(['', '']), '2 entries without a rating');
    expect(
      severityOf(['Mild', '', 'Mild', 'worse than usual', 'Very Severe']),
      '2 mild, 1 very severe, 1 in own words, 1 without a rating',
    );
    expect(
      [
        for (final block in describeSummary(read()))
          if (block is SummaryText) block.text,
      ].join(' '),
      contains(
        'Days without symptom entries do not necessarily indicate an absence '
        'of symptoms.',
      ),
    );
  });

  test('a custom symptom has its name', () async {
    await CustomSymptomStore.shared.add('Jaw clenching');
    addSymptom(
      formatLogTimestamp(DateTime(2026, 12, 20)),
      'Jaw clenching: at night',
      'Mild',
    );
    final entry = read().symptoms!.single;
    expect((entry.name, entry.note), ('Jaw clenching', 'at night'));
  });

  test('schedules are the ones of the period, with the day of a change', () {
    addMedication(
      MedicationRow.of(
        name: 'Levodopa',
        details: '100 mg',
        days: 'Everyday',
        times: '08:00',
        startsAt: DateTime(2026, 6),
        earlier: [
          (until: DateTime(2026, 8), days: 'Every Monday', times: '07:00'),
          (until: DateTime(2026, 12, 10), days: 'Everyday', times: '09:00'),
        ],
      ),
    );
    addMedication(
      MedicationRow.of(
        name: 'Ropinirole',
        details: '',
        days: 'Everyday',
        times: '21:00',
        startsAt: DateTime(2026, 6),
        endsAt: DateTime(2026, 12, 15),
      ),
    );
    addMedication(
      MedicationRow.of(
        name: 'Rasagiline',
        details: '',
        days: 'Everyday',
        times: '21:00',
        startsAt: DateTime(2026, 6),
        endsAt: DateTime(2026, 9),
      ),
    );
    addMedication(
      MedicationRow.of(
        name: 'Acetaminophen',
        details: '',
        days: MedicationRow.asNeeded,
        times: '',
      ),
    );
    expect(
      {
        for (final line in read().schedules!)
          (line.name, line.details): line.schedules,
      },
      {
        ('Levodopa', '100 mg'): [
          'Until December 10: Everyday 09:00',
          'From December 10: Everyday 08:00',
        ],
        ('Ropinirole', ''): ['Until December 15: Everyday 21:00'],
        ('Acetaminophen', ''): ['As needed'],
      },
    );
  });

  test('a schedule that is newer than the period is said', () {
    void add(DateTime startsAt, {String days = 'Everyday'}) {
      clear();
      addMedication(
        MedicationRow.of(
          name: 'Levodopa',
          details: '',
          days: days,
          times: '',
          startsAt: startsAt,
        ),
      );
      addDose('m0', 'Levodopa', DateTime(2026, 12, 29, 9, 0, 0, 1));
    }

    bool isSaid() => describeSummary(read()).any(
      (block) =>
          block is SummaryText &&
          block.text.contains(
            'Days before a medication was added to ParkiWell are not counted.',
          ),
    );
    add(DateTime(2026, 12, 20));
    expect(isSaid(), isTrue);
    // The records can have another name.
    singleton.schedule.single[0] = 'Levodopa XR';
    expect(isSaid(), isTrue);
    add(DateTime(2026, 11, 20));
    expect(isSaid(), isFalse);
    // It has no days that could be counted.
    add(DateTime(2026, 12, 20), days: MedicationRow.asNeeded);
    expect(isSaid(), isFalse);
  });

  test('results have a line for each exercise that was done', () {
    MotionSessionStep step(
      int repetitions,
      double? score, {
      List<double> ranges = const [],
    }) => MotionSessionStep(
      exerciseId: 'sit_to_stand',
      assessed: score != null,
      completedRepetitions: repetitions,
      targetRepetitions: 5,
      overallScore: score,
      rangeScore: null,
      tempoScore: null,
      smoothnessScore: null,
      symmetryScore: null,
      repetitions: [
        for (final (index, range) in ranges.indexed)
          MotionSessionRep(
            index: index,
            side: 'both',
            romDeg: range,
            romPctOfReference: 90,
            tempoSeconds: 3,
            overallScore: 80,
          ),
      ],
    );
    MotionSessionRecord result(
      DateTime at,
      List<MotionSessionStep> steps, {
      bool isDateKnown = true,
      String version = '0.6.0',
    }) => MotionSessionRecord(
      id: '$at',
      completedAt: at,
      isDateKnown: isDateKnown,
      routineId: 'routine',
      routineName: 'Routine',
      engineVersion: version,
      overallScore: null,
      assessedSteps: 0,
      totalSteps: steps.length,
      strengths: const [],
      focusAreas: const [],
      steps: steps,
    );
    final summary = read(
      results: [
        result(DateTime(2026, 12, 21), [step(3, null)], isDateKnown: false),
        result(DateTime(2026, 12, 20), [step(5, 81.6), step(0, null)]),
        result(DateTime(2026, 11, 2), [step(5, 90)]),
      ],
    );
    expect(
      [
        for (final item in summary.results!)
          (
            item.at.day,
            item.title,
            item.repetitions,
            item.score,
            item.isDateKnown,
          ),
      ],
      [
        (20, exerciseName('sit_to_stand'), 5, 82, true),
        (21, exerciseName('sit_to_stand'), 3, null, false),
      ],
    );

    // The camera measured two of the five repetitions, and only versions that
    // measure and count alike can be compared.
    final measured = read(
      results: [
        result(DateTime(2026, 12, 22), [
          step(5, null, ranges: [80, 84.5]),
        ], version: '0.5.0'),
        result(DateTime(2026, 12, 21), [step(5, null)], version: '0.4.0'),
        result(DateTime(2026, 12, 20), [step(5, null)], version: '0.2.0'),
      ],
    ).results!;
    expect([for (final item in measured) item.repetitions], [5, 5, 5]);
    expect(
      [for (final item in measured) item.ranges],
      [
        isEmpty,
        isEmpty,
        [80, 84.5],
      ],
    );
    expect(measured[1].measuring, measured[2].measuring);
    expect(measured[0].measuring, isNot(measured[2].measuring));
  });

  test('the oldest record of any kind limits the first day', () {
    expect(SummaryRecords.read(singleton, const []).firstDay, isNull);
    addSymptom(
      formatLogTimestamp(DateTime(2026, 12, 20, 9, 5)),
      'Tremor',
      'Mild',
    );
    addDose('m0', 'Levodopa', DateTime(2026, 3, 4, 8));
    singleton.recoverySessions.add({
      'id': 'p',
      'title': 'Walk',
      'type': Singleton.recoveryTypePhysical,
      'completed_at': DateTime(2026, 5).toUtc().toIso8601String(),
    });
    expect(
      SummaryRecords.read(singleton, const []).firstDay,
      DateTime(2026, 3, 4),
    );
  });

  test('a name is offered only when the person has one', () {
    expect(read().name, isNull);
    singleton.name = 'Janet Rivera';
    expect(read().name, 'Janet Rivera');
  });
}
