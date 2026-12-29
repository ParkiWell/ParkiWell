import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_progress_screen.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_report_fixtures.dart';

const String _reach = 'seated_bilateral_forward_reach';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SessionReport report;

  setUpAll(() async {
    final MotionExerciseDefinition exercise = motionExerciseById(_reach);
    report = (await const SyncMotionAnalyzer().analyze(
      frames: analysisOf(replaySamples(_reach)).framesFor(exercise.engineSpec),
      width: 480,
      height: 640,
      template: await MotionReferenceLibrary().templateFor(_reach),
    )).report!;
  });

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> add(
    MotionSessionHistory history,
    double score, {
    int daysAgo = 0,
    String exerciseId = _reach,
    bool withReport = true,
  }) => history.add(
    MotionSessionRecord.fromMotionCheck(
      exerciseId: exerciseId,
      exerciseTitle: motionExerciseById(exerciseId).title,
      completedAt: DateTime.now().subtract(Duration(days: daysAgo)),
      assessed: true,
      coverage: 1,
      targetRepetitions: 3,
      engineVersion: '0.4.0',
      repetitions: const <MotionSessionRep>[],
      report: withReport
          ? SessionReport.fromJson(<String, Object?>{
              ...report.toJson(),
              'exercise_id': exerciseId,
              'score': score,
            })
          : null,
    ),
  );

  Future<void> pump(WidgetTester tester, MotionSessionHistory history) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(402, 2600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: MotionProgressScreen(history: history),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('invites a first session when there is none', (tester) async {
    await pump(tester, MotionSessionHistory());
    expect(find.text('Your first session starts this page'), findsOneWidget);
    expect(find.text('Choose an exercise'), findsOneWidget);
  });

  testWidgets('one or two scores are not called a trend', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, daysAgo: 2);
    await pump(tester, history);
    expect(find.text('Your first score'), findsOneWidget);
    expect(find.textContaining('Two more sessions'), findsOneWidget);

    await add(history, 80);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, history);
    expect(find.text('Before that, 72'), findsOneWidget);
    expect(find.textContaining('from your first'), findsNothing);
  });

  testWidgets('leads with the exercise practiced most', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 60, daysAgo: 9);
    await add(history, 70, daysAgo: 6);
    await add(history, 82, daysAgo: 3);
    await add(history, 90, exerciseId: 'sit_to_stand');
    await pump(tester, history);
    final SemanticsHandle semantics = tester.ensureSemantics();
    expect(find.text('Up 22 from your first'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('60, 70, 82')), findsOneWidget);
    expect(find.text('Day streak'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);

    // Another exercise can take the lead.
    await tester.tap(find.text('Scored once'));
    await tester.pumpAndSettle();
    expect(find.text('Your first score'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('opens the stored report, and drops it once deleted', (
    tester,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 84);
    await pump(tester, history);
    tester.view.physicalSize = const Size(402, 9000);
    await tester.pumpAndSettle();
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Forward reach\. .*84$')));
    await tester.pumpAndSettle();
    semantics.dispose();
    expect(find.byType(StoredMotionReportScreen), findsOneWidget);
    expect(find.text(report.headline), findsOneWidget);
    for (final ReportSection section in report.sections) {
      expect(find.text(section.text), findsOneWidget);
    }
    expect(find.textContaining('Videos are never kept'), findsOneWidget);

    await tester.tap(find.text('Delete this result'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(history.entries, isEmpty);
    expect(find.text('Your first session starts this page'), findsOneWidget);
  });

  testWidgets('older sessions without a report still open', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 0, withReport: false);
    await pump(tester, history);
    expect(find.textContaining('latest, out of 100'), findsNothing);
    await tester.tap(find.text(motionExerciseById(_reach).title));
    await tester.pumpAndSettle();
    expect(find.byType(MotionRoutineResultsScreen), findsOneWidget);
  });
}
