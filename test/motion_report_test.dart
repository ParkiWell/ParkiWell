import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_feedback_copy.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_report_compare.dart';
import 'package:parkiwell/motion_coach/motion_report_controller.dart';
import 'package:parkiwell/motion_coach/motion_report_evidence.dart';
import 'package:parkiwell/motion_coach/motion_report_launcher.dart';
import 'package:parkiwell/motion_coach/motion_report_measures.dart';
import 'package:parkiwell/motion_coach/motion_report_page.dart';
import 'package:parkiwell/motion_coach/motion_report_repetitions.dart';
import 'package:parkiwell/motion_coach/motion_report_screen.dart';
import 'package:parkiwell/motion_coach/motion_report_timeline.dart';
import 'package:parkiwell/motion_coach/motion_report_tools.dart';
import 'package:parkiwell/motion_coach/motion_report_track.dart';
import 'package:parkiwell/motion_coach/motion_routine_controller.dart';
import 'package:parkiwell/motion_coach/motion_routine_save.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_launcher.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/services/open_work.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/read_summary.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/temporary_folders.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_pose_fixtures.dart';
import 'motion_report_fixtures.dart';

const String _armRaise = 'seated_bilateral_lateral_arm_raise';
const String _reach = 'seated_bilateral_forward_reach';

/// The instructor's arm raises made smaller, with one much smaller still, so
/// the engine finds something to work on.
List<MotionPoseSample> _smallArmRaises() => replaySamples(
  _armRaise,
  clearView: true,
  scale: (int ms) => 0.6 * shrinkBetween(11000, 18200, 0.62)(ms),
);

/// The instructor's arm raises, or [samples], with [landmarks] that the model
/// is unsure of while [during] holds.
List<MotionPoseSample> _hiding(
  Set<int> landmarks, {
  bool Function(int ms)? during,
  List<MotionPoseSample>? samples,
}) {
  List<MotionPoseLandmark> hide(List<MotionPoseLandmark> points) =>
      <MotionPoseLandmark>[
        for (final (int index, MotionPoseLandmark point) in points.indexed)
          landmarks.contains(index)
              ? MotionPoseLandmark(
                  x: point.x,
                  y: point.y,
                  z: point.z,
                  visibility: 0.1,
                  presence: 0.1,
                )
              : point,
      ];
  return <MotionPoseSample>[
    for (final MotionPoseSample sample
        in samples ?? replaySamples(_armRaise, clearView: true))
      if (during?.call(sample.detection.timestampMs) ?? true)
        MotionPoseSample(
          detection: MotionPoseDetection(
            timestampMs: sample.detection.timestampMs,
            worldLandmarks: hide(sample.detection.worldLandmarks!),
            normalizedLandmarks: hide(sample.detection.normalizedLandmarks!),
            inferenceMs: 5,
          ),
          frameWidth: 480,
          frameHeight: 640,
        )
      else
        sample,
  ];
}

/// A session in which someone answers the phone with the arms up, twice, and
/// what its recording holds.
typedef _CallSession = ({
  int counted,
  List<MotionPoseSample> live,
  List<RecordingBreak> breaks,
  List<MotionPoseSample> video,
});

_CallSession _answerPhone(MotionReferenceLibrary library) {
  final MotionRoutineController controller = MotionRoutineController(
    routine: singleExerciseRoutine(motionExerciseById(_armRaise)),
    library: library,
    keepsSamples: true,
  );
  final List<MotionPoseSample> video = <MotionPoseSample>[];
  int now = 0;
  int videoMs = 0;
  bool isRecording = false;
  void emit(double angle, int stepMs) {
    controller.handleSample(armRaiseSample(angle, now));
    now += stepMs;
    if (!isRecording) return;
    video.add(armRaiseSample(angle, videoMs));
    videoMs += stepMs;
  }

  void stay(double angle, int ms) {
    for (int passed = 0; passed < ms; passed += 50) {
      emit(angle, 50);
    }
  }

  void raise() {
    for (final double phase in repPhase) {
      for (int frame = 0; frame < 5; frame += 1) {
        emit(10 + 60 * phase, 60);
      }
    }
  }

  stay(10, 3600);
  // The recording starts a moment before the session, and it is held a moment
  // after the session stops.
  isRecording = true;
  stay(10, 100);
  controller.start();
  for (int call = 0; call < 2; call += 1) {
    raise();
    for (double angle = 10; angle <= 70; angle += 2) {
      emit(angle, 60);
    }
    controller.pause();
    stay(70, 200);
    isRecording = false;
    stay(10, 4000);
    isRecording = true;
    stay(10, 100);
    expect(controller.resume(), isTrue);
    stay(10, 1000);
  }
  raise();
  final _CallSession session = (
    counted: controller.completedRepetitions,
    live: controller.takeSamples(),
    breaks: controller.breaks,
    video: video,
  );
  controller.dispose();
  return session;
}

/// The repetition that the two videos name as the one on screen.
Finder _playing(int number) => find.descendant(
  of: find.byType(MotionReportCompare),
  matching: find.text('Repetition $number'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();
  late FakeReportPlatform platform;
  late MotionSessionHistory history;
  late List<MotionSessionRecord> logged;
  late Directory folder;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LegalAcceptance.shared.give(LegalConsent.motionCoach);
    platform = FakeReportPlatform();
    history = MotionSessionHistory();
    logged = <MotionSessionRecord>[];
    folder = Directory.systemTemp.createTempSync('motion-report');
  });
  tearDown(() {
    MotionReportTools.resetShared();
    if (folder.existsSync()) folder.deleteSync(recursive: true);
  });

  String video([String name = 'recording.mp4']) =>
      (File('${folder.path}/$name')..writeAsBytesSync(<int>[1])).path;

  /// Lets real asset reads and file deletions finish.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 12; i += 1) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 90));
    }
  }

  void useTallScreen(WidgetTester tester) {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(402, 9000);
    addTearDown(tester.view.reset);
  }

  /// Saves what a session counted, as the session does before its report opens.
  Future<MotionSessionRecord> count(
    String exercise,
    int repetitions, {
    bool endedEarly = false,
    MotionSessionHistory? into,
  }) async {
    final MotionSessionRecord count = countOfExercise(
      motionExerciseById(exercise),
      repetitions: repetitions,
      endedEarly: endedEarly,
    );
    await saveMotionRoutine(
      count,
      const <String, Object?>{},
      history: into ?? history,
      onLogged: (MotionSessionRecord record) async => logged.add(record),
    );
    return count;
  }

  /// Opens the report above another page, so that leaving it can be tested.
  Future<void> openReport(
    WidgetTester tester, {
    String exercise = _armRaise,
    String? path,
    MotionVideoSource source = MotionVideoSource.inAppFrontCamera,
    List<MotionPoseSample>? live,
    bool deleteWhenDone = true,
    bool recordedNow = true,
    MotionSessionHistory? into,
    int counted = 0,
    bool endedEarly = false,
    List<RecordingBreak> breaks = const <RecordingBreak>[],
  }) async {
    useTallScreen(tester);
    final MotionSessionRecord? kept = source == MotionVideoSource.other
        ? null
        : await count(exercise, counted, endedEarly: endedEarly, into: into);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme(), home: const Text('Exercise')),
    );
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => MotionReportScreen(
                request: MotionReportRequest(
                  exercise: motionExerciseById(exercise),
                  videoPath: path ?? video(),
                  source: source,
                  deleteWhenDone: deleteWhenDone,
                  recordedNow: recordedNow,
                  liveSamples: live,
                  breaks: breaks,
                  count: kept,
                ),
                tools: platform.tools,
                library: library,
                history: into ?? history,
                onSessionLogged: (MotionSessionRecord record) async =>
                    logged.add(record),
              ),
            ),
          ),
    );
    await settle(tester);
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('Exercise'), findsOneWidget);
  }

  group('a measured video', () {
    testWidgets('shows real progress, then the whole report', (tester) async {
      await openReport(tester);
      platform
        ..progress(0.42)
        ..progress(0.42);
      await settle(tester);
      expect(find.text('42%'), findsOneWidget);
      expect(find.text('Analyzing your movement…'), findsOneWidget);
      // The still picture follows the part that is being read.
      expect(platform.person.seeks.last, const Duration(seconds: 26) * 0.42);

      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);

      final MotionSessionRecord record = history.entries.single;
      final SessionReport report = record.report!;
      expect(report.focusPoints.first.code, 'range');
      expect(find.textContaining('Today, '), findsOneWidget);
      expect(
        find.text('${report.repetitions.length} repetitions'),
        findsOneWidget,
      );
      expect(
        find.text('${report.overview.evidence['duration_s']} seconds'),
        findsOneWidget,
      );
      // The range is an angle beside the angle of the demonstration.
      final int range = report.focusPoints.first.evidence['range_percent']!
          .round();
      expect(range, lessThan(90));
      final ({int demonstration, int you}) degrees =
          record.steps.single.rangeInDegrees!;
      expect(degrees.you / degrees.demonstration, closeTo(range / 100, 0.02));
      for (final int angle in <int>[degrees.you, degrees.demonstration]) {
        expect(find.text('$angle°'), findsWidgets);
      }
      expect(find.textContaining('$range%'), findsNothing);
      expect(find.textContaining(estimatedReference), findsNothing);
      expect(
        find.textContaining("You don't need to match the demonstration."),
        findsOneWidget,
      );
      // One paragraph interprets the figures.
      expect(find.text(ReportFindings(report).result!), findsOneWidget);
      // The one suggestion is also drawn next to the demonstration.
      expect(
        find.text(
          '${report.focusPoints.first.tip} A small increase is enough.',
        ),
        findsOneWidget,
      );
      expect(find.byType(MotionPoseCompare), findsOneWidget);
      expect(find.textContaining('not a diagnosis'), findsOneWidget);
      expect(
        find.textContaining('National Institute on Aging'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // The page follows the questions of a person. The video is followed by
      // its only chance to be kept, and by what happens otherwise.
      final List<double> tops = <double>[
        for (final String heading in const <String>[
          'Range of motion',
          'For next time',
          'Left and right',
          'Each repetition',
          'Pace',
          'Compare with the demonstration',
          'Save or share video',
          'The video will be deleted when you leave this page.',
          'Details',
          'Other measurements',
          'Match score',
          'How this was measured',
          'Practice again',
        ])
          tester.getTopLeft(find.text(heading)).dy,
      ];
      expect(tops, <double>[...tops]..sort());

      // The score waits in a closed row.
      expect(find.textContaining('/100'), findsNothing);
      expect(find.textContaining(report.provenanceLabel), findsNothing);
      for (final String row in const <String>[
        'Other measurements',
        'Match score',
        'How this was measured',
      ]) {
        await openRow(tester, row);
      }
      expect(find.text('${report.score!.round()}/100'), findsOneWidget);
      for (final MotionMeasure measure in ReportFindings(report).others) {
        if (measure.text.isNotEmpty) {
          expect(find.text(measure.text), findsOneWidget);
        }
        for (final MeasuredValue value in measure.values) {
          expect(find.text(value.value), findsWidgets);
        }
      }
      expect(find.textContaining(report.confidenceReason), findsOneWidget);
      expect(find.textContaining(report.provenanceLabel), findsOneWidget);
    });

    testWidgets('a repetition opens its numbers and its part of the video', (
      tester,
    ) async {
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      final ReportRepetition rep =
          history.entries.single.report!.repetitions[1];
      Finder inChart(String text) => find.descendant(
        of: find.byType(MotionReportRepetitions),
        matching: find.text(text),
      );
      expect(inChart('Repetition 2'), findsNothing);
      await tester.tap(inChart('2'));
      await tester.pumpAndSettle();
      expect(inChart('Repetition 2'), findsOneWidget);
      expect(
        inChart('${rep.durationS.toStringAsFixed(1)} seconds'),
        findsOneWidget,
      );
      await tester.tap(find.text('Watch this repetition'));
      await settle(tester);
      expect(
        platform.person.seeks.last,
        Duration(milliseconds: rep.startMs - 300),
      );
    });

    testWidgets('the page stays where it is while the video plays', (
      tester,
    ) async {
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      final List<ReportRepetition> reps =
          history.entries.single.report!.repetitions;
      final Finder play = find.bySemanticsLabel('Play both videos');
      await tester.ensureVisible(play);
      await tester.tap(play);
      await tester.pump();
      final Finder chart = find.byType(MotionReportRepetitions);
      final double height = tester.getSize(chart).height;
      for (final ReportRepetition rep in reps) {
        // Also in the pause after it, the video names the repetition.
        for (final int ms in <int>[rep.startMs, rep.endMs + 1]) {
          platform.person.moveTo(Duration(milliseconds: ms));
          await tester.pump(const Duration(milliseconds: 20));
          expect(find.text('Repetition ${rep.index}'), findsOneWidget);
          expect(tester.getSize(chart).height, height);
        }
      }
      await tester.tap(find.bySemanticsLabel('Pause both videos'));
      await settle(tester);
    });

    testWidgets('the demonstration starts again with every repetition', (
      tester,
    ) async {
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      final List<ReportRepetition> reps =
          history.entries.single.report!.repetitions;
      final FakeReportPlayer person = platform.person;
      final FakeReportPlayer guide = platform.guide;
      final Duration start = guide.seeks.last;
      final Finder play = find.bySemanticsLabel('Play both videos');
      await tester.ensureVisible(play);
      await tester.tap(play);
      await tester.pump();
      for (final ReportRepetition rep in reps.skip(1)) {
        // The instructor is back at rest and waits.
        guide.moveTo(const Duration(seconds: 8));
        await tester.pump(const Duration(milliseconds: 20));
        expect(guide.isPlaying, isFalse);
        expect(person.isPlaying, isTrue);
        final int seeks = guide.seeks.length;
        person.moveTo(Duration(milliseconds: rep.startMs));
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 20));
        expect(guide.seeks.skip(seeks), <Duration>[start]);
        expect(guide.isPlaying, isTrue);
      }
      // A pause and the way on leave the demonstration where it is.
      guide.moveTo(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.tap(find.bySemanticsLabel('Pause both videos'));
      await settle(tester);
      await tester.tap(play);
      await tester.pump(const Duration(milliseconds: 20));
      expect(person.isPlaying, isTrue);
      expect(guide.isPlaying, isFalse);
      await tester.tap(find.bySemanticsLabel('Pause both videos'));
      await settle(tester);
    });

    testWidgets('names the earlier score of the same exercise only', (
      tester,
    ) async {
      MotionSessionRecord earlier(String exercise, int day, double score) =>
          MotionSessionRecord(
            id: '$exercise $day',
            completedAt: DateTime(2025, 3, day, 9),
            routineId: 'check:$exercise',
            routineName: exercise,
            engineVersion: motionCoachEngineVersion,
            overallScore: score,
            assessedSteps: 1,
            totalSteps: 1,
            strengths: const <String>[],
            focusAreas: const <String>[],
            steps: <MotionSessionStep>[
              MotionSessionStep(
                exerciseId: exercise,
                assessed: true,
                completedRepetitions: 3,
                targetRepetitions: 3,
                overallScore: score,
                rangeScore: null,
                tempoScore: null,
                smoothnessScore: null,
                symmetryScore: null,
              ),
            ],
          );
      await history.add(earlier(_armRaise, 2, 61));
      await history.add(earlier(_armRaise, 4, 64));
      await history.add(earlier(_reach, 6, 90));
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      await openRow(tester, 'Match score');
      expect(find.textContaining('Previous session: 64/100'), findsOneWidget);
      expect(find.textContaining('61/100'), findsNothing);
      expect(find.textContaining('90/100'), findsNothing);
    });

    testWidgets('limited data is called approximate, with the reason', (
      tester,
    ) async {
      await openReport(tester);
      platform.complete(
        analysisOf(
          replaySamples(
            _armRaise,
            clearView: true,
          ).where((sample) => sample.detection.timestampMs < 15000).toList(),
        ),
      );
      await settle(tester);
      final SessionReport report = history.entries.single.report!;
      expect(report.confidence, ConfidenceLevel.partial);
      expect(find.text(report.confidenceReason), findsOneWidget);
    });

    testWidgets('jumps both videos to a repetition', (tester) async {
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      final List<ReportRepetition> reps =
          history.entries.single.report!.repetitions;
      final FakeReportPlayer person = platform.person;
      final FakeReportPlayer guide = platform.guide;
      final Duration guideStart = guide.seeks.last;
      expect(person.isPlaying, isFalse);

      final Finder watch = find.textContaining(
        RegExp(r'^Watch repetition \d$'),
      );
      final int shown = int.parse(
        tester.widget<Text>(watch).data!.split(' ').last,
      );
      await tester.tap(watch);
      await settle(tester);
      expect(
        person.seeks.last,
        Duration(milliseconds: reps[shown - 1].startMs - 300),
      );
      expect(guide.seeks.last, guideStart);
      expect(person.isPlaying && guide.isPlaying, isTrue);
      final Finder videos = find.byType(MotionReportCompare);
      expect(_playing(shown), findsOneWidget);
      // The values stand below it, without a judgment.
      expect(
        find.descendant(
          of: videos,
          matching: find.textContaining(RegExp(r'^\d+°, \d\.\d seconds$')),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Half speed'));
      await tester.pump();
      expect(person.speed, 0.5);
      expect(guide.speed, 0.5);

      // A tap anywhere on the line plays the nearest repetition.
      final Rect line = tester.getRect(
        find.descendant(
          of: find.byType(MotionReportTimeline),
          matching: find.byType(GestureDetector),
        ),
      );
      await tester.tapAt(line.centerRight - const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_playing(4), findsOneWidget);

      // Reaching the end stops both, and the button offers to play again.
      person.finish();
      await tester.pump();
      expect(guide.isPlaying, isFalse);
      await leave(tester);
      expect(person.disposed && guide.disposed, isTrue);
    });

    testWidgets('moving pictures do not rebuild the page', (tester) async {
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      await tester.tap(find.textContaining('Watch repetition'));
      await tester.pump(const Duration(milliseconds: 600));

      final List<Widget> before = tester
          .widgetList(find.byType(Text))
          .toList(growable: false);
      final Widget compare = tester.widget(find.byType(MotionReportCompare));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final List<Widget> after = tester
          .widgetList(find.byType(Text))
          .toList(growable: false);
      expect(
        identical(tester.widget(find.byType(MotionReportCompare)), compare),
        isTrue,
      );
      for (int i = 0; i < before.length; i += 1) {
        expect(identical(before[i], after[i]), isTrue);
      }
    });

    testWidgets('saves once and never stores the video or poses', (
      tester,
    ) async {
      final String path = video();
      await openReport(tester, path: path);
      platform.complete(analysisOf(replaySamples(_armRaise, clearView: true)));
      await settle(tester);
      await leave(tester);

      expect(history.entries, hasLength(1));
      expect(logged.single.id, history.entries.single.id);
      expect(history.entries.single.overallScore, isNotNull);
      final String stored = history.entries.single.toLocalJson().toString();
      expect(stored, isNot(contains(path)));
      expect(stored, isNot(contains('landmark')));
    });

    testWidgets('counts a recording once and an older video never', (
      tester,
    ) async {
      final Singleton singleton = Singleton()..recoverySessions.clear();
      for (final bool recordedNow in <bool>[true, false]) {
        final MotionReportController controller = MotionReportController(
          request: MotionReportRequest(
            exercise: motionExerciseById(_reach),
            videoPath: video(),
            source: MotionVideoSource.other,
            recordedNow: recordedNow,
          ),
          tools: platform.tools,
          library: library,
          history: history,
        )..start();
        platform.complete(analysisOf(replaySamples(_reach)));
        await settle(tester);
        final MotionReportReady ready = controller.state as MotionReportReady;
        // Comparing again adds nothing.
        await tester.runAsync(() => controller.compareWith(ready.exercise));
        await settle(tester);
        expect(controller.isSaved, isTrue);
        controller.dispose();
      }
      expect(history.entries, hasLength(2));
      expect(singleton.recoverySessions, hasLength(1));
      expect(singleton.recoverySessions.single['id'], history.entries.last.id);
      singleton.recoverySessions.clear();
    });

    testWidgets('an older video never passes for a session of today', (
      tester,
    ) async {
      await openReport(
        tester,
        exercise: _reach,
        source: MotionVideoSource.other,
        recordedNow: false,
      );
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(
        find.textContaining(RegExp('^Video added: Today')),
        findsOneWidget,
      );
      await leave(tester);

      // The same report from the history, as it was stored.
      final MotionSessionRecord stored = MotionSessionRecord.fromJson(
        history.entries.single.toLocalJson(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: StoredMotionReportScreen(record: stored, history: history),
        ),
      );
      await settle(tester);
      expect(find.textContaining(RegExp('^Today')), findsNothing);
      expect(
        find.textContaining(RegExp('^Video added: Today')),
        findsOneWidget,
      );
      expect(history.sessionsThisWeek(), 0);
      expect(history.lastPracticeOf(_reach), isNull);
    });

    testWidgets('tells the person about others and a cut video', (
      tester,
    ) async {
      await openReport(
        tester,
        exercise: _reach,
        source: MotionVideoSource.other,
      );
      platform.complete(
        analysisOf(
          replaySamples(_reach),
          trimmed: true,
          otherPeopleVisible: true,
        ),
      );
      await settle(tester);
      expect(find.textContaining('Someone else appeared in'), findsOneWidget);
      expect(find.textContaining('first 3 minutes'), findsOneWidget);
    });

    testWidgets('still reports when the video cannot be played', (
      tester,
    ) async {
      platform = FakeReportPlatform(playerFails: true);
      await openReport(tester, exercise: _reach);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(find.byType(MotionReportCompare), findsNothing);
      expect(find.textContaining("can't play the video"), findsOneWidget);
      expect(find.text('How this was measured'), findsOneWidget);
      expect(find.textContaining('Watch repetition'), findsNothing);
    });

    testWidgets('offers to save again after a failed write', (tester) async {
      final _FlakyHistory flaky = _FlakyHistory();
      await openReport(tester, exercise: _reach, into: flaky);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(find.text('Delete this result'), findsNothing);
      flaky.works = true;
      await tester.tap(find.text('Try saving again'));
      await settle(tester);
      expect(flaky.entries, hasLength(1));
      expect(logged, hasLength(1));
      expect(find.text('Try saving again'), findsNothing);
      expect(find.text('Delete this result'), findsOneWidget);
    });

    testWidgets('deletes the stored result after asking', (tester) async {
      await openReport(tester, exercise: _reach);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      await tester.tap(find.text('Delete this result'));
      await settle(tester);
      await tester.tap(find.text('Keep result'));
      await settle(tester);
      expect(history.entries, hasLength(1));

      await tester.tap(find.text('Delete this result'));
      await settle(tester);
      await tester.tap(find.text('Delete result'));
      await settle(tester);
      expect(history.entries, isEmpty);
      expect(find.text('Exercise'), findsOneWidget);
    });
  });

  group('without a readable video', () {
    testWidgets('live poses give the report when nothing was recorded', (
      tester,
    ) async {
      await openReport(
        tester,
        exercise: _reach,
        path: '',
        live: replaySamples(_reach),
      );
      expect(platform.readPaths, isEmpty);
      expect(platform.players, isEmpty);
      expect(find.text('How this was measured'), findsOneWidget);
      expect(find.byType(MotionReportCompare), findsNothing);
      expect(
        find.textContaining("There's no video for this session"),
        findsOneWidget,
      );
      expect(find.text('Save or share video'), findsNothing);
      expect(logged, hasLength(1));
    });

    testWidgets('live poses replace a recording that cannot be read', (
      tester,
    ) async {
      await openReport(tester, exercise: _reach, live: replaySamples(_reach));
      platform.fail(MotionVideoFailure.unreadableFile);
      await settle(tester);
      expect(find.text('How this was measured'), findsOneWidget);
      expect(find.byType(MotionReportCompare), findsNothing);
    });

    for (final MotionVideoFailure failure in MotionVideoFailure.values) {
      testWidgets('${failure.name} explains itself and offers a way on', (
        tester,
      ) async {
        await openReport(tester, source: MotionVideoSource.other);
        platform.fail(failure);
        await settle(tester);
        final copy = videoFailureCopy(
          failure,
          exercise: motionExerciseById(_armRaise),
          recorded: false,
          deletesVideo: true,
        );
        expect(find.text(copy.title), findsOneWidget);
        expect(find.text(copy.body), findsOneWidget);
        expect(find.text('Choose another video'), findsOneWidget);
        expect(find.text('Match score'), findsNothing);
        expect(history.entries, isEmpty);
        expect(logged, isEmpty);
      });
    }

    testWidgets('a recording can be saved before it is deleted', (
      tester,
    ) async {
      final String path = video();
      await openReport(tester, path: path, source: MotionVideoSource.other);
      platform.fail(MotionVideoFailure.modelFailed);
      await settle(tester);
      expect(find.textContaining('original video is unchanged'), findsNothing);
      expect(
        find.text('The video will be deleted when you leave this page.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save or share video'));
      await settle(tester);
      expect(platform.shared, <String>[path]);
      expect(File(path).existsSync(), isTrue);
      await leave(tester);
      expect(File(path).existsSync(), isFalse);
    });

    testWidgets('a video from the library stays as it was', (tester) async {
      await openReport(
        tester,
        source: MotionVideoSource.other,
        recordedNow: false,
      );
      platform.fail(MotionVideoFailure.modelFailed);
      await settle(tester);
      expect(
        find.textContaining('original video is unchanged'),
        findsOneWidget,
      );
      expect(find.textContaining('will be deleted'), findsNothing);
      expect(find.text('Save or share video'), findsNothing);
    });

    testWidgets('a stopped model can be tried again', (tester) async {
      await openReport(tester, exercise: _reach);
      platform.fail(MotionVideoFailure.modelFailed);
      await settle(tester);
      expect(find.text('Practice again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(platform.reads, hasLength(2));
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(find.text('How this was measured'), findsOneWidget);
    });
  });

  group('a movement that cannot be scored', () {
    testWidgets('offers the exercise it looked like and saves that one', (
      tester,
    ) async {
      await openReport(
        tester,
        exercise: _reach,
        source: MotionVideoSource.other,
      );
      platform.complete(
        analysisOf(replaySamples('seated_bilateral_elbow_flexion')),
      );
      await settle(tester);
      expect(
        find.text('This looked like a different exercise'),
        findsOneWidget,
      );
      expect(find.text('Match score'), findsNothing);
      expect(history.entries, isEmpty);

      await tester.tap(find.text('Compare with elbow bends'));
      await settle(tester);
      expect(find.text('How this was measured'), findsOneWidget);
      expect(
        history.entries.single.report!.exerciseId,
        'seated_bilateral_elbow_flexion',
      );
      expect(platform.reads, hasLength(1));
    });

    testWidgets('names the part that the camera missed', (tester) async {
      await openReport(tester);
      platform.complete(
        analysisOf(
          _hiding(<int>{for (int index = 13; index <= 22; index += 1) index}),
        ),
      );
      await settle(tester);
      expect(
        find.textContaining(
          RegExp("^The camera couldn't see both (hands|elbows) well enough"),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          framingAdvice(
            MotionFramingStatus.showMoreBody,
            motionExerciseById(_armRaise),
          )!,
        ),
        findsOneWidget,
      );
      // The advice already says what has to be in view.
      expect(find.textContaining('Keep your head'), findsNothing);
      expect(find.text('Practice again'), findsOneWidget);
      expect(find.text('Practice without the camera'), findsOneWidget);
      expect(find.text('Match score'), findsNothing);
      expect(history.entries, isEmpty);
    });
  });

  test('advice about the camera fits a helper and exercises of the feet', () {
    expect(
      framingAdvice(
        MotionFramingStatus.multiplePeople,
        motionExerciseById(_armRaise),
      ),
      'Someone else appeared in the video. If someone is helping you, ask them '
      'to stand beside you. Otherwise, try to be the only person in view.',
    );
    // More distance would make the feet too small to measure.
    expect(
      framingAdvice(MotionFramingStatus.showLowerBody, seatedHeelRaiseExercise),
      'Your legs and feet were out of view. Tilt the phone down slightly.',
    );
    expect(
      framingAdvice(
        MotionFramingStatus.showLowerBody,
        standingKneeFlexionExercise,
      ),
      contains('Move the phone farther away'),
    );
  });

  group('repetitions that were counted live', () {
    void expectKept(int repetitions, MotionStepStatus status) {
      final MotionSessionRecord record = history.entries.single;
      expect(record.completedRepetitions, repetitions);
      expect(record.statusOf(record.steps.single), status);
      expect(record.report, isNull);
      expect(record.overallScore, isNull);
      expect(logged.single.id, record.id);
    }

    testWidgets('are kept while the video is still analyzed', (tester) async {
      await openReport(tester, exercise: _reach, counted: 5);
      expectKept(5, MotionStepStatus.completed);
      final MotionSessionRecord kept = history.entries.single;

      // The report takes the place of the count, at the same time.
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(history.entries.single.report, isNotNull);
      expect(history.entries.single.id, kept.id);
      expect(history.entries.single.completedAt, kept.completedAt);
      expect(logged, hasLength(1));
    });

    testWidgets('are kept when the report cannot be saved', (tester) async {
      final _FlakyHistory flaky = _FlakyHistory()..works = true;
      history = flaky;
      await openReport(tester, exercise: _reach, counted: 5);
      expectKept(5, MotionStepStatus.completed);
      flaky.works = false;
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expectKept(5, MotionStepStatus.completed);
      flaky.works = true;
      await tester.tap(find.text('Try saving again'));
      await settle(tester);
      expect(flaky.entries.single.report, isNotNull);
      expect(logged, hasLength(1));
    });

    testWidgets('are kept when the video cannot be measured', (tester) async {
      await openReport(tester, exercise: _reach, counted: 3);
      platform.complete(
        analysisOf(replaySamples('seated_bilateral_elbow_flexion')),
      );
      await settle(tester);
      expect(
        find.text(
          'Your session with 3 repetitions is saved in your practice history.',
        ),
        findsOneWidget,
      );
      expect(find.text('No result was saved.'), findsNothing);
      expectKept(3, MotionStepStatus.completed);
      // The record says why it has no result.
      expect(history.entries.single.steps.single.reasonCodes, isNotEmpty);
    });

    testWidgets('are kept when the video cannot be read, and a later report '
        'takes their place', (tester) async {
      await openReport(tester, exercise: _reach, counted: 1, endedEarly: true);
      platform.fail(MotionVideoFailure.modelFailed);
      await settle(tester);
      expect(
        find.text(
          'Your session with 1 repetition is saved in your practice history.',
        ),
        findsOneWidget,
      );
      expectKept(1, MotionStepStatus.endedEarly);
      final String id = history.entries.single.id;

      await tester.tap(find.text('Try again'));
      await settle(tester);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      final MotionSessionRecord record = history.entries.single;
      expect(record.id, id);
      expect(record.report, isNotNull);
      expect(record.completedRepetitions, record.report!.repetitions.length);
      expect(logged, hasLength(1));
    });

    testWidgets('are kept when the analysis is canceled', (tester) async {
      await openReport(tester, counted: 2, endedEarly: true);
      await tester.tap(find.text('Cancel analysis'));
      await settle(tester);
      expect(
        find.textContaining('The session will stay in your practice history.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel and delete'));
      await settle(tester);
      expectKept(2, MotionStepStatus.endedEarly);
    });

    testWidgets('are kept when the page closes during the write', (
      tester,
    ) async {
      final _SlowHistory slow = _SlowHistory();
      history = slow;
      final MotionReportController controller = MotionReportController(
        request: MotionReportRequest(
          exercise: motionExerciseById(_reach),
          videoPath: video(),
          source: MotionVideoSource.inAppFrontCamera,
          count: await count(_reach, 4),
        ),
        tools: platform.tools,
        library: library,
        history: slow,
        onSessionLogged: (MotionSessionRecord record) async =>
            logged.add(record),
      )..start();
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      controller.dispose();
      slow.gate.complete();
      await settle(tester);
      expectKept(4, MotionStepStatus.completed);
    });

    testWidgets('are named when fewer could be measured', (tester) async {
      await openReport(tester, exercise: _reach, counted: 7);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      final int measured = history.entries.single.report!.repetitions.length;
      expect(measured, lessThan(7));
      expect(find.text('7 repetitions'), findsOneWidget);
      expect(
        find.textContaining('$measured of 7 repetitions were measured. '),
        findsOneWidget,
      );
    });

    testWidgets('are fewer than the video shows, and the report says so', (
      tester,
    ) async {
      await openReport(tester, exercise: _reach, counted: 1);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      final int shown = history.entries.single.completedRepetitions;
      expect(shown, greaterThan(2));
      expect(find.text('$shown repetitions'), findsOneWidget);
      expect(
        find.text(
          'The video shows ${shown - 1} repetitions that weren\'t counted '
          'during your session.',
        ),
        findsOneWidget,
      );
    });
  });

  group('a phone call with the arms up', () {
    /// The number that a health summary has for the stored session.
    int summarized() => SummaryRecords.read(Singleton(), history.entries)
        .summarize(
          SummaryPeriod.lastDays(30, DateTime.now()),
          now: DateTime.now(),
          is24Hour: false,
          describe: (String days, String times) => '',
        )
        .results!
        .single
        .repetitions;

    for (final bool hasVideo in const <bool>[true, false]) {
      testWidgets(
        'gives one number everywhere, ${hasVideo ? 'with' : 'without'} a video',
        (tester) async {
          await tester.runAsync(() => library.templateFor(_armRaise));
          final _CallSession session = _answerPhone(library);
          expect(session.counted, 3);
          expect(session.breaks, hasLength(2));
          await openReport(
            tester,
            path: hasVideo ? null : '',
            live: session.live,
            breaks: session.breaks,
            counted: session.counted,
          );
          if (hasVideo) {
            platform.complete(analysisOf(session.video));
            await settle(tester);
          }
          expect(find.text('3 repetitions'), findsOneWidget);
          final MotionSessionRecord record = history.entries.single;
          expect(record.report!.repetitions, hasLength(3));
          expect(record.completedRepetitions, 3);
          expect(summarized(), 3);
          expect(find.textContaining('The video shows'), findsNothing);
        },
      );
    }

    testWidgets('no video is named when there was none', (tester) async {
      await openReport(
        tester,
        exercise: _reach,
        path: '',
        live: replaySamples(_reach),
        counted: 1,
      );
      expect(history.entries.single.report, isNotNull);
      expect(find.textContaining('The video shows'), findsNothing);
    });
  });

  group('a hand that the camera hardly saw', () {
    testWidgets('leaves its repetition counted and out of the comparison', (
      tester,
    ) async {
      final List<RepetitionComparison> all = analyzeMotion(
        frames: analysisOf(_hiding(<int>{})).frames,
        template: (await tester.runAsync(
          () => library.templateFor(_armRaise),
        ))!,
      ).comparison.repetitions;
      final RepetitionComparison second = all[1];
      await openReport(tester, counted: all.length);
      platform.complete(
        analysisOf(
          _hiding(<int>{
            15,
          }, during: (int ms) => ms >= second.startMs && ms <= second.endMs),
        ),
      );
      await settle(tester);
      expect(find.text('${all.length} repetitions'), findsOneWidget);
      expect(
        find.text(
          "All ${all.length} repetitions were counted, but the camera couldn't see "
          'your left hand well enough to measure 1 of them.',
        ),
        findsOneWidget,
      );
      expect(_playing(1), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Next repetition'));
      await settle(tester);
      expect(_playing(3), findsOneWidget);
      final MotionSessionStep step = history.entries.single.steps.single;
      expect(step.completedRepetitions, all.length);
      expect(step.repetitions, hasLength(all.length - 1));
    });

    testWidgets('keeps the number of every other repetition', (tester) async {
      final List<MotionPoseSample> small = _smallArmRaises();
      final RepetitionComparison first = analyzeMotion(
        frames: analysisOf(small).frames,
        template: (await tester.runAsync(
          () => library.templateFor(_armRaise),
        ))!,
      ).comparison.repetitions.first;
      await openReport(tester, counted: 4);
      platform.complete(
        analysisOf(
          _hiding(
            <int>{15},
            during: (int ms) => ms >= first.startMs && ms <= first.endMs,
            samples: small,
          ),
        ),
      );
      await settle(tester);
      final List<ReportRepetition> compared =
          history.entries.single.report!.repetitions;
      expect(compared.first.index, 2);
      // The words under the picture and the button name the same repetition.
      final Finder picture = find.textContaining('at its farthest point');
      final int number = int.parse(
        tester.widget<Text>(picture).data!.split(' ')[1],
      );
      await tester.tap(find.text('Watch repetition $number'));
      await settle(tester);
      expect(_playing(number), findsOneWidget);
      expect(
        platform.person.seeks.last.inMilliseconds,
        compared.singleWhere((rep) => rep.index == number).startMs - 300,
      );
    });

    testWidgets('leaves a report without a comparison', (tester) async {
      await openReport(tester, counted: 4);
      platform.complete(analysisOf(_hiding(<int>{15})));
      await settle(tester);
      final MotionSessionRecord record = history.entries.single;
      final int counted = record.completedRepetitions;
      expect(counted, greaterThanOrEqualTo(4));
      expect(find.text('$counted repetitions'), findsOneWidget);
      expect(
        find.text(
          "All $counted repetitions were counted, but the camera couldn't see your "
          'left hand well enough to measure them.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Keep your head, upper body, and both hands in view, with light in '
          'front of you.',
        ),
        findsOneWidget,
      );
      expect(find.text('How it went'), findsNothing);
      expect(find.text('Save or share video'), findsOneWidget);
      // The stored form keeps the count and the reason.
      final MotionSessionRecord stored = MotionSessionRecord.fromJson(
        jsonDecode(jsonEncode(record.toLocalJson())) as Map<String, Object?>,
      );
      expect(stored.completedRepetitions, counted);
      expect(stored.report!.uncompared, isNotEmpty);
    });
  });

  testWidgets('asks for no more range than the person usually has', (
    tester,
  ) async {
    Future<ReportFocus?> focusWith({required double usual}) async {
      history = MotionSessionHistory();
      SharedPreferences.setMockInitialValues(<String, Object>{});
      for (int day = 1; day <= 3; day += 1) {
        await history.add(
          MotionSessionRecord.fromMotionCheck(
            exerciseId: _armRaise,
            exerciseTitle: 'Arm raises',
            completedAt: DateTime.now().subtract(Duration(days: day)),
            assessed: true,
            coverage: 1,
            targetRepetitions: 5,
            engineVersion: motionCoachEngineVersion,
            repetitions: repetitionsOf(4, rangePercent: usual),
          ),
        );
      }
      await tester.pumpWidget(const SizedBox());
      await openReport(tester);
      platform.complete(analysisOf(_smallArmRaises()));
      await settle(tester);
      return history.entries.first.report!.focusPoints.firstOrNull;
    }

    expect((await focusWith(usual: 100))?.code, 'range');
    expect((await focusWith(usual: 45))?.code, isNot('range'));
    expect(
      find.text(
        'Your range of motion was about the same as in your last 3 sessions of '
        'arm raises.',
      ),
      findsOneWidget,
    );
  });

  group('the video file', () {
    testWidgets('a recording is deleted when the person leaves', (
      tester,
    ) async {
      final String path = video();
      await openReport(tester, exercise: _reach, path: path);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(File(path).existsSync(), isTrue);

      await tester.tap(find.text('Save or share video'));
      await settle(tester);
      expect(platform.shared, <String>[path]);
      expect(File(path).existsSync(), isTrue);

      // Nothing else closes the page, because that would delete the video.
      expect(OpenWork.shared.isOpen, isTrue);
      await leave(tester);
      expect(OpenWork.shared.isOpen, isFalse);
      expect(File(path).existsSync(), isFalse);
    });

    testWidgets('cancelling asks first, then stops and deletes', (
      tester,
    ) async {
      final String path = video();
      await openReport(tester, path: path);
      await tester.tap(find.text('Cancel analysis'));
      await settle(tester);
      await tester.tap(find.text('Continue analysis'));
      await settle(tester);
      expect(File(path).existsSync(), isTrue);

      // The system back gesture asks the same question.
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.tap(find.text('Cancel and delete'));
      await settle(tester);
      expect(platform.readCancelled, isTrue);
      expect(File(path).existsSync(), isFalse);
      expect(history.entries, isEmpty);
    });

    testWidgets('an analysis that ends during the question shows its report', (
      tester,
    ) async {
      await openReport(tester);
      await tester.tap(find.text('Cancel analysis'));
      await settle(tester);
      expect(find.text('Cancel and delete'), findsOneWidget);
      platform.complete(analysisOf(replaySamples(_armRaise, clearView: true)));
      await settle(tester);
      expect(find.text('Cancel and delete'), findsNothing);
      expect(find.text('Exercise report'), findsOneWidget);
      expect(history.entries, hasLength(1));
    });

    testWidgets('leaving while the result is written keeps no result', (
      tester,
    ) async {
      final _SlowHistory slow = _SlowHistory();
      final MotionReportController controller = MotionReportController(
        request: MotionReportRequest(
          exercise: motionExerciseById(_reach),
          videoPath: video(),
          source: MotionVideoSource.inAppFrontCamera,
          deleteWhenDone: true,
        ),
        tools: platform.tools,
        library: library,
        history: slow,
        onSessionLogged: (MotionSessionRecord record) async =>
            logged.add(record),
      )..start();
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      expect(controller.state, isA<MotionReportWorking>());
      controller.dispose();
      slow.gate.complete();
      await settle(tester);
      expect(slow.entries, isEmpty);
      expect(logged, isEmpty);
    });

    testWidgets('a video the app does not own is left alone', (tester) async {
      final String path = video();
      await openReport(
        tester,
        path: path,
        source: MotionVideoSource.other,
        deleteWhenDone: false,
      );
      await tester.tap(find.text('Cancel analysis'));
      await settle(tester);
      expect(find.text('Exercise'), findsOneWidget);
      expect(File(path).existsSync(), isTrue);
    });
  });

  group('launchers', () {
    late Directory temporary;

    setUp(() {
      temporary = Directory('${folder.path}/tmp')..createSync();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (MethodCall call) async => temporary.path,
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            ),
      );
      MotionReportTools.shared = platform.tools;
    });

    Future<BuildContext> page(WidgetTester tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(body: Text('Exercise')),
        ),
      );
      return tester.element(find.text('Exercise'));
    }

    testWidgets('a recording report completes when it closes', (tester) async {
      final BuildContext context = await page(tester);
      final String path = video();
      bool closed = false;
      unawaited(
        openRecordingReport(
          context,
          exercise: motionExerciseById(_reach),
          videoPath: path,
          source: MotionVideoSource.inAppFrontCamera,
          library: library,
          history: history,
        ).then((_) => closed = true),
      );
      await settle(tester);
      expect(closed, isFalse);
      platform.complete(analysisOf(replaySamples(_reach)));
      await settle(tester);
      await leave(tester);
      expect(closed, isTrue);
      expect(File(path).existsSync(), isFalse);
      Singleton().recoverySessions.clear();
    });

    testWidgets('picking keeps the original and removes the app copy', (
      tester,
    ) async {
      final String copy = (File(
        '${temporary.path}/picked.mov',
      )..writeAsBytesSync(<int>[1])).path;
      final String original = video('library.mov');
      expect(await tester.runAsync(() => isAppCopy(copy)), isTrue);
      expect(await tester.runAsync(() => isAppCopy(original)), isFalse);
      // The picker of an iPhone copies into a folder of its own.
      final Directory phone = Directory.systemTemp.createTempSync('phone');
      addTearDown(() => phone.deleteSync(recursive: true));
      final String picked = (File(
        '${phone.path}/picked.mov',
      )..writeAsBytesSync(<int>[1])).path;
      expect(await tester.runAsync(() => isAppCopy(picked)), isFalse);
      debugPhoneTemporaryFolder = phone;
      addTearDown(() => debugPhoneTemporaryFolder = null);
      expect(await tester.runAsync(() => isAppCopy(picked)), isTrue);

      platform.picks.addAll(<Object?>[copy, original]);
      final BuildContext context = await page(tester);
      unawaited(
        pickVideoForReport(
          context,
          motionExerciseById(_reach),
          library: library,
          history: history,
        ),
      );
      await settle(tester);
      expect(find.textContaining('Record your whole body'), findsOneWidget);
      await tester.tap(find.text('Choose a video'));
      await settle(tester);
      platform.fail(MotionVideoFailure.tooShort);
      await settle(tester);
      await tester.tap(find.text('Choose another video'));
      await settle(tester);
      expect(File(copy).existsSync(), isFalse);

      await tester.tap(find.text('Choose a video'));
      await settle(tester);
      expect(platform.readPaths, <String>[copy, original]);
      await tester.tap(find.text('Cancel analysis'));
      await settle(tester);
      expect(File(original).existsSync(), isTrue);
      expect(find.text('Exercise'), findsOneWidget);
    });

    testWidgets('closing the picker goes back quietly', (tester) async {
      platform.picks.add(null);
      final BuildContext context = await page(tester);
      unawaited(
        pickVideoForReport(
          context,
          motionExerciseById(_reach),
          library: library,
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Record a video'));
      await settle(tester);
      expect(find.text('Exercise'), findsOneWidget);
      expect(platform.reads, isEmpty);
    });

    testWidgets('denied access leads to the device settings', (tester) async {
      platform.picks.add(PlatformException(code: 'camera_access_denied'));
      final BuildContext context = await page(tester);
      unawaited(
        pickVideoForReport(
          context,
          motionExerciseById(_reach),
          library: library,
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Record a video'));
      await settle(tester);
      expect(find.text('Camera access is turned off'), findsOneWidget);
      expect(find.text('Open device settings'), findsOneWidget);
    });
  });

  test('each focus point finds the repetition that shows it', () async {
    final comparison = (await const SyncMotionAnalyzer().analyze(
      frames: analysisOf(_smallArmRaises()).frames,
      template: await library.templateFor(_armRaise),
    )).comparison;
    int? shows(String code) => repetitionShowing(
      ReportFocus(
        code: code,
        title: '',
        observation: '',
        tip: '',
        evidence: const <String, num>{},
      ),
      comparison,
    );
    final List<double> sizes = <double>[
      for (final RepetitionComparison rep in comparison.repetitions)
        rep.rangeRatio,
    ];
    // The page states the typical range, so the picture shows it as well.
    final double typical = comparison.rangeRatio!;
    for (final String code in const <String>['range', 'smaller']) {
      final double shown = (sizes[shows(code)!] - typical).abs();
      expect(
        sizes.every((double size) => (size - typical).abs() >= shown),
        isTrue,
      );
    }
    expect(shows('sequence'), comparison.repetitions.length - 1);
    expect(shows('switch_sides'), isNull);
  });

  testWidgets('the picture shows the peak of a session on a running clock', (
    tester,
  ) async {
    // The camera has run for a while before the first pose of a session.
    const int late = 1700;
    await openReport(
      tester,
      path: '',
      live: <MotionPoseSample>[
        for (final MotionPoseSample sample in _smallArmRaises())
          MotionPoseSample(
            detection: MotionPoseDetection(
              timestampMs: sample.detection.timestampMs + late,
              worldLandmarks: sample.detection.worldLandmarks,
              normalizedLandmarks: sample.detection.normalizedLandmarks,
              inferenceMs: 5,
            ),
            frameWidth: sample.frameWidth,
            frameHeight: sample.frameHeight,
          ),
      ],
    );
    final List<Offset> you = tester
        .widget<MotionPoseCompare>(find.byType(MotionPoseCompare))
        .you;
    double drop(List<Offset> pose) =>
        (pose[15].dy - pose[11].dy) / (pose[23].dy - pose[11].dy);
    // At the peak the hands are well above the hips. At rest they are not.
    expect(drop(you), lessThan(0.7));
  });

  test('joints follow the video and hide where nobody was seen', () {
    final List<MotionPoseSample> samples = replaySamples(_reach);
    final MotionReportTrack track = MotionReportTrack(samples);
    final MotionPoseSample middle = samples[samples.length ~/ 2];
    final Duration at = Duration(milliseconds: middle.detection.timestampMs);
    expect(
      track.at(at)[11]!.dx,
      closeTo(middle.detection.normalizedLandmarks![11].x, 1e-9),
    );
    expect(track.at(const Duration(minutes: 5)), isEmpty);
    expect(MotionReportTrack(const <MotionPoseSample>[]).at(at), isEmpty);
  });

  test('a picture is placed so that the whole person fits', () {
    const Size box = Size(170, 220);
    const Rect person = Rect.fromLTRB(0.3, 0.2, 0.7, 0.9);
    for (final double aspect in <double>[9 / 16, 3 / 4, 4 / 3, 16 / 9]) {
      final Rect placed = placeAroundPerson(box, aspect, person);
      expect(placed.width / placed.height, closeTo(aspect, 1e-9));
      expect(placed.left + person.left * placed.width, greaterThanOrEqualTo(0));
      expect(
        placed.left + person.right * placed.width,
        lessThanOrEqualTo(box.width),
      );
      expect(placed.top + person.top * placed.height, greaterThanOrEqualTo(0));
      expect(
        placed.top + person.bottom * placed.height,
        lessThanOrEqualTo(box.height),
      );
    }
  });
}

/// A write that waits until the test lets it go on.
/// Stores the count at once, and the report after it when [gate] opens.
class _SlowHistory extends MotionSessionHistory {
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> put(MotionSessionRecord entry) async {
    if (entry.report != null) await gate.future;
    return super.put(entry);
  }
}

class _FlakyHistory extends MotionSessionHistory {
  bool works = false;

  @override
  Future<void> put(MotionSessionRecord entry) async {
    if (!works) throw StateError('disk full');
    return super.put(entry);
  }
}
