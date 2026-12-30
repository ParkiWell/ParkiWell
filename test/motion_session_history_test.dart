import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('MotionSessionHistory', () {
    test(
      'orders concurrent saves and does not restore deleted results',
      () async {
        final MotionSessionHistory history = MotionSessionHistory();
        final DateTime cutoff = DateTime.utc(2026, 11, 24);
        final MotionSessionRecord older = MotionSessionRecord.fromEvaluation(
          _evaluation(score: 70),
          completedAt: cutoff,
        );
        final MotionSessionRecord newer = MotionSessionRecord.fromEvaluation(
          _evaluation(score: 75),
          completedAt: cutoff.add(const Duration(minutes: 1)),
        );
        await Future.wait(<Future<void>>[
          history.add(older),
          history.add(newer),
        ]);
        expect(history.entries, <MotionSessionRecord>[newer, older]);
        await history.mergeFromCloud(<MotionSessionRecord>[
          older,
        ], deletedThrough: cutoff);
        expect((await MotionSessionHistory().load()).single.id, newer.id);

        await history.mergeFromCloud(
          <MotionSessionRecord>[newer],
          deletedIds: {newer.id},
        );
        expect(await MotionSessionHistory().load(), isEmpty);
      },
    );

    test('records a session evaluation and reloads it verbatim', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 82),
        completedAt: DateTime.utc(2026, 7, 30, 9, 15),
      );

      final MotionSessionHistory reloaded = MotionSessionHistory();
      final List<MotionSessionRecord> entries = await reloaded.load();

      expect(entries, hasLength(1));
      final MotionSessionRecord entry = entries.single;
      expect(entry.routineId, 'seated_foundation');
      expect(entry.routineName, 'Seated foundation routine');
      expect(entry.overallScore, 82);
      expect(entry.assessedSteps, 1);
      expect(entry.totalSteps, 2);
      expect(entry.completedRepetitions, 3);
      expect(entry.completedAt.toUtc(), DateTime.utc(2026, 7, 30, 9, 15));
      expect(entry.strengths, <String>['Both sides moved evenly.']);
      expect(entry.steps.first.rangeScore, 78);
      expect(entry.steps.last.assessed, isFalse);
      expect(entry.steps.last.overallScore, isNull);
    });

    test('round-trips per-repetition evidence', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 82),
        completedAt: DateTime.utc(2026, 7, 30),
      );

      final MotionSessionStep step =
          (await MotionSessionHistory().load()).single.steps.first;

      expect(step.repetitions, hasLength(3));
      expect(step.repetitions.first.romPctOfReference, 96);
      expect(step.repetitions.last.romPctOfReference, 72);
      expect(step.repetitions.first.side, 'both');
      expect(step.repetitions.first.tempoSeconds, 3.1);
      expect(step.repetitions.first.overallScore, 84);
      expect(step.amplitudeLastFirstRatio, closeTo(0.75, 1e-9));
      // The unassessed step has no reps and therefore no sequence reading.
      expect(
        (await MotionSessionHistory().load())
            .single
            .steps
            .last
            .amplitudeLastFirstRatio,
        isNull,
      );
    });

    test('states evidence deterministically from engine numbers', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 82),
        completedAt: DateTime.utc(2026, 7, 30),
      );
      final MotionSessionStep step = history.entries.single.steps.first;

      expect(step.medianRomPctOfReference, 88);
      expect(step.coverage, closeTo(0.97, 1e-9));
      expect(step.medianTempoSeconds, closeTo(3.1, 1e-9));
      final List<String> statements = step.evidenceStatements;
      expect(statements, hasLength(4));
      expect(
        statements[2],
        'You were clearly in view for 97% of the exercise.',
      );
      expect(
        statements[0],
        'Your typical range of motion was 88% of the reference range.',
      );
      expect(statements[1], 'A typical repetition took 3.1 seconds.');
      expect(
        statements[3],
        'The first repetition reached 96% of the reference range, and the last '
        'reached 72%.',
      );
      // No reps means no invented evidence.
      expect(history.entries.single.steps.last.evidenceStatements, isEmpty);
    });

    test('keeps the newest sessions first', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 60),
        completedAt: DateTime.utc(2026, 7, 29),
      );
      await history.record(
        _evaluation(score: 90),
        completedAt: DateTime.utc(2026, 7, 30),
      );

      expect(
        history.entries.map((MotionSessionRecord e) => e.overallScore),
        <double>[90, 60],
      );
    });

    test('caps stored history', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      for (
        int index = 0;
        index < MotionSessionHistory.maximumEntries + 5;
        index += 1
      ) {
        await history.record(
          _evaluation(score: index.toDouble()),
          completedAt: DateTime.utc(2026, 1, 1).add(Duration(days: index)),
        );
      }

      expect(history.entries, hasLength(MotionSessionHistory.maximumEntries));
      // The oldest entries are the ones dropped.
      expect(history.entries.last.overallScore, 5);
    });

    test('builds a per-exercise trend, newest first', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 70, stepScore: 65),
        completedAt: DateTime.utc(2026, 7, 29),
      );
      await history.record(
        _evaluation(score: 90, stepScore: 88),
        completedAt: DateTime.utc(2026, 7, 30),
      );

      expect(
        history.scoreTrendFor('seated_bilateral_lateral_arm_raise'),
        <double>[88, 65],
      );
      expect(history.scoreTrendFor('sit_to_stand'), isEmpty);
    });

    test('computes day streaks that survive an incomplete today', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      final DateTime now = DateTime(2026, 7, 31, 9);
      for (int daysAgo = 1; daysAgo <= 3; daysAgo += 1) {
        await history.record(
          _evaluation(score: 80),
          completedAt: now.subtract(Duration(days: daysAgo)),
        );
      }

      // Yesterday through three days ago: streak holds at 3 before today's
      // session, grows to 4 after it, and a two-day-old gap breaks it.
      expect(history.currentStreakDays(now: now), 3);
      await history.record(_evaluation(score: 90), completedAt: now);
      expect(history.currentStreakDays(now: now), 4);
      expect(
        history.currentStreakDays(now: now.add(const Duration(days: 2))),
        0,
      );
      expect(history.sessionsInLastWeek(now: now), 4);
      expect(MotionSessionHistory().currentStreakDays(now: now), 0);
    });

    test('streaks span a month boundary with calendar arithmetic', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      final DateTime now = DateTime(2026, 8, 1, 8);
      await history.record(_evaluation(score: 80), completedAt: now);
      await history.record(
        _evaluation(score: 80),
        completedAt: DateTime(2026, 7, 31, 21),
      );
      await history.record(
        _evaluation(score: 80),
        completedAt: DateTime(2026, 7, 30, 7),
      );

      expect(history.currentStreakDays(now: now), 3);
    });

    test('exports a versioned document of stored sessions only', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 82),
        completedAt: DateTime.utc(2026, 7, 30),
      );

      final Map<String, Object?> exported =
          jsonDecode(history.exportJson()) as Map<String, Object?>;

      expect(exported['format'], 'parkiwell-motion-history');
      expect(exported['format_version'], 1);
      expect(exported['session_count'], 1);
      final List<Object?> sessions = exported['sessions']! as List<Object?>;
      expect(sessions, hasLength(1));
      final Map<String, Object?> session =
          sessions.single! as Map<String, Object?>;
      expect(session['routine_id'], 'seated_foundation');
      // Nothing beyond the stored derived record may leak into an export.
      expect(session.keys, isNot(contains('video')));
      expect(session.keys, isNot(contains('landmarks')));
    });

    test('clear removes every stored session', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 80),
        completedAt: DateTime.utc(2026, 7, 30),
      );
      await history.clear();

      expect(history.entries, isEmpty);
      expect(await MotionSessionHistory().load(), isEmpty);
    });

    test('drops only the malformed entry, never the whole history', () async {
      final MotionSessionHistory writer = MotionSessionHistory();
      await writer.record(
        _evaluation(score: 80),
        completedAt: DateTime.utc(2026, 7, 29),
      );
      await writer.record(
        _evaluation(score: 90),
        completedAt: DateTime.utc(2026, 7, 30),
      );
      // Corrupt one stored entry the way a future schema change would:
      // remove a field today's parser requires.
      final SharedPreferences preferences =
          await SharedPreferences.getInstance();
      final List<Object?> stored = <Object?>[
        for (final MotionSessionRecord entry in writer.entries)
          entry.toLocalJson(),
      ];
      (stored.first! as Map<String, Object?>).remove('routine_id');
      await preferences.setString(
        MotionSessionHistory.storageKey,
        jsonEncode(stored),
      );

      final List<MotionSessionRecord> entries = await MotionSessionHistory()
          .load();

      expect(entries, hasLength(1));
      expect(entries.single.overallScore, 80);
    });

    test('keeps far more than 60 sessions with their reports', () async {
      const int limit = MotionSessionHistory.maximumEntries;
      expect(limit, 1000);
      MotionSessionRecord at(int number) =>
          MotionSessionRecord.fromJson(<String, Object?>{
            ..._reported().toLocalJson(),
            'id': '$number',
            'completed_at': DateTime.utc(
              2024,
            ).add(Duration(days: number)).toIso8601String(),
          });
      final MotionSessionHistory history = MotionSessionHistory();
      await history.mergeFromCloud(<MotionSessionRecord>[
        for (int number = 0; number < limit; number += 1) at(number),
      ]);
      final List<MotionSessionRecord> stored = await MotionSessionHistory()
          .load();
      expect(stored, hasLength(limit));
      expect(stored.last.id, '0');
      expect(stored.last.report, isNotNull);

      // Only the oldest one makes room.
      await history.add(at(limit));
      final List<MotionSessionRecord> next = await MotionSessionHistory()
          .load();
      expect(next, hasLength(limit));
      expect(next.first.id, '$limit');
      expect(next.last.id, '1');
      expect(await history.mergeFromCloud(<MotionSessionRecord>[at(0)]), 0);
    });

    test('treats damaged compressed history as empty', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MotionSessionHistory.storageKey: 'gz1:AAAA',
      });
      expect(await MotionSessionHistory().load(), isEmpty);
    });

    test('treats unreadable stored history as empty', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MotionSessionHistory.storageKey: 'not json',
      });

      expect(await MotionSessionHistory().load(), isEmpty);
    });

    test('rejects a document that is not a session evaluation', () {
      expect(
        () => MotionSessionRecord.fromEvaluation(<String, Object?>{
          'schema_version': 'analysis-metrics.v1',
        }, completedAt: DateTime.utc(2026, 7, 30)),
        throwsFormatException,
      );
    });

    test('assigns a stable id that round-trips through storage', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      final MotionSessionRecord entry = await history.record(
        _evaluation(score: 80),
        completedAt: DateTime.utc(2026, 8, 1, 9),
      );

      expect(entry.id, isNotEmpty);
      final MotionSessionHistory reloaded = MotionSessionHistory();
      final List<MotionSessionRecord> entries = await reloaded.load();
      expect(entries.single.id, entry.id);
    });

    test('backfills ids for records written before ids existed', () async {
      final MotionSessionHistory seed = MotionSessionHistory();
      final MotionSessionRecord entry = await seed.record(
        _evaluation(score: 75),
        completedAt: DateTime.utc(2026, 8, 1, 9),
      );
      // Simulate a legacy store: strip the id and write plaintext.
      final Map<String, Object?> legacy = entry.toJson()..remove('id');
      SharedPreferences.setMockInitialValues(<String, Object>{
        MotionSessionHistory.storageKey: jsonEncode(<Object?>[legacy]),
      });

      final MotionSessionHistory history = MotionSessionHistory();
      final String firstLoadId = (await history.load()).single.id;
      expect(firstLoadId, isNotEmpty);

      // The backfilled id must persist, not regenerate per launch: cloud
      // dedupe depends on it staying put.
      final MotionSessionHistory again = MotionSessionHistory();
      expect((await again.load()).single.id, firstLoadId);
    });

    test('removes one session by id', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      final MotionSessionRecord entry = await history.record(
        _evaluation(score: 70),
        completedAt: DateTime.utc(2026, 8, 1, 9),
      );

      expect(await history.removeById('missing'), isFalse);
      expect(await history.removeById(entry.id), isTrue);
      expect(history.entries, isEmpty);
      expect(await MotionSessionHistory().load(), isEmpty);
    });

    test('round-trips an unscored motion check record', () async {
      final MotionSessionRecord record = MotionSessionRecord.fromMotionCheck(
        exerciseId: 'seated_bilateral_lateral_arm_raise',
        exerciseTitle: 'Seated bilateral arm raise',
        completedAt: DateTime.utc(2026, 8, 19, 10),
        assessed: true,
        coverage: 0.97,
        targetRepetitions: 3,
        engineVersion: '0.3.0',
        repetitions: const <MotionSessionRep>[
          MotionSessionRep(
            index: 1,
            side: 'both',
            romDeg: 72,
            romPctOfReference: 95,
            tempoSeconds: 4.1,
            overallScore: null,
          ),
        ],
      );

      final MotionSessionHistory history = MotionSessionHistory();
      await history.add(record);
      final MotionSessionRecord reloaded =
          (await MotionSessionHistory().load()).single;

      expect(reloaded.id, record.id);
      expect(reloaded.routineId, 'check:seated_bilateral_lateral_arm_raise');
      expect(reloaded.overallScore, isNull);
      expect(reloaded.assessedSteps, 1);
      final MotionSessionStep step = reloaded.steps.single;
      expect(step.assessed, isTrue);
      expect(step.overallScore, isNull);
      expect(step.repetitions.single.overallScore, isNull);
      expect(step.repetitions.single.romPctOfReference, 95);
    });

    test('keeps the written report on this device only', () async {
      final MotionSessionRecord record = _reported();
      final MotionSessionHistory history = MotionSessionHistory();
      await history.add(record);

      final MotionSessionRecord reloaded =
          (await MotionSessionHistory().load()).single;
      expect(reloaded.report!.toJson(), _report);
      expect(reloaded.overallScore, 77);
      expect(reloaded.steps.single.overallScore, 77);

      // Account backup uses toJson, and its disclosure names only scores and
      // repetition data.
      final String backup = jsonEncode(reloaded.toJson());
      expect(backup, isNot(contains('report')));
      expect(backup, isNot(contains('Your typical movement')));

      // A restored copy of the same session does not replace the report.
      await history.mergeFromCloud(<MotionSessionRecord>[
        MotionSessionRecord.fromJson(record.toJson()),
      ]);
      expect(history.entries.single.report, isNotNull);
    });

    test('loads records from before reports, and past a bad report', () async {
      final Map<String, Object?> old = _reported().toJson();
      final Map<String, Object?> broken = <String, Object?>{
        ..._reported().toLocalJson(),
        'id': 'broken',
        'report': <String, Object?>{'exercise_id': 7},
      };
      SharedPreferences.setMockInitialValues(<String, Object>{
        MotionSessionHistory.storageKey: jsonEncode(<Object?>[old, broken]),
      });
      final List<MotionSessionRecord> entries = await MotionSessionHistory()
          .load();
      expect(entries, hasLength(2));
      for (final MotionSessionRecord entry in entries) {
        expect(entry.report, isNull);
        expect(entry.overallScore, 77);
      }
    });

    test('finds the exercise practiced most, with its results', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      expect(history.mostPracticedExerciseId, isNull);
      await history.add(_reported(day: 3, exerciseId: 'sit_to_stand'));
      await history.add(_reported(day: 1, score: 60));
      await history.add(_reported(day: 2, score: 70));
      expect(history.mostPracticedExerciseId, _exerciseId);
      expect(
        history.resultsFor(_exerciseId).map((result) => result.score),
        <double>[60, 70],
      );
    });

    test('compares only scores of the newest engine version', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      for (final (int day, double score, String version)
          in <(int, double, String)>[
            (1, 40, '0.3.0'),
            (2, 42, '0.3.0'),
            (3, 80, '0.4.0'),
            (4, 90, '0.4.0'),
          ]) {
        await history.add(
          _reported(day: day, score: score, engineVersion: version),
        );
      }
      expect(
        history.resultsFor(_exerciseId).map((result) => result.score),
        <double>[80, 90],
      );
      expect(history.scoredCountFor(_exerciseId), 4);
      expect(history.resultsFor('sit_to_stand'), isEmpty);
    });

    test('merges cloud records by id with local winning collisions', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      final MotionSessionRecord local = await history.record(
        _evaluation(score: 90),
        completedAt: DateTime.utc(2026, 8, 2, 9),
      );

      final MotionSessionRecord duplicate = MotionSessionRecord.fromEvaluation(
        _evaluation(score: 10),
        completedAt: DateTime.utc(2026, 8, 2, 9),
        id: local.id,
      );
      final MotionSessionRecord older = MotionSessionRecord.fromEvaluation(
        _evaluation(score: 55),
        completedAt: DateTime.utc(2026, 7, 20, 9),
        id: 'cloud-1',
      );

      final int added = await history.mergeFromCloud(<MotionSessionRecord>[
        duplicate,
        older,
      ]);

      expect(added, 1);
      expect(history.entries, hasLength(2));
      // Local copy survives; cloud rows sort by completion time.
      expect(history.entries.first.id, local.id);
      expect(history.entries.first.overallScore, 90);
      expect(history.entries.last.id, 'cloud-1');

      final MotionSessionHistory reloaded = MotionSessionHistory();
      expect(await reloaded.load(), hasLength(2));
    });
  });
}

const String _exerciseId = 'seated_bilateral_lateral_arm_raise';

const Map<String, Object?> _report = <String, Object?>{
  'schema_version': 'session-report.v1',
  'exercise_id': _exerciseId,
  'headline': 'A strong set of arm raises',
  'overview': <String, Object?>{
    'kind': 'overview',
    'title': 'Overview',
    'text': 'Your typical movement reached 96% of the size shown.',
    'evidence': <String, Object?>{'range_percent': 96},
  },
  'sections': <Object?>[],
  'focus_points': <Object?>[],
  'repetitions': <Object?>[],
  'confidence': 'high',
  'confidence_reason': 'You were clearly in view.',
  'match': 'match',
  'likely_exercise_id': null,
  'provenance': 'measuredFootage',
  'provenance_label': 'Compared with measurements from the exercise video',
  'score': 77.0,
};

MotionSessionRecord _reported({
  int day = 1,
  double score = 77,
  String exerciseId = _exerciseId,
  String engineVersion = '0.4.0',
}) => MotionSessionRecord.fromMotionCheck(
  exerciseId: exerciseId,
  exerciseTitle: 'Seated bilateral arm raise',
  completedAt: DateTime.utc(2026, 12, day),
  assessed: true,
  coverage: 1,
  targetRepetitions: 3,
  engineVersion: engineVersion,
  repetitions: const <MotionSessionRep>[],
  report: SessionReport.fromJson(<String, Object?>{..._report, 'score': score}),
);

/// A `session-evaluation.v1` document with one assessed and one unassessed
/// step, matching what the engine emits.
Map<String, Object?> _evaluation({
  required double? score,
  double stepScore = 82,
}) => <String, Object?>{
  'schema_version': 'session-evaluation.v1',
  'engine_version': '0.3.0',
  'routine': <String, Object?>{
    'routine_id': 'seated_foundation',
    'routine_version': 1,
    'display_name': 'Seated foundation routine',
  },
  'steps': <Object?>[
    <String, Object?>{
      'step_index': 0,
      'exercise_id': 'seated_bilateral_lateral_arm_raise',
      'template_version': 1,
      'target_repetitions': 3,
      'completed_repetitions': 3,
      'assessed': true,
      'coverage': 0.97,
      'reason_codes': <Object?>[],
      'score': <String, Object?>{
        'overall': stepScore,
        'range': 78.0,
        'tempo': 91.0,
        'smoothness': 100.0,
        'symmetry': 94.0,
      },
      'repetitions': <Object?>[
        for (final (int index, double rom) in <(int, double)>[
          (1, 96.0),
          (2, 88.0),
          (3, 72.0),
        ])
          <String, Object?>{
            'index': index,
            'side': 'both',
            'rom_deg': rom * 0.7,
            'rom_pct_of_reference': rom,
            'tempo_s': 3.1,
            'extra_reversals': 0,
            'left_rom_deg': rom * 0.7,
            'right_rom_deg': rom * 0.68,
            'score': <String, Object?>{
              'overall': 84.0,
              'range': 80.0,
              'tempo': 95.0,
              'smoothness': 100.0,
              'symmetry': 92.0,
            },
          },
      ],
      'cues': <Object?>[],
    },
    <String, Object?>{
      'step_index': 1,
      'exercise_id': 'seated_bilateral_forward_reach',
      'template_version': 1,
      'target_repetitions': 3,
      'completed_repetitions': 0,
      'assessed': false,
      'coverage': 0.4,
      'reason_codes': <Object?>['no_complete_reps', 'low_coverage'],
      'score': null,
      'repetitions': <Object?>[],
      'cues': <Object?>[],
    },
  ],
  'overall': <String, Object?>{
    'score': score,
    'assessed_steps': 1,
    'total_steps': 2,
    'reason_codes': <Object?>[],
  },
  'summary': <String, Object?>{
    'strengths': <Object?>['Both sides moved evenly.'],
    'focus_areas': <Object?>[
      'Some steps could not be assessed; keep your whole body visible to the '
          'camera.',
    ],
  },
};
