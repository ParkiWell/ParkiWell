import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_progress_screen.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_report_trend.dart';
import 'package:parkiwell/motion_coach/motion_score.dart';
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
    String engineVersion = '0.5.0',
    int count = 3,
  }) => history.add(
    MotionSessionRecord.fromMotionCheck(
      exerciseId: exerciseId,
      exerciseTitle: motionExerciseById(exerciseId).title,
      completedAt: DateTime.now().subtract(Duration(days: daysAgo)),
      assessed: true,
      coverage: 1,
      targetRepetitions: 3,
      engineVersion: engineVersion,
      status: MotionStepStatus.completed,
      repetitions: repetitionsOf(count, score: score),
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
    expect(find.text('No results yet'), findsOneWidget);
    expect(find.text('Choose an exercise'), findsOneWidget);
  });

  testWidgets('leads with sessions and repetitions, and shows no score', (
    tester,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 60, daysAgo: 40);
    await add(history, 72);
    await add(history, 90, exerciseId: 'sit_to_stand', count: 5);
    await pump(tester, history);

    expect(find.text('Motion Coach results'), findsOneWidget);
    expect(find.text('2 sessions'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('3 sessions'), findsOneWidget);
    expect(find.text('11 repetitions'), findsOneWidget);
    // The exercise that was practiced most is first.
    expect(find.text('2 sessions · 6 repetitions'), findsOneWidget);
    expect(find.text('1 session · 5 repetitions'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('2 sessions · 6 repetitions')).dy,
      lessThan(tester.getTopLeft(find.text('1 session · 5 repetitions')).dy),
    );
    expect(find.textContaining('/100'), findsNothing);
    expect(find.textContaining('streak'), findsNothing);
  });

  testWidgets('one or two scores are not called a trend', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, daysAgo: 2);
    await pump(tester, history);
    await openRow(tester, exerciseName(_reach));
    expect(
      find.text(
        'The latest score was 72/100. A chart appears after 3 scored sessions.',
      ),
      findsOneWidget,
    );

    // The open page follows the history without being opened again.
    await add(history, 80);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'The latest score was 80/100, and the one before it was 72/100.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('average of the'), findsNothing);
  });

  testWidgets('a session with two repetitions has no score', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, count: 2);
    await pump(tester, history);
    await openRow(tester, exerciseName(_reach));
    expect(
      find.text(
        'A score needs a session with at least 3 measured repetitions.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an exercise with an estimated reference has no score', (
    tester,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory();
    for (int day = 0; day < 3; day += 1) {
      await add(
        history,
        80,
        daysAgo: day,
        exerciseId: 'seated_alternating_march',
      );
    }
    await pump(tester, history);
    await openRow(tester, 'Marching');
    expect(
      find.text(
        'The reference movement for this exercise is an estimate, so there '
        'is no score.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('/100'), findsNothing);
  });

  testWidgets('says when earlier scores cannot be compared', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    for (final (int day, double score) in <(int, double)>[(9, 40), (8, 42)]) {
      await add(history, score, daysAgo: day, engineVersion: '0.3.0');
    }
    await add(history, 90, daysAgo: 3);
    await pump(tester, history);
    await openRow(tester, exerciseName(_reach));
    final Finder note = find.textContaining(
      '2 earlier scores came from a different version of Motion Coach, so '
      "they aren't compared here.",
    );
    expect(note, findsOneWidget);
    expect(find.textContaining('the one before it'), findsNothing);

    await add(history, 88);
    await tester.pumpAndSettle();
    expect(note, findsOneWidget);
    expect(find.textContaining('the one before it was 90/100'), findsOneWidget);
  });

  testWidgets('charts the scores of one exercise', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 60, daysAgo: 9);
    await add(history, 70, daysAgo: 6);
    await add(history, 82, daysAgo: 3);
    await add(history, 90, exerciseId: 'sit_to_stand');
    await pump(tester, history);
    await openRow(tester, exerciseName(_reach));
    final SemanticsHandle semantics = tester.ensureSemantics();
    expect(
      find.text(
        'The latest score was 82/100, 17 points higher than the average of '
        'the 2 sessions before it (65/100).',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('60, 70, 82')), findsOneWidget);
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
    await tester.tap(
      find.bySemanticsLabel(
        RegExp(r'^Forward reaches\. Today, .*3 repetitions$'),
      ),
    );
    await tester.pumpAndSettle();
    semantics.dispose();
    expect(find.byType(StoredMotionReportScreen), findsOneWidget);
    expect(find.text('Suggested focus'), findsOneWidget);
    await openRow(tester, 'Measurements');
    await openRow(tester, 'About these results');
    for (final ReportSection section in report.sections) {
      expect(find.text(section.text), findsOneWidget);
    }
    expect(find.textContaining('Videos are not kept'), findsOneWidget);

    await tester.tap(find.text('Delete this result'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete result'));
    await tester.pumpAndSettle();
    expect(history.entries, isEmpty);
    expect(find.text('No results yet'), findsOneWidget);
  });

  testWidgets('says that old sessions are removed before that happens', (
    tester,
  ) async {
    const int limit = MotionSessionHistory.maximumEntries;
    Future<MotionSessionHistory> holding(int count) async {
      final MotionSessionHistory history = MotionSessionHistory();
      await history.mergeFromCloud(<MotionSessionRecord>[
        for (int i = 0; i < count; i += 1)
          MotionSessionRecord.fromMotionCheck(
            id: '$i',
            exerciseId: _reach,
            exerciseTitle: 'Forward reach',
            completedAt: DateTime.now().subtract(Duration(days: i)),
            assessed: true,
            coverage: 1,
            targetRepetitions: 3,
            engineVersion: '0.4.0',
            repetitions: const <MotionSessionRep>[],
          ),
      ]);
      return history;
    }

    final Finder note = find.textContaining(
      'keeps your latest $limit sessions and removes the oldest ones',
    );
    for (final (int count, Matcher shown) in <(int, Matcher)>[
      (limit - 100, findsNothing),
      (limit - 10, findsOneWidget),
    ]) {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final MotionSessionHistory? history = await tester.runAsync(
        () => holding(count),
      );
      await tester.pumpWidget(const SizedBox());
      await pump(tester, history!);
      expect(note, shown);
    }
  });

  testWidgets('older sessions without a report still open', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 80, withReport: false);
    await pump(tester, history);
    await tester.tap(find.textContaining(RegExp('^Today, ')).last);
    await tester.pumpAndSettle();
    expect(find.byType(MotionRoutineResultsScreen), findsOneWidget);
  });

  testWidgets('describes how the scores changed', (tester) async {
    Future<void> show(List<double> scores) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: SingleChildScrollView(
          child: MotionReportTrend(
            sessions: <ScoredSession>[
              for (final (int day, double score) in scores.indexed)
                (score: score, completedAt: DateTime(2024, 3, day + 1)),
            ],
          ),
        ),
      ),
    );

    await show(<double>[60, 90, 64]);
    expect(
      find.text(
        'The latest score was 64/100, 11 points lower than the average of the '
        '2 sessions before it (75/100).',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('3 scored sessions'), findsOneWidget);
    // The year is written out when it is another one.
    expect(find.text('Mar 1, 2024'), findsOneWidget);

    await show(<double>[80, 70, 77]);
    expect(
      find.text(
        'The latest score was 77/100, similar to the average of the 2 sessions '
        'before it (75/100).',
      ),
      findsOneWidget,
    );

    await show(List<double>.filled(15, 70));
    expect(find.text('Last 12 scored sessions'), findsOneWidget);
  });

  testWidgets('counts one session in the singular', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, count: 1);
    await pump(tester, history);
    expect(find.text('1 session'), findsNWidgets(2));
    expect(find.text('1 repetition'), findsNWidgets(2));
    expect(find.text('1 session · 1 repetition'), findsOneWidget);
  });

  testWidgets('writes the day and time of a session', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext built) {
            context = built;
            return const SizedBox();
          },
        ),
      ),
    );
    final DateTime now = DateTime(2026, 1, 1, 20);
    String label(DateTime at) => sessionTimeLabel(context, at, now: now);
    expect(label(DateTime(2026, 1, 1, 19, 29)), 'Today, 7:29\u00A0PM');
    expect(label(DateTime(2025, 12, 31, 11, 30)), 'Yesterday, 11:30\u00A0AM');
    expect(label(DateTime(2025, 12, 26, 18, 45)), 'Dec 26, 2025, 6:45\u00A0PM');
  });
}
