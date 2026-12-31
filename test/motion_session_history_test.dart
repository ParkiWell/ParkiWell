import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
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
      // Stored by an earlier version, and shown in the words of this one.
      expect(entry.strengths, <String>[
        'Both sides moved through a similar range.',
      ]);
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
      expect(step.repetitions.first.overallScore, 82);
    });

    test('takes the middle of the measured repetitions', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.record(
        _evaluation(score: 82),
        completedAt: DateTime.utc(2026, 7, 30),
      );
      final MotionSessionStep step = history.entries.single.steps.first;

      expect(step.medianRomPctOfReference, 88);
      expect(step.coverage, closeTo(0.97, 1e-9));
      expect(step.medianTempoSeconds, closeTo(3.1, 1e-9));
      // No repetitions means no invented evidence.
      final MotionSessionStep empty = history.entries.single.steps.last;
      expect(empty.medianRomPctOfReference, isNull);
      expect(empty.medianTempoSeconds, isNull);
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
      // Each save writes the whole list, so all but the last arrive together.
      await history.mergeFromCloud(<MotionSessionRecord>[
        for (int day = 0; day < MotionSessionHistory.maximumEntries; day += 1)
          _reported(day: day),
      ]);
      expect(history.entries, hasLength(MotionSessionHistory.maximumEntries));
      final MotionSessionRecord newest = _reported(
        day: MotionSessionHistory.maximumEntries,
      );
      await history.add(newest);

      expect(history.entries, hasLength(MotionSessionHistory.maximumEntries));
      expect(history.entries.first.id, newest.id);
      // The oldest entry is the one that is dropped.
      expect(history.entries.last.completedAt, DateTime.utc(2026, 12));
    });

    test('counts sessions since Monday, like the weekly goals', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      // November 1, 2026 is a Sunday, and the clocks change on it in the
      // United States.
      final DateTime sunday = DateTime(2026, 11, 1, 20);
      for (final DateTime day in <DateTime>[
        DateTime(2026, 10, 25, 23, 59),
        DateTime(2026, 10, 26, 0, 1),
        DateTime(2026, 11, 1, 8),
      ]) {
        await history.record(_evaluation(score: 80), completedAt: day);
      }
      expect(history.sessionsThisWeek(now: sunday), 2);
      expect(history.sessionsThisWeek(now: DateTime(2026, 11, 2, 7)), 0);
      expect(history.totalRepetitions, 9);
    });

    test(
      'a video of an unknown day counts and has no day of its own',
      () async {
        final MotionSessionHistory history = MotionSessionHistory();
        final MotionSessionRecord video = _reported(day: 9, isDateKnown: false);
        await history.add(_reported(day: 8));
        await history.add(video);
        await history.add(_reported(day: 10));

        // The backup holds the same, and an earlier version stored nothing.
        for (final Map<String, Object?> json in <Map<String, Object?>>[
          video.toLocalJson(),
          video.toJson(),
        ]) {
          expect(MotionSessionRecord.fromJson(json).isDateKnown, isFalse);
        }
        final Map<String, Object?> dated = history.entries.first.toJson();
        expect(dated, isNot(contains('date_unknown')));
        expect(MotionSessionRecord.fromJson(dated).isDateKnown, isTrue);

        expect(history.sessionsThisWeek(now: DateTime(2026, 12, 11)), 2);
        expect(history.practiceByExercise.single.sessions, 3);
        expect(
          history.resultBefore(history.entries.first)!.completedAt.toUtc().day,
          8,
        );
        expect(history.resultBefore(video), isNull);
        expect(
          history.rangeComparedWithEarlier(video, video.steps.single),
          isNull,
        );

        await history.removeById(history.entries.first.id);
        expect(history.lastSessionAt!.toUtc().day, 8);
        expect(history.lastPracticeOf(_exerciseId)!.completedAt.toUtc().day, 8);
        await history.removeById(history.entries.last.id);
        expect(history.entries.single.isDateKnown, isFalse);
        expect(history.lastSessionAt, isNull);
        expect(history.lastPracticeOf(_exerciseId), isNull);
        expect(history.practiceByExercise.single.last, isNull);
      },
    );

    test('tells its listeners about every change', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      int changes = 0;
      history.addListener(() => changes += 1);
      Future<void> expectChange(Future<Object?> Function() act) async {
        final int before = changes;
        await act();
        expect(changes, greaterThan(before));
      }

      await expectChange(history.load);
      final MotionSessionRecord entry = _reported();
      await expectChange(() async {
        await history.add(entry);
        return null;
      });
      await expectChange(() async {
        await history.put(entry);
        return null;
      });
      await expectChange(
        () => history.mergeFromCloud(<MotionSessionRecord>[_reported(day: 2)]),
      );
      await expectChange(() => history.removeById(entry.id));
      await expectChange(() async {
        await history.clear();
        return null;
      });
      final int before = changes;
      expect(await history.removeById('missing'), isFalse);
      expect(changes, before);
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

    test('sums up the practice of each exercise', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      expect(history.practiceByExercise, isEmpty);
      await history.add(_reported(day: 3, exerciseId: 'sit_to_stand'));
      await history.add(_reported(day: 1, range: 60));
      await history.add(_reported(day: 2, range: 70));
      final List<ExercisePractice> practice = history.practiceByExercise;
      expect(practice.map((entry) => entry.exerciseId), <String>[
        _exerciseId,
        'sit_to_stand',
      ]);
      expect(practice.first.sessions, 2);
      expect(practice.first.repetitions, 6);
      expect(practice.first.last, DateTime.utc(2026, 12, 2));
      expect(
        history.rangesFor(_exerciseId).map((session) => session.degrees),
        <int>[42, 49],
      );
      expect(history.rangesFor(_exerciseId).last.demonstration, 70);
    });

    test('compares only ranges that were measured in the same way', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      for (final (int day, double range, String version)
          in <(int, double, String)>[
            (1, 40, '0.3.0'),
            (2, 42, '0.3.0'),
            // These two measure a repetition in the same way.
            (3, 80, '0.4.0'),
            (4, 90, '0.5.0'),
          ]) {
        await history.add(
          _reported(day: day, range: range, engineVersion: version),
        );
      }
      // A video of an unknown day has no place among the days.
      await history.add(_reported(day: 5, range: 50, isDateKnown: false));
      List<int> ranges({int most = 6}) => <int>[
        for (final MeasuredSession session in history.rangesFor(
          _exerciseId,
          most: most,
        ))
          session.degrees,
      ];
      expect(ranges(), <int>[56, 63]);
      expect(ranges(most: 1), <int>[63]);
      expect(history.rangesFor('sit_to_stand'), isEmpty);

      // Smaller repetitions count since this version, and the columns would
      // show that as a decline.
      final MotionSessionRecord now = _reported(
        day: 6,
        range: 50,
        engineVersion: motionCoachEngineVersion,
      );
      await history.add(now);
      expect(ranges(), <int>[35]);
      expect(
        history
            .sessionsBefore(now, _exerciseId)
            .map((session) => session.rangeDegrees),
        everyElement(isNull),
      );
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

    test('takes the measurements that a count is still without', () async {
      final MotionSessionRecord measured = _reported();
      final MotionSessionRecord count = MotionSessionRecord.fromMotionCheck(
        id: measured.id,
        exerciseId: _exerciseId,
        exerciseTitle: measured.routineName,
        completedAt: measured.completedAt,
        assessed: false,
        coverage: 0,
        targetRepetitions: 3,
        completedRepetitions: 3,
        engineVersion: measured.engineVersion,
        repetitions: const <MotionSessionRep>[],
      );
      final MotionSessionHistory history = MotionSessionHistory();
      Future<int> read(MotionSessionRecord record, {bool isDeleted = false}) =>
          history.mergeFromCloud(
            <MotionSessionRecord>[record],
            deletedIds: <String>{if (isDeleted) record.id},
          );

      expect(await read(count), 1);
      expect(await read(measured), 0);
      expect(history.entries.single.overallScore, 77);
      expect((await MotionSessionHistory().load()).single.overallScore, 77);

      expect(await read(count), 0);
      expect(history.entries.single.overallScore, 77);

      await read(measured, isDeleted: true);
      expect(history.entries, isEmpty);
    });
  });

  group('The match score', () {
    /// A record as version 0.4.0 stored it, where the score of an exercise was
    /// multiplied by the share of repetitions that were done.
    Map<String, Object?> stored(
      List<Map<String, Object?>> steps, {
      double? overall,
      bool endedEarly = false,
    }) => <String, Object?>{
      'id': 'old',
      'completed_at': '2026-12-01T10:00:00.000Z',
      'routine_id': 'seated_foundation',
      'routine_name': 'Seated foundation routine',
      'engine_version': '0.4.0',
      'overall_score': overall,
      if (endedEarly) 'ended_early': true,
      'assessed_steps': 1,
      'total_steps': steps.length,
      'strengths': <Object?>[],
      'focus_areas': <Object?>[],
      'steps': steps,
    };
    Map<String, Object?> step(
      String id,
      List<double> scores, {
      int target = 3,
      double? overall,
      bool assessed = true,
      bool keepsRepetitions = true,
    }) => <String, Object?>{
      'exercise_id': id,
      'assessed': assessed,
      'coverage': 0.7,
      'completed_repetitions': scores.length,
      'target_repetitions': target,
      'overall_score': overall,
      'range_score': 90.0,
      'tempo_score': 90.0,
      'smoothness_score': 90.0,
      'symmetry_score': 90.0,
      if (keepsRepetitions)
        'repetitions': <Object?>[
          for (final MotionSessionRep rep in _reps(scores)) rep.toJson(),
        ],
      'reason_codes': <Object?>[],
      'cue_counts': <String, Object?>{},
    };

    test('of an old record is not marked down for stopping early', () {
      final MotionSessionRecord record = MotionSessionRecord.fromJson(
        stored(<Map<String, Object?>>[
          step(_exerciseId, <double>[90, 80, 100], target: 5, overall: 54),
        ], overall: 54),
      );
      expect(record.steps.single.overallScore, 90);
      expect(record.overallScore, 90);
      // Reading what this version writes changes nothing more.
      final MotionSessionRecord again = MotionSessionRecord.fromJson(
        record.toLocalJson(),
      );
      expect(again.toLocalJson(), record.toLocalJson());
    });

    test('of a record without repetitions comes from its parts', () {
      Map<String, Object?> old(int target) => stored(<Map<String, Object?>>[
        step(
          _exerciseId,
          <double>[0, 0, 0],
          target: target,
          overall: 54,
          keepsRepetitions: false,
        ),
      ], overall: 54);
      final MotionSessionRecord short = MotionSessionRecord.fromJson(old(5));
      expect(short.steps.single.overallScore, closeTo(90, 1e-9));
      expect(short.overallScore, closeTo(90, 1e-9));
      expect(
        MotionSessionRecord.fromJson(short.toLocalJson()).overallScore,
        closeTo(90, 1e-9),
      );
      // A complete exercise was never marked down.
      expect(MotionSessionRecord.fromJson(old(3)).overallScore, 54);
    });

    test('needs three repetitions and a measured reference', () {
      final MotionSessionRecord record = MotionSessionRecord.fromJson(
        stored(<Map<String, Object?>>[
          step(_exerciseId, <double>[90, 80], overall: 57),
          step('seated_alternating_march', <double>[70, 70, 70], overall: 70),
          step('sit_to_stand', <double>[100], overall: 33),
        ], overall: 53),
      );
      expect(
        record.steps.map((MotionSessionStep step) => step.overallScore),
        <double?>[null, null, null],
      );
      // The three measured repetitions together do support one.
      expect(record.overallScore, 90);
    });

    test('is the same number in the backup, without parts that have none', () {
      final MotionSessionRecord record = MotionSessionRecord.fromJson(
        stored(<Map<String, Object?>>[
          step(_exerciseId, <double>[90, 80, 100], target: 5, overall: 54),
          step('seated_alternating_march', <double>[70, 70, 70], overall: 70),
        ], overall: 62),
      );
      final Map<String, Object?> backup = record.toJson();
      final List<Map<String, Object?>> steps =
          (backup['steps']! as List<Object?>).cast<Map<String, Object?>>();
      expect(backup['overall_score'], 90);
      expect(steps.first['overall_score'], 90);
      expect(steps.first['range_score'], 90);
      expect(steps.last['overall_score'], isNull);
      expect(steps.last['range_score'], isNull);
      // This device keeps them.
      final Map<String, Object?> local =
          (record.toLocalJson()['steps']! as List<Object?>).last!
              as Map<String, Object?>;
      expect(local['range_score'], 90);
    });

    test('of an exercise from a newer version stays as it was stored', () {
      final MotionSessionRecord record = MotionSessionRecord.fromJson(
        stored(<Map<String, Object?>>[
          step('seated_ankle_circles', <double>[40, 40], overall: 77),
        ], overall: 77),
      );
      expect(record.steps.single.overallScore, 77);
      expect(record.overallScore, 77);
    });

    test('repetitions refused for low coverage count as measured', () {
      final MotionSessionRecord record = MotionSessionRecord.fromJson(
        stored(<Map<String, Object?>>[
          step(_exerciseId, <double>[90, 80, 100], assessed: false),
        ]),
      );
      expect(record.steps.single.assessed, isTrue);
      expect(record.assessedSteps, 1);
      expect(record.overallScore, 90);
    });

    test('of a routine is compared with the last completed one', () async {
      final MotionSessionHistory history = MotionSessionHistory();
      MotionSessionRecord at(int day, double score, {bool early = false}) =>
          MotionSessionRecord.fromJson(<String, Object?>{
            ...stored(<Map<String, Object?>>[
              step(_exerciseId, <double>[score, score, score], overall: score),
            ], endedEarly: early),
            'id': '$day',
            'completed_at': DateTime.utc(2026, 12, day).toIso8601String(),
          });
      await history.mergeFromCloud(<MotionSessionRecord>[
        at(1, 60),
        at(2, 70),
        at(3, 20, early: true),
        _reported(day: 4, score: 95),
      ]);
      expect(history.resultBefore(at(5, 80))!.score, 70);
      expect(history.resultBefore(_reported(day: 6))!.score, 95);
    });
  });

  group('How an exercise ended', () {
    MotionSessionStep step(int done, {MotionStepStatus? status}) =>
        MotionSessionStep(
          exerciseId: _exerciseId,
          assessed: done > 0,
          completedRepetitions: done,
          targetRepetitions: 3,
          status: status,
          overallScore: null,
          rangeScore: null,
          tempoScore: null,
          smoothnessScore: null,
          symmetryScore: null,
        );
    MotionSessionRecord record(
      List<MotionSessionStep> steps, {
      bool endedEarly = false,
      List<String> focus = const <String>[],
    }) => MotionSessionRecord(
      id: '1',
      completedAt: DateTime.utc(2026, 12),
      routineId: 'seated_foundation',
      routineName: 'Seated foundation',
      engineVersion: '0.5.0',
      overallScore: null,
      endedEarly: endedEarly,
      assessedSteps: 1,
      totalSteps: steps.length,
      strengths: const <String>[],
      focusAreas: focus,
      steps: steps,
    );

    test('survives storage and stays out of older records', () {
      final MotionSessionRecord saved = MotionSessionRecord.fromJson(
        record(<MotionSessionStep>[
          for (final MotionStepStatus status in MotionStepStatus.values)
            step(0, status: status),
        ]).toLocalJson(),
      );
      expect(
        saved.steps.map((MotionSessionStep step) => step.status),
        MotionStepStatus.values,
      );
      expect(step(0).toJson(isBackup: false), isNot(contains('status')));
    });

    test('is read from the counts of an older record', () {
      final MotionSessionRecord old = record(<MotionSessionStep>[
        step(3),
        step(1),
        step(2),
      ], endedEarly: true);
      expect(old.steps.map(old.statusOf), <MotionStepStatus?>[
        MotionStepStatus.completed,
        null,
        MotionStepStatus.endedEarly,
      ]);
      // It stored only the exercises that were reached.
      expect(old.plannedSteps, isNull);
      expect(record(<MotionSessionStep>[step(3)]).plannedSteps, 1);
    });

    test('decides whether camera advice is shown', () {
      const String advice =
          'Some exercises could not be measured. Keep your whole body in view '
          'of the camera.';
      final String range = focusTexts['range']!;
      expect(
        record(
          <MotionSessionStep>[step(3)],
          focus: <String>[range, advice],
        ).suggestions,
        <String>[range],
      );
    });
  });

  group('Earlier sessions of the person', () {
    MotionSessionRecord at(
      int day,
      double range, {
      int count = 4,
      double coverage = 1,
      String engineVersion = '0.5.0',
    }) => MotionSessionRecord.fromMotionCheck(
      id: '$day',
      exerciseId: _exerciseId,
      exerciseTitle: 'Arm raises',
      completedAt: DateTime.utc(2026, 12, day),
      assessed: true,
      coverage: coverage,
      targetRepetitions: 5,
      engineVersion: engineVersion,
      repetitions: _reps(List<double>.filled(count, 80), range: range),
    );
    late MotionSessionHistory history;
    setUp(() async {
      history = MotionSessionHistory();
      await history.mergeFromCloud(<MotionSessionRecord>[
        for (final (int index, double range) in <double>[
          10,
          60,
          62,
          58,
          90,
          60,
        ].indexed)
          at(index + 1, range),
        at(7, 10, count: 2),
      ]);
    });
    RangeComparison? compare(MotionSessionRecord record) =>
        history.rangeComparedWithEarlier(record, record.steps.single);

    test('give the usual range, from the last three with a repetition', () {
      // Sessions 5 to 7 have ranges of 90, 60, and 10 percent.
      expect(
        usualRangeOf(_exerciseId, history.entries),
        closeTo(60 * 0.7, 1e-9),
      );
      expect(
        history.usualRangeBefore(at(5, 60), _exerciseId),
        closeTo(60 * 0.7, 1e-9),
      );
      expect(
        history.usualRangeBefore(at(3, 60), _exerciseId),
        isNull,
        reason: 'Two sessions show no habit.',
      );
      expect(usualRangeOf('sit_to_stand', history.entries), isNull);
    });

    test('are not compared in the first sessions of a new counter', () async {
      // Smaller repetitions count since this version, so the typical range can
      // fall although the person moves as before.
      MotionSessionRecord now(int day) =>
          at(day, 30, engineVersion: motionCoachEngineVersion);
      for (int day = 8; day <= 10; day++) {
        expect(compare(now(day)), isNull, reason: 'session of day $day');
        await history.add(now(day));
      }
      expect(compare(now(11)), isNotNull);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final MotionSessionHistory first = MotionSessionHistory();
      for (int day = 1; day <= 3; day++) {
        await first.add(at(day, 60, engineVersion: motionCoachEngineVersion));
      }
      final MotionSessionRecord next = at(
        4,
        60,
        engineVersion: motionCoachEngineVersion,
      );
      expect(
        first.rangeComparedWithEarlier(next, next.steps.single),
        isNotNull,
        reason: 'There is no earlier version to differ from.',
      );
    });

    test('are compared in words that the measurement supports', () {
      expect(compare(at(9, 64))!.change, RangeChange.similar);
      expect(compare(at(9, 64))!.sessions, 5);
      expect(compare(at(9, 80))!.change, RangeChange.larger);
      expect(compare(at(9, 30))!.change, RangeChange.smaller);
      // A smaller range needs a clear view, four repetitions, and a clear
      // difference.
      expect(compare(at(9, 46)), isNull);
      expect(compare(at(9, 30, count: 3)), isNull);
      expect(compare(at(9, 30, coverage: 0.9)), isNull);
      expect(compare(at(1, 60)), isNull);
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
  'provenance_label':
      'Motion Coach compared your movements with a video demonstration of the '
      'exercise',
  'score': 77.0,
};

/// Measured repetitions with these scores, all at [range] percent.
List<MotionSessionRep> _reps(List<double> scores, {double range = 95}) =>
    <MotionSessionRep>[
      for (final (int index, double score) in scores.indexed)
        MotionSessionRep(
          index: index + 1,
          side: 'both',
          romDeg: range * 0.7,
          romPctOfReference: range,
          tempoSeconds: 4,
          overallScore: score,
        ),
    ];

MotionSessionRecord _reported({
  int day = 1,
  double score = 77,
  String exerciseId = _exerciseId,
  String engineVersion = '0.4.0',
  bool isDateKnown = true,
  double range = 95,
}) => MotionSessionRecord.fromMotionCheck(
  isDateKnown: isDateKnown,
  exerciseId: exerciseId,
  exerciseTitle: 'Seated bilateral arm raise',
  completedAt: DateTime.utc(2026, 12, day),
  assessed: true,
  coverage: 1,
  targetRepetitions: 3,
  engineVersion: engineVersion,
  repetitions: _reps(<double>[score, score, score], range: range),
  report: SessionReport.fromJson(<String, Object?>{..._report, 'score': score}),
);

/// A `session-evaluation.v1` document with one assessed and one unassessed
/// step, matching what the engine emits.
Map<String, Object?> _evaluation({required double score}) => <String, Object?>{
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
        'overall': score,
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
              'overall': score,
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
