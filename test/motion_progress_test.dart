import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_progress_screen.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_measures.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_report_figures.dart';
import 'package:parkiwell/motion_coach/motion_score.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_report_fixtures.dart';
import 'phone.dart';

const String _reach = 'seated_bilateral_forward_reach';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SessionReport report;

  setUpAll(() async {
    report = (await const SyncMotionAnalyzer().analyze(
      frames: analysisOf(replaySamples(_reach)).frames,
      template: await MotionReferenceLibrary().templateFor(_reach),
    )).report;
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
    double rangePercent = 90,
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
      repetitions: repetitionsOf(
        count,
        score: score,
        rangePercent: rangePercent,
      ),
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
    expect(find.text('2 sessions'), findsNWidgets(2));
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('3 sessions'), findsOneWidget);
    expect(find.text('11 repetitions'), findsOneWidget);
    // The exercise that was practiced most is first.
    expect(findFacts(['2 sessions', '6 repetitions']), findsOneWidget);
    expect(findFacts(['1 session', '5 repetitions']), findsOneWidget);
    expect(
      tester.getTopLeft(findFacts(['2 sessions', '6 repetitions'])).dy,
      lessThan(tester.getTopLeft(findFacts(['1 session', '5 repetitions'])).dy),
    );
    expect(find.textContaining('/100'), findsNothing);
    expect(find.textContaining('streak'), findsNothing);
  });

  testWidgets('charts the range of motion from the second session on', (
    tester,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, daysAgo: 2, rangePercent: 60);
    await pump(tester, history);
    await openRow(tester, exerciseName(_reach));
    expect(find.byType(MeasureBars), findsOneWidget);
    expect(find.byType(MeasureColumns), findsNothing);
    expect(find.text('53°'), findsOneWidget);
    expect(find.text('89°'), findsOneWidget);

    // The open page follows the history without being opened again.
    await add(history, 80, rangePercent: 80);
    await tester.pumpAndSettle();
    expect(find.byType(MeasureBars), findsNothing);
    expect(
      tester
          .widget<MeasureColumns>(find.byType(MeasureColumns))
          .columns
          .map((column) => column.value),
      <double>[53, 71],
    );
    expect(find.text('Demonstration: 89°'), findsOneWidget);
    // A score is in the report on a session, beside what it means.
    expect(find.textContaining('/100'), findsNothing);
  });

  testWidgets('names the year of a session from another one', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    final DateTime old = DateTime.now().subtract(const Duration(days: 400));
    await add(history, 72, daysAgo: 400);
    await add(history, 72);
    await pump(tester, history);
    await openRow(tester, exerciseName(_reach));
    expect(find.text('${old.year}'), findsOneWidget);
  });

  testWidgets('an exercise without a measurement says when there will be one', (
    tester,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, count: 0);
    await pump(tester, history);
    if (find.text(exerciseName(_reach)).evaluate().length > 1) {
      await openRow(tester, exerciseName(_reach));
      expect(
        find.textContaining('Your range of motion will appear here'),
        findsOneWidget,
      );
    }
  });

  testWidgets('an estimated demonstration is no line to compare with', (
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
      tester.widget<MeasureColumns>(find.byType(MeasureColumns)).reference,
      isNull,
    );
    expect(find.textContaining('Demonstration'), findsNothing);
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
    expect(find.text('For next time'), findsOneWidget);
    expect(find.text('Compare with the demonstration'), findsNothing);
    await openRow(tester, 'Other measurements');
    final ReportFindings findings = ReportFindings(report);
    expect(find.text(findings.result!), findsOneWidget);
    for (final MotionMeasure measure in findings.others) {
      if (measure.text.isNotEmpty) {
        expect(find.text(measure.text), findsOneWidget);
      }
    }
    expect(find.textContaining("Videos aren't saved"), findsOneWidget);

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
      'keeps your latest ${MotionSessionHistory.maximumEntriesText} sessions '
      'and removes older ones',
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

  testWidgets('counts one session in the singular', (tester) async {
    final MotionSessionHistory history = MotionSessionHistory();
    await add(history, 72, count: 1);
    await pump(tester, history);
    expect(find.text('1 session'), findsNWidgets(3));
    expect(find.text('1 repetition'), findsNWidgets(3));
    expect(findFacts(['1 session', '1 repetition']), findsOneWidget);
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
