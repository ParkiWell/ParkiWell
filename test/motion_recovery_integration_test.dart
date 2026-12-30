import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Recovery/recovery_data.dart' show practiceWeekOf;
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_save.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
  });

  setUp(() {
    singleton.recoverySessions.clear();
    singleton.weeklyPhysicalExerciseGoal = 4;
    singleton.weeklySpeechExerciseGoal = 4;
  });

  group('Motion Coach practice history', () {
    test('a coach result links to one Recovery entry even on retry', () async {
      const id = '7deb310c-4d3b-4295-b84f-e760edbe8119';
      for (int index = 0; index < 2; index++) {
        await singleton.recordMotionCoachSession(
          routineId: 'seated_foundation',
          title: 'Motion coach: Seated foundation',
          recordId: id,
        );
      }
      expect(singleton.recoverySessions.single['id'], id);
      expect(practiceWeekOf(singleton, DateTime.now()).movementDone, 1);
    });

    test('a completed session counts as a physical recovery session', () async {
      await singleton.recordMotionCoachSession(
        routineId: 'seated_foundation',
        title: 'Motion coach: Seated foundation',
      );

      expect(singleton.recoverySessions, hasLength(1));
      final Map<String, dynamic> session = singleton.recoverySessions.single;
      expect(session['type'], Singleton.recoveryTypePhysical);
      expect(
        session['video_id'],
        '${Singleton.motionSessionIdPrefix}seated_foundation',
      );
      expect(session['title'], 'Motion coach: Seated foundation');
      expect(practiceWeekOf(singleton, DateTime.now()).movementDone, 1);
    });

    test(
      'a single-exercise routine id syncs as a bounded stable digest',
      () async {
        // Every single-exercise routine id ('single_<exerciseId>') exceeds
        // the 32-char recovery video_id cap; the bridge must hash, not
        // truncate into colliding prefixes.
        await singleton.recordMotionCoachSession(
          routineId: 'single_seated_bilateral_lateral_arm_raise',
          title: 'Motion coach: Seated bilateral arm raise',
        );
        await singleton.recordMotionCoachSession(
          routineId: 'single_seated_bilateral_lateral_arm_raise',
          title: 'Motion coach: Seated bilateral arm raise',
        );
        await singleton.recordMotionCoachSession(
          routineId: 'single_seated_bilateral_forward_reach',
          title: 'Motion coach: Seated forward reach',
        );

        final List<String> ids = <String>[
          for (final Map<String, dynamic> session in singleton.recoverySessions)
            session['video_id'] as String,
        ];
        for (final String id in ids) {
          expect(id.length, lessThanOrEqualTo(32));
          expect(id, startsWith('${Singleton.motionSessionIdPrefix}h:'));
        }
        // Deterministic for the same routine, distinct across routines.
        expect(ids[0], ids[1]);
        expect(ids[0], isNot(ids[2]));
      },
    );

    test('rejects blank identity and future completion times', () async {
      await singleton.recordMotionCoachSession(routineId: '  ', title: 'x');
      await singleton.recordMotionCoachSession(routineId: 'r', title: '  ');
      await singleton.recordMotionCoachSession(
        routineId: 'seated_foundation',
        title: 'Motion coach: Seated foundation',
        completedAt: DateTime.now().add(const Duration(hours: 2)),
      );

      expect(singleton.recoverySessions, isEmpty);
    });

    test('motion sessions survive a snapshot round trip', () async {
      // Backup export/import funnels through the same normalization as the
      // startup cache hydration and cloud restore; before motion ids were
      // allowed through it, this round trip silently dropped the session.
      await singleton.recordMotionCoachSession(
        routineId: 'full_body',
        title: 'Motion coach: Full body',
      );
      // A restore also brings back the changes that wait for upload. An
      // identifier of its own shows that this session came from the file.
      const String id = '3f0c1c1e-5b0e-4b57-9d3c-2f6f2f0f7a11';
      final String backup = (await singleton.exportBackupJson()).replaceAll(
        singleton.recoverySessions.single['id'] as String,
        id,
      );
      singleton.recoverySessions.clear();

      expect(await singleton.importBackupJson(backup), isTrue);

      expect(
        singleton.recoverySessions.singleWhere(
          (Map<String, dynamic> session) => session['id'] == id,
        ),
        allOf(
          containsPair(
            'video_id',
            '${Singleton.motionSessionIdPrefix}full_body',
          ),
          containsPair('type', Singleton.recoveryTypePhysical),
        ),
      );
    });

    test(
      'an exercise without the camera survives the same round trip',
      () async {
        final String id = await logManualExercise(sitToStandExercise);
        final Map<String, dynamic> before = <String, dynamic>{
          ...singleton.recoverySessions.single,
        };
        expect(before['id'], id);
        expect(
          manualExerciseFor(before['video_id'] as String),
          same(sitToStandExercise),
        );
        final String backup = await singleton.exportBackupJson();
        singleton.recoverySessions.clear();

        expect(await singleton.importBackupJson(backup), isTrue);
        final Map<String, dynamic> after = singleton.recoverySessions
            .singleWhere((Map<String, dynamic> session) => session['id'] == id);
        expect(after['video_id'], before['video_id']);
        expect(after['title'], 'Motion coach: Sit to stand');
        expect(after['type'], Singleton.recoveryTypePhysical);
      },
    );

    test(
      'YouTube sessions still normalize through the same round trip',
      () async {
        await singleton.recordPhysicalExerciseSession('AZV3_NfcpVs');
        final String backup = await singleton.exportBackupJson();
        singleton.recoverySessions.clear();

        expect(await singleton.importBackupJson(backup), isTrue);
        expect(
          singleton.recoverySessions.where(
            (Map<String, dynamic> session) =>
                session['video_id'] == 'AZV3_NfcpVs',
          ),
          hasLength(1),
        );
      },
    );
  });

  testWidgets('an open history links to a result once it arrives', (
    tester,
  ) async {
    const id = '7deb310c-4d3b-4295-b84f-e760edbe8119';
    // The encrypted cache writes in real time.
    await tester.runAsync(
      () => singleton.recordMotionCoachSession(
        routineId: 'seated_foundation',
        title: 'Motion coach: Seated foundation',
        recordId: id,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: const Scaffold(body: RecoveryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('Seated foundation'), findsOneWidget);
    expect(find.text('View results'), findsNothing);

    await tester.runAsync(
      () => MotionSessionHistory.shared.add(
        MotionSessionRecord.fromMotionCheck(
          id: id,
          exerciseId: seatedArmRaiseExercise.exerciseId,
          exerciseTitle: 'Arm raises',
          completedAt: DateTime.now(),
          assessed: false,
          coverage: 1,
          completedRepetitions: 3,
          targetRepetitions: 3,
          engineVersion: '0.5.0',
          repetitions: const <MotionSessionRep>[],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('View results'), findsOneWidget);
    await tester.runAsync(MotionSessionHistory.shared.clear);
  });

  testWidgets('a session logged by hand can be undone', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: const Scaffold(body: RecoveryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final log = find.text('Log a completed session');
    await tester.ensureVisible(log);
    await tester.pumpAndSettle();
    await tester.tap(log);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Movement video'));
    await tester.pumpAndSettle();
    Finder inSheet(Finder finder) =>
        find.descendant(of: find.byType(BottomSheet), matching: finder);
    final video = inSheet(find.text('Chair Workout for Balance'));
    await tester.scrollUntilVisible(
      video,
      160,
      scrollable: inSheet(find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(video);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to history'));
    // The save and the removal wait for the encrypted cache.
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    expect(singleton.recoverySessions, hasLength(1));
    expect(
      find.text('Chair Workout for Balance added to your history'),
      findsOneWidget,
    );

    await tester.tap(find.text('Undo'));
    await settle();
    expect(singleton.recoverySessions, isEmpty);
  });
}
