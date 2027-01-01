import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/practice_week.dart'
    show motionSessionIdPrefix;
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
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton.recoverySessions.clear();
    // Home has its cards once there is a record.
    singleton.log.add(['08:10, 23 December 2026', 'Tremor', 'Mild']);
    singleton.logIDs.add('l1');
    addTearDown(singleton.log.clear);
    addTearDown(singleton.logIDs.clear);
  });

  Future<void> showApp(
    WidgetTester tester,
    Widget screen, {
    double textScale = 1,
    ThemeMode mode = ThemeMode.light,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      darkTheme: AppTheme.darkTheme(),
      themeMode: mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(body: screen),
    ),
  );

  for (final (name, screen, opens) in [
    ('Home', const HomeScreen(), MotionCoachHomeScreen),
    // The card on Practice names an exercise from the first visit on.
    ('Practice', const RecoveryScreen(), MotionExercisePage),
  ]) {
    testWidgets('$name opens Motion Coach directly', (tester) async {
      await showApp(tester, screen);
      // On Home, Motion Coach follows the day's primary content, so it can sit
      // below the fold.
      await tester.scrollUntilVisible(
        find.text('Motion Coach'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      // The section tabs of Practice cover the start of the page.
      await tester.ensureVisible(find.text('Motion Coach'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Motion Coach'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(opens), findsOneWidget);
    });
  }

  testWidgets('Home keeps Motion Coach reachable with larger text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await showApp(tester, const HomeScreen(), textScale: 2);
    await tester.scrollUntilVisible(
      find.text('Motion Coach'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Motion Coach').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Practice keeps Motion Coach reachable with larger text in dark mode',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await showApp(
        tester,
        const RecoveryScreen(),
        textScale: 2,
        mode: ThemeMode.dark,
      );
      for (final text in ['Motion Coach', 'Log an activity']) {
        await tester.scrollUntilVisible(
          find.text(text),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(text).hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Home and Practice hide the camera entry on desktop',
    (tester) async {
      await showApp(tester, const HomeScreen());
      expect(find.text('Motion Coach'), findsNothing);
      await showApp(tester, const RecoveryScreen());
      expect(find.text('Motion Coach'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets('Practice history opens the matching saved motion result', (
    tester,
  ) async {
    final completedAt = DateTime.now();
    final record = MotionSessionRecord(
      id: '92e102ec-8151-442d-ac2c-3ab800e3592a',
      completedAt: completedAt,
      routineId: 'seated_foundation',
      routineName: 'Seated foundation',
      engineVersion: '0.3.0',
      overallScore: 81,
      assessedSteps: 1,
      totalSteps: 1,
      strengths: const [],
      focusAreas: const [],
      steps: const [],
    );
    await MotionSessionHistory.shared.add(record);
    singleton.recoverySessions.addAll([
      {
        'id': record.id,
        'type': Singleton.recoveryTypePhysical,
        'video_id': '${motionSessionIdPrefix}seated_foundation',
        'title': 'Motion coach: Seated foundation',
        'completed_at': completedAt.toIso8601String(),
      },
      {
        'id': 'unlinked-motion-row',
        'type': Singleton.recoveryTypePhysical,
        'video_id': '${motionSessionIdPrefix}full_body',
        'title': 'Motion coach: Whole-body movement',
        'completed_at': completedAt.toIso8601String(),
      },
    ]);
    await showApp(tester, const RecoveryScreen());
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    final resultAction = find.bySemanticsLabel(
      RegExp('^View results for Seated foundation, Motion Coach routine'),
    );
    await tester.scrollUntilVisible(
      find.text('Whole-body movement'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(resultAction, findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^View results for Whole-body')),
      findsNothing,
    );

    await tester.ensureVisible(resultAction);
    await tester.tap(resultAction);
    await tester.pumpAndSettle();

    final result = tester.widget<MotionRoutineResultsScreen>(
      find.byType(MotionRoutineResultsScreen),
    );
    expect(result.record, same(record));
  });
}
