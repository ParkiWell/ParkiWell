import 'dart:async';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_camera.dart';
import 'package:parkiwell/motion_coach/motion_session_cue.dart';
import 'package:parkiwell/motion_coach/motion_session_gauge.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_stage.dart';
import 'package:parkiwell/motion_coach/motion_session_view.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_pose_fixtures.dart';
import 'motion_session_fakes.dart';
import 'real_font.dart';

/// The live session of one recorded exercise.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Asset I/O must load outside testWidgets bodies: the widget-test zone
  // controls the clock, and a real bundle read awaited there never completes.
  late MotionReferenceLibrary library;
  setUpAll(() async {
    library = MotionReferenceLibrary();
    await library.templateFor(seatedArmRaiseExercise.exerciseId);
  });
  setUp(
    () => SharedPreferences.setMockInitialValues(<String, Object>{
      motionTipsGivenKey: true,
    }),
  );

  late FakeCaptureDriver driver;
  late FakeCueSpeaker speaker;
  late ReportCalls reports;
  late ArmRaises body;
  late MotionSessionHistory history;
  late List<MotionSessionRecord> logged;
  setUp(() {
    history = MotionSessionHistory();
    logged = <MotionSessionRecord>[];
  });
  Widget session({
    FakeCaptureDriver? camera,
    MotionCoachPreferences? preferences,
  }) {
    driver = camera ?? FakeCaptureDriver();
    speaker = FakeCueSpeaker();
    reports = ReportCalls();
    body = ArmRaises(driver);
    return MotionSessionScreen.exercise(
      exercise: seatedArmRaiseExercise,
      library: library,
      history: history,
      driverFactory: () => driver,
      cueSpeaker: speaker,
      preferences: preferences,
      onSessionLogged: (MotionSessionRecord record) async => logged.add(record),
      openReport: reports.open,
    );
  }

  Future<void> open(
    WidgetTester tester, {
    FakeCaptureDriver? camera,
    MotionCoachPreferences? preferences,
  }) async {
    await pumpSession(
      tester,
      session(camera: camera, preferences: preferences),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Ends the exercise before its target, which asks first.
  Future<void> endEarly(WidgetTester tester) async {
    await tester.tap(find.text('Finish'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.tap(find.text('End and view results'));
    await tester.pump();
  }

  void background(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  group('getting in place', () {
    testWidgets('counts down and starts without a touch', (tester) async {
      await open(tester);
      body.wait(30);
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      expect(speaker.spoken, contains('Three. Two. One.'));
      expect(driver.startCalls, 0);

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(driver.startCalls, 1);
      expect(find.text('Follow the guide'), findsOneWidget);
      expect(find.bySemanticsLabel('0 of 5 repetitions'), findsOneWidget);
      expect(find.bySemanticsLabel('Recording on this device'), findsOneWidget);
    });

    testWidgets('finishes a sentence before it counts', (tester) async {
      await open(tester);
      speaker.length = const Duration(milliseconds: 2500);
      body.wait(4, wellFramed: false);
      await tester.pump(const Duration(milliseconds: 800));
      expect(speaker.spoken, hasLength(1));
      body.wait(30);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('3'), findsNothing);
      expect(speaker.spoken, hasLength(1));

      // The person holds still, so only the end of the sentence starts it.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      expect(speaker.spoken.last, 'Three. Two. One.');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(speaker.spoken.last, seatedArmRaiseExercise.instructions);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('drops the countdown when the person leaves the picture', (
      tester,
    ) async {
      await open(tester);
      body.wait(30);
      await tester.pump(const Duration(seconds: 1));
      body.wait(4, wellFramed: false);
      await tester.pump();
      expect(
        find.text('Move farther from the phone to show your face'),
        findsOneWidget,
      );
      expect(find.text('2'), findsNothing);

      await tester.pump(const Duration(seconds: 5));
      expect(driver.startCalls, 0);
      expect(
        speaker.spoken,
        contains('Move farther from the phone to show your face'),
      );

      // The countdown begins again from three once the person is back.
      body.wait(30);
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('waits for someone who is still walking', (tester) async {
      await open(tester);
      for (int index = 0; index < 40; index += 1) {
        driver.emit(_shifted(index * 60, index.isEven ? 0 : 0.12));
      }
      await tester.pump();
      expect(find.text('3'), findsNothing);
      expect(find.text("You're in view"), findsOneWidget);
    });

    testWidgets('keeps a start button for people who prefer it', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Start now'));
      await tester.pump();
      expect(driver.startCalls, 0, reason: 'nobody is in view yet');
      await startByHand(tester, body);
      expect(driver.startCalls, 1);
      expect(find.bySemanticsLabel('0 of 5 repetitions'), findsOneWidget);
    });

    testWidgets('explains how to recover from denied camera access', (
      tester,
    ) async {
      await open(
        tester,
        camera: FakeCaptureDriver(
          initializeError: CameraException('CameraAccessDenied', ''),
        ),
      );
      expect(find.text('Camera access is needed'), findsOneWidget);
      expect(find.textContaining('Try again and allow access'), findsOneWidget);
      // Finding this app in the phone's settings by hand is a real barrier
      // for someone with a tremor.
      expect(find.text('Open device settings'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(driver.disposeCalls, 1);

      // Coming back from the settings tries the camera again by itself.
      driver = FakeCaptureDriver();
      background(tester, AppLifecycleState.paused);
      background(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(driver.isInitialized, isTrue);
      expect(find.text('Camera access is needed'), findsNothing);
    });

    testWidgets('says when the phone has no front camera', (tester) async {
      await open(
        tester,
        camera: FakeCaptureDriver(
          initializeError: CameraException('NoCamera', ''),
        ),
      );
      expect(find.textContaining('needs a front camera'), findsOneWidget);
      expect(find.text('Open device settings'), findsNothing);
      // Opening the camera again would fail in the same way.
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Go back'), findsOneWidget);
    });

    test('names each camera problem and offers what can solve it', () {
      MotionProblem of(String code) =>
          MotionProblem.fromCamera(CameraException(code, null));
      final List<MotionProblem> problems = <MotionProblem>[
        of('CameraAccessDenied'),
        of('CameraAccessDeniedWithoutPrompt'),
        of('CameraAccessRestricted'),
        of('NoCamera'),
        of('anything else'),
        MotionProblem.fromCamera(StateError('the pose model did not load')),
        MotionProblem.trackingStopped,
        MotionProblem.turnedOff,
      ];
      expect(
        problems.map((MotionProblem problem) => problem.title).toSet(),
        hasLength(problems.length),
      );
      expect(problems.map((MotionProblem problem) => problem.remedy), const [
        MotionRemedy.tryAgainOrSettings,
        MotionRemedy.settings,
        MotionRemedy.settings,
        MotionRemedy.none,
        MotionRemedy.tryAgain,
        MotionRemedy.tryAgain,
        MotionRemedy.tryAgain,
        MotionRemedy.none,
      ]);
    });

    test('sends a refusal on iOS to the settings', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final MotionProblem problem = MotionProblem.fromCamera(
        CameraException('CameraAccessDenied', null),
      );
      debugDefaultTargetPlatformOverride = null;
      expect(problem.remedy, MotionRemedy.settings);
    });
  });

  testWidgets('two people in view see and hear where to stand', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await open(tester);
    body.wait(6, people: 2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Stay in the middle'), findsOneWidget);
    expect(find.text('A helper can stand at your side.'), findsOneWidget);
    expect(speaker.spoken, <String>['Stay in the middle']);

    await startByHand(tester, body);
    final int said = speaker.spoken.length;
    body.wait(6, people: 2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Stay in the middle'), findsOneWidget);
    expect(find.text('Counting is paused.'), findsOneWidget);
    expect(speaker.spoken.skip(said), <String>['Stay in the middle']);
    expect(
      find.bySemanticsLabel('Stay in the middle. Counting is paused.'),
      findsOneWidget,
    );
    handle.dispose();
  });

  group('recording', () {
    testWidgets('finishes at the target and hands over the recording once', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      for (int index = 0; index < 5; index += 1) {
        body.raise();
      }
      await tester.pump();
      expect(find.text('Done'), findsOneWidget);
      // The recording holds the end of the last movement.
      expect(driver.stopCalls, 0);
      body.wait(5);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Report'), findsOneWidget);
      final call = reports.all.single;
      expect(call.videoPath, FakeCaptureDriver.videoPath);
      expect(call.source, MotionVideoSource.inAppFrontCamera);
      expect(call.replaceRoute, isTrue);
      expect(call.count!.completedRepetitions, 5);
      expect(call.count!.steps.single.status, MotionStepStatus.completed);
      expect(history.entries.single.id, call.count!.id);
      expect(logged.single.id, call.count!.id);
      expect(call.samples.length, greaterThan(5 * repPhase.length));
      expect(driver.stopCalls, 1);
      expect(driver.cancelCalls, 0);
      expect(driver.disposeCalls, 1);
    });

    testWidgets('finishes early with the large button', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await endEarly(tester);
      await tester.pumpAndSettle();
      expect(reports.all.single.videoPath, FakeCaptureDriver.videoPath);
      expect(reports.all.single.samples, hasLength(repPhase.length));
      expect(reports.all.single.count!.completedRepetitions, 1);
      expect(reports.all.single.count!.endedEarly, isTrue);
    });

    testWidgets('still coaches when the recording cannot start', (
      tester,
    ) async {
      await open(
        tester,
        camera: FakeCaptureDriver(recordingError: StateError('disk full')),
      );
      await startByHand(tester, body);
      expect(find.text('Not recording'), findsOneWidget);
      expect(find.bySemanticsLabel('Recording on this device'), findsNothing);
      body.raise();
      await tester.pump();
      expect(find.text('1'), findsOneWidget);

      await endEarly(tester);
      await tester.pumpAndSettle();
      expect(reports.all.single.videoPath, isEmpty);
      expect(reports.all.single.samples, hasLength(repPhase.length));
      expect(driver.stopCalls, 0);
    });

    testWidgets('a pause holds the recording and goes on with it', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Session paused'), findsOneWidget);
      expect(
        find.textContaining('Your repetition is kept while the app stays open'),
        findsOneWidget,
      );
      expect(
        find.textContaining('The camera stays on, and nothing is recorded'),
        findsOneWidget,
      );
      expect(driver.holdCalls, 1);
      expect(driver.disposeCalls, 0);

      // Nothing is measured while the person rests.
      body.raise();
      await tester.tap(find.text('Resume session'));
      await tester.pump();
      body.wait(8);
      await tester.pump();
      await tester.tap(find.text('Resume now'));
      await tester.pump();
      await tester.pump();
      expect(driver.resumeCalls, 1);
      expect(driver.startCalls, 1);
      expect(find.text('1'), findsOneWidget);

      body.raise();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.bySemanticsLabel('2 of 5 repetitions'), findsOneWidget);
      await endEarly(tester);
      await tester.pumpAndSettle();
      final List<MotionPoseSample> samples = reports.all.single.samples;
      expect(reports.all.single.videoPath, FakeCaptureDriver.videoPath);
      expect(samples, hasLength(2 * repPhase.length));
      for (int index = 1; index < samples.length; index += 1) {
        expect(
          samples[index].detection.timestampMs,
          greaterThan(samples[index - 1].detection.timestampMs),
        );
      }
    });

    testWidgets('a pause without a held recording turns the camera off', (
      tester,
    ) async {
      await open(tester);
      driver.canHold = false;
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pumpAndSettle();
      expect(driver.cancelCalls, 1);
      expect(driver.disposeCalls, 1);
      expect(
        find.textContaining('There is no video of this session'),
        findsOneWidget,
      );

      await tester.tap(find.text('End session and view results'));
      await tester.pumpAndSettle();
      expect(reports.all.single.videoPath, isEmpty);
      expect(reports.all.single.samples, isNotEmpty);
    });

    testWidgets('leaving the app deletes the recording and keeps the count', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(driver.isRecording, isTrue);
      final FakeCaptureDriver first = driver;

      background(tester, AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(first.cancelCalls, 1);
      expect(first.disposeCalls, 1);

      // The camera waits for the person to turn it back on.
      driver = FakeCaptureDriver();
      background(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Session paused'), findsOneWidget);
      expect(driver.isInitialized, isFalse);

      await tester.tap(find.text('Resume session'));
      await tester.pump();
      await tester.pump();
      body.driver = driver;
      body.timestampMs = 0;
      body.wait(8);
      await tester.pump();
      await tester.tap(find.text('Resume now'));
      await tester.pump();
      await tester.pump();
      // A second file would hold only part of the session.
      expect(driver.startCalls, 0);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Not recording'), findsOneWidget);
    });

    testWidgets('leaving the app while finishing keeps the recording', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      driver.stopGate = Completer<void>();
      await endEarly(tester);
      background(tester, AppLifecycleState.paused);
      await tester.pump();
      expect(driver.cancelCalls, 0);
      expect(driver.disposeCalls, 0);

      driver.stopGate!.complete();
      background(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reports.all.single.videoPath, FakeCaptureDriver.videoPath);
      expect(driver.disposeCalls, 1);
    });

    testWidgets('keeps the practice before the camera closes', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(history.entries, isEmpty);
      driver.stopGate = Completer<void>();
      await endEarly(tester);
      await tester.pump();
      expect(driver.stopCalls, 1);
      expect(reports.all, isEmpty);
      expect(history.entries.single.completedRepetitions, 1);
      expect(logged, hasLength(1));

      // The page goes away while the camera still closes.
      await tester.pumpWidget(const SizedBox());
      driver.stopGate!.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(reports.all, isEmpty);
      expect(history.entries, hasLength(1));
      expect(logged, hasLength(1));
    });

    testWidgets('keeps nothing without a repetition', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      // Nobody moves until the time limit of the exercise.
      body.wait(3100);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final MotionSessionRecord count = reports.all.single.count!;
      expect(count.completedRepetitions, 0);
      expect(count.steps.single.status, MotionStepStatus.timeLimit);
      expect(history.entries, isEmpty);
      expect(logged, isEmpty);
    });

    testWidgets('closing asks first, then deletes the recording', (
      tester,
    ) async {
      await pumpSession(tester, const Text('Before'));
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(MaterialPageRoute<void>(builder: (_) => session())),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();

      await tester.tap(find.byTooltip('Close session'));
      await tester.pumpAndSettle();
      expect(find.text('End this session?'), findsOneWidget);
      expect(driver.isRecording, isTrue);
      await tester.tap(find.text('Discard session'));
      await tester.pumpAndSettle();
      expect(find.text('Before'), findsOneWidget);
      expect(driver.cancelCalls, 1);
      expect(driver.disposeCalls, 1);
      expect(reports.all, isEmpty);
      expect(history.entries, isEmpty);
      expect(logged, isEmpty);
      expect(speaker.disposed, isTrue);
    });

    testWidgets('a broken detector stops the session and keeps the count', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      driver.reportPersistentFailure!();
      await tester.pumpAndSettle();
      expect(find.text('Movement tracking stopped'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('End session and view results'), findsOneWidget);
      expect(find.textContaining('Your repetition is kept'), findsOneWidget);
      expect(driver.disposeCalls, 1);
    });

    testWidgets('ending while the camera reopens stays at the end', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      background(tester, AppLifecycleState.paused);
      await tester.pumpAndSettle();
      background(tester, AppLifecycleState.resumed);
      await tester.pump();

      driver = FakeCaptureDriver()
        ..initializeGate = Completer<void>()
        ..disposeGate = Completer<void>();
      await tester.tap(find.text('Resume session'));
      await tester.pump();
      expect(find.text('Starting the camera'), findsOneWidget);
      await tester.tap(find.byTooltip('Close session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End and view results'));
      await tester.pumpAndSettle();
      expect(find.text('Ended'), findsOneWidget);

      driver.initializeGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Ended'), findsOneWidget);
      driver.disposeGate!.complete();
      await tester.pumpAndSettle();
      expect(reports.all, hasLength(1));
    });
  });

  group('resuming', () {
    for (final bool byHand in <bool>[true, false]) {
      testWidgets('leaves no countdown over the person, without speech, '
          '${byHand ? 'after a tap' : 'by itself'}', (tester) async {
        final MotionCoachPreferences silent = MotionCoachPreferences();
        await silent.setSpeechEnabled(false);
        await open(tester, preferences: silent);
        await startByHand(tester, body);
        body.raise();
        await tester.pump();
        await tester.tap(find.byTooltip('Pause session'));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.text('Resume session'));
        await tester.pump();
        body.wait(30);
        await tester.pump();
        if (byHand) await tester.tap(find.text('Resume now'));
        for (int second = 0; second < 4; second += 1) {
          await tester.pump(const Duration(seconds: 1));
        }
        for (int second = 0; second < 6; second += 1) {
          body.wait(8);
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(MotionCountdownNumber), findsNothing);
        }
        expect(driver.resumeCalls, 1);
      });
    }
  });

  group('pausing', () {
    /// Leaves the picture for [seconds] while an exercise runs.
    Future<void> leave(WidgetTester tester, int seconds) async {
      for (int second = 0; second < seconds; second += 1) {
        body.wait(17, wellFramed: false);
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('waits by itself for someone who left, and goes on', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await leave(tester, 6);
      expect(driver.holdCalls, 0);
      await leave(tester, 3);
      expect(driver.holdCalls, 1);
      expect(driver.isMeasuring, isTrue, reason: 'someone has to be noticed');
      expect(find.text('Resume now'), findsOneWidget);

      // Coming back is enough. The countdown goes first.
      for (int second = 0; second < 6; second += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(driver.resumeCalls, 1);
      expect(find.bySemanticsLabel('1 of 5 repetitions'), findsOneWidget);
      expect(speaker.spoken, contains('Three. Two. One.'));
      expect(speaker.spoken.last, "Continue when you're ready.");
    });

    testWidgets('says that it paused when nobody is there', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      for (int second = 0; second < 10; second += 1) {
        for (int frame = 0; frame < 17; frame += 1) {
          driver.emit(emptySample(body.timestampMs));
          body.timestampMs += 60;
        }
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Paused'), findsOneWidget);
      expect(speaker.spoken.last, 'Paused. Come back into view to continue.');
      expect(
        speaker.spoken.where((String line) => line.startsWith('Paused')),
        hasLength(1),
      );
    });

    testWidgets('being out of view does not use up the time', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      final controller = tester
          .widget<MotionSessionView>(find.byType(MotionSessionView))
          .controller;
      // 148 of the 180 seconds, then a few more out of view.
      body.wait(148000 ~/ 60);
      await tester.pump();
      expect(controller.isNearTimeLimit, isFalse);
      await leave(tester, 6);
      expect(controller.isNearTimeLimit, isFalse);
      body.wait(60);
      expect(controller.isNearTimeLimit, isTrue);
    });

    testWidgets('turns the camera off after two minutes and says so', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 100));
      expect(driver.disposeCalls, 0);
      await tester.pump(const Duration(seconds: 21));
      await tester.pump();
      expect(driver.disposeCalls, 1);
      expect(
        find.textContaining('The camera turned off after 2 minutes.'),
        findsOneWidget,
      );
      expect(find.textContaining('Your repetition is kept'), findsOneWidget);
      expect(find.text('Resume session'), findsOneWidget);
    });

    testWidgets('the pose model rests during a pause', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      final controller = tester
          .widget<MotionSessionView>(find.byType(MotionSessionView))
          .controller;
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      expect(driver.isMeasuring, isFalse);
      body.wait(30);
      expect(controller.skeleton.value, isNull);
      expect(controller.isFramingReady, isFalse);

      await tester.tap(find.text('Resume session'));
      await tester.pump();
      expect(driver.isMeasuring, isTrue);
      expect(controller.isFramingReady, isFalse);
      body.wait(8);
      expect(controller.isFramingReady, isTrue);
    });

    testWidgets('Finish asks before the target, and going on is first', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      await tester.tap(find.text('Finish'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('End this session?'), findsOneWidget);
      expect(driver.holdCalls, 1);
      await tester.tap(find.text('Continue exercise'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      body.wait(8);
      await tester.pump();
      await tester.tap(find.text('Resume now'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Finish'), findsOneWidget);
      expect(reports.all, isEmpty);
    });

    testWidgets('Pause and Finish are at least 24 points apart', (
      tester,
    ) async {
      for (final Size size in const <Size>[
        Size(320, 568),
        Size(375, 667),
        Size(402, 874),
      ]) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const SizedBox());
        await open(tester);
        await startByHand(tester, body);
        final double gap =
            tester
                .getRect(find.widgetWithText(MotionCapsuleButton, 'Finish'))
                .left -
            tester.getRect(find.byTooltip('Pause session')).right;
        expect(gap, greaterThanOrEqualTo(24), reason: '$size');
      }
    });

    testWidgets('the way on stays in view at the largest text', (tester) async {
      await loadAppFont();
      for (final Size size in const <Size>[
        Size(320, 568),
        Size(375, 667),
        Size(402, 874),
      ]) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 3.1;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        await tester.pumpWidget(const SizedBox());
        await open(tester);
        await startByHand(tester, body);
        body.raise();
        await tester.pump();
        await tester.tap(find.byTooltip('Pause session'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Resume session').hitTestable(), findsOneWidget);
        await tester.tap(find.byTooltip('Close session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.text('Go back').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('the voice', () {
    testWidgets('says each number, or a correction in its place', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      for (int index = 0; index < 5; index += 1) {
        body.raise(size: 85, stepMs: 340);
        await tester.pump();
      }
      expect(speaker.spoken, <String>[
        seatedArmRaiseExercise.instructions,
        // The arms of the test body are bent.
        'Keep your arms a little straighter, if comfortable.',
        'Two.',
        // Three repetitions are enough for a report.
        'You can stop here, or continue.',
        'Four.',
        'Keep going at your own pace.',
        'Five.',
        'Your session has ended.',
      ]);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets('the first session explains the ring and its marker once', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      Future<void> raise() async {
        body.raise(size: 85, stepMs: 340);
        await tester.pump();
      }

      await open(tester);
      await startByHand(tester, body);
      await raise();
      // The first movement earned a correction, which comes before any tip.
      expect(find.text('The ring shows how far you move'), findsNothing);
      await raise();
      expect(find.text('The ring shows how far you move'), findsOneWidget);
      await raise();
      expect(find.text('Stop here, or continue'), findsOneWidget);
      await raise();
      expect(
        find.text("The white marker shows the guide's pace"),
        findsOneWidget,
      );
      expect(
        speaker.spoken,
        containsAllInOrder(<String>[
          motionPictureTips.first.sentence,
          motionMayStop.sentence,
          motionPictureTips.last.sentence,
        ]),
      );

      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await startByHand(tester, body);
      await raise();
      await raise();
      expect(find.text('The ring shows how far you move'), findsNothing);
      expect(speaker.spoken.last, 'Two.');
    });

    testWidgets('does not say a number over the instructions', (tester) async {
      await open(tester);
      speaker.length = const Duration(seconds: 6);
      await startByHand(tester, body);
      body.raise();
      await tester.pump(const Duration(seconds: 3));
      expect(speaker.spoken.last, seatedArmRaiseExercise.instructions);
      await tester.pump(const Duration(seconds: 4));
      expect(speaker.spoken, isNot(contains('One.')));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
    });

    testWidgets('can be turned off and on from the session', (tester) async {
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await open(tester, preferences: preferences);
      await tester.tap(find.text('Voice on'));
      await tester.pump();
      expect(preferences.speechEnabled, isFalse);
      expect(find.text('Voice off'), findsOneWidget);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(speaker.spoken, isEmpty);

      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Voice off'));
      await tester.pump();
      expect(preferences.speechEnabled, isTrue);
    });

    testWidgets('and a screen reader do not talk at the same time', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      Iterable<String> live() => find.semantics
          .byPredicate(
            (SemanticsNode node) =>
                node.getSemanticsData().flagsCollection.isLiveRegion,
          )
          .evaluate()
          .map((SemanticsNode node) => node.label);
      for (final bool speaks in <bool>[true, false]) {
        final MotionCoachPreferences preferences = MotionCoachPreferences();
        await preferences.setSpeechEnabled(speaks);
        await tester.pumpWidget(const SizedBox());
        await open(tester, preferences: preferences);
        await startByHand(tester, body);
        body.raise(size: 34, stepMs: 500);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        expect(
          live(),
          speaks
              ? isEmpty
              : containsAll(<Matcher>[
                  startsWith('Raise your arms a little higher'),
                  equals('1 of 5 repetitions'),
                ]),
        );
      }
      handle.dispose();
    });
  });

  group('moving', () {
    testWidgets('every control has a role and a name', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await open(tester);
      await startByHand(tester, body);
      for (final String name in <String>[
        'Pause session',
        'Close session',
        'Guide, show instructions',
      ]) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(name)),
          matchesSemantics(
            label: name,
            isButton: true,
            hasEnabledState: name != 'Guide, show instructions',
            isEnabled: name != 'Guide, show instructions',
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );
      }
      await tester.tap(find.bySemanticsLabel('Guide, show instructions'));
      await tester.pump();
      expect(find.text(seatedArmRaiseExercise.instructions), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a camera frame rebuilds nothing and paints two layers', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(402, 874)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(library.loadGuidePoses);
      await open(tester);
      await startByHand(tester, body);
      body.wait(20);
      await tester.pump(const Duration(seconds: 1));
      final List<String> rebuilt = <String>[];
      int painted = 0;
      debugOnRebuildDirtyWidget = (Element element, _) =>
          rebuilt.add('${element.widget.runtimeType}');
      debugOnProfilePaint = (_) => painted += 1;
      const int frames = 30;
      for (int frame = 0; frame < frames; frame += 1) {
        body.hold(10 + frame * 3, 33);
        await tester.pump(const Duration(milliseconds: 33));
      }
      debugOnRebuildDirtyWidget = null;
      debugOnProfilePaint = null;
      expect(rebuilt, isEmpty);
      // The joints, the ring, and the guide figure, with their boundaries.
      expect(painted / frames, lessThan(8));
    });

    testWidgets('moves the gauge without rebuilding the screen', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body
        ..wait(6)
        ..lift(30);
      await tester.pump();

      final MotionSessionView view = tester.widget(
        find.byType(MotionSessionView),
      );
      final ValueNotifier<MotionGauge> gauge = view.controller.gauge;
      final List<double> progress = <double>[];
      gauge.addListener(() => progress.add(gauge.value.progress));
      final double before = gauge.value.progress;
      body.lift(60);
      await tester.pump();

      expect(progress, hasLength(6));
      expect(progress.last, greaterThan(before + 0.3));
      expect(gauge.value.guide, greaterThan(0));
      expect(
        tester.widget(find.byType(MotionSessionView)),
        same(view),
        reason: 'a camera frame must repaint the ring and rebuild nothing',
      );
    });

    testWidgets('lights the mark at the full range until the return', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.wait(6);
      final gauge = tester
          .widget<MotionSessionView>(find.byType(MotionSessionView))
          .controller
          .gauge;
      body.lift(60);
      expect(gauge.value.reached, isFalse);
      body.lift(115);
      expect(gauge.value.reached, isTrue);
      body.lift(40);
      expect(gauge.value.progress, lessThan(1));
      expect(gauge.value.reached, isTrue);
      body.lift(10);
      body.wait(12);
      expect(gauge.value.reached, isFalse);
    });

    testWidgets('shows a short correction and says the whole sentence', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise(size: 34, stepMs: 500);
      await tester.pump();
      const String sentence =
          'Raise your arms a little higher, if comfortable.';
      expect(find.text('Higher'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^$sentence')), findsOneWidget);
      // The correction takes the place of the number.
      expect(speaker.spoken.last, sentence);
      expect(speaker.spoken, isNot(contains('One.')));
      expect(find.text('1'), findsOneWidget);
      // Nothing covers the person while they move.
      expect(find.byType(MotionPoseCompare), findsNothing);

      // The whole sentence and the picture wait for a pause at the phone.
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining(sentence), findsOneWidget);
    });

    testWidgets('says that tracking was lost and what to do', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body
        ..raise()
        ..wait(6, wellFramed: false);
      await tester.pump();
      expect(find.text('Farther away'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Move farther from the phone to show your face. '
          'Counting is paused.',
        ),
        findsOneWidget,
      );
      expect(find.text('Counting is paused.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(
        speaker.spoken.last,
        'Move farther from the phone to show your face',
      );

      body.wait(8);
      await tester.pump();
      expect(find.text('Farther away'), findsNothing);
      expect(find.text('Counting is paused.'), findsNothing);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('shows the coming end when the voice is off', (tester) async {
      final MotionCoachPreferences silent = MotionCoachPreferences();
      await silent.setSpeechEnabled(false);
      await open(tester, preferences: silent);
      await startByHand(tester, body);
      body.wait(2400);
      await tester.pump();
      expect(find.text('Ending'), findsNothing);
      body.wait(120);
      await tester.pump();
      expect(find.text('Ending'), findsOneWidget);
      expect(
        find.bySemanticsLabel('This exercise will end soon'),
        findsOneWidget,
      );
      expect(speaker.spoken, isEmpty);
    });

    testWidgets('warns before the time limit ends the recording', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      // The clock runs on frames, and a gap between them stops it.
      body.wait(2520);
      await tester.pump();
      expect(
        speaker.spoken.where((String line) => line.startsWith('Thirty')),
        hasLength(1),
      );
      body.wait(520);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(reports.all, hasLength(1));
    });

    testWidgets('ignores a camera frame that arrives after closing', (
      tester,
    ) async {
      await open(tester);
      final controller = tester
          .widget<MotionSessionView>(find.byType(MotionSessionView))
          .controller;
      await tester.pumpWidget(const SizedBox.shrink());
      controller.handleSample(armRaiseSample(10, 9000));
      expect(tester.takeException(), isNull);
      expect(speaker.disposed, isTrue);
    });

    testWidgets('fits a small phone and a tablet at the largest text', (
      tester,
    ) async {
      for (final Size size in const <Size>[Size(320, 568), Size(820, 1180)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          MaterialApp(
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: KeyedSubtree(key: ValueKey<Size>(size), child: session()),
          ),
        );
        await tester.pump();
        await tester.pump();
        await startByHand(tester, body);
        body.raise(size: 34, stepMs: 500);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Finish').hitTestable(), findsOneWidget);
      }
      await tester.binding.setSurfaceSize(null);
    });
  });

  group('the camera of a session', () {
    late List<FakeCaptureDriver> drivers;
    late MotionSessionCamera camera;
    setUp(() {
      drivers = <FakeCaptureDriver>[];
      camera = MotionSessionCamera(
        createDriver: () {
          drivers.add(FakeCaptureDriver());
          return drivers.last;
        },
        wantsRecording: true,
      );
    });
    Future<void> start() => camera.open((_) {}, onPersistentFailure: () {});

    test('stays off when it is turned off while the last one closes', () async {
      await start();
      final Completer<void> closing = drivers.single.disposeGate =
          Completer<void>();
      final Future<void> reopening = start();
      // The person leaves before the first camera has closed.
      unawaited(camera.turnOff());
      closing.complete();
      await reopening;
      expect(drivers, hasLength(1));
      expect(camera.isOn, isFalse);
    });

    testWidgets('opens again when the last camera never closes', (
      tester,
    ) async {
      await start();
      drivers.single.disposeGate = Completer<void>();
      final Future<void> reopening = start();
      await tester.pump(const Duration(seconds: 5));
      await reopening;
      expect(drivers, hasLength(2));
      expect(camera.live, same(drivers.last));
    });

    testWidgets('no wait for a camera that stopped answering goes on forever', (
      tester,
    ) async {
      await start();
      await camera.record();
      drivers.single
        ..holdGate = Completer<void>()
        ..stopGate = Completer<void>()
        ..disposeGate = Completer<void>();
      bool? held;
      String? file;
      unawaited(camera.hold().then((bool value) => held = value));
      await tester.pump(const Duration(seconds: 5));
      expect(held, isFalse);

      unawaited(camera.finish().then((String path) => file = path));
      await tester.pump(const Duration(seconds: 9));
      await tester.pump(const Duration(seconds: 5));
      expect(file, isEmpty);
    });

    testWidgets('a recording that starts too late asks for a new camera', (
      tester,
    ) async {
      await start();
      drivers.single.startGate = Completer<void>();
      bool? ready;
      unawaited(camera.record().then((bool value) => ready = value));
      await tester.pump(const Duration(seconds: 9));
      expect(ready, isFalse);
      expect(camera.isRecording, isFalse);

      await start();
      expect(await camera.record(), isTrue);
      expect(drivers.last.startCalls, 0);
    });

    test('goes on with a recording whose pause was still under way', () async {
      await start();
      await camera.record();
      final Completer<void> holding = drivers.single.holdGate =
          Completer<void>();
      unawaited(camera.hold());
      final Future<bool> resumed = camera.record();
      holding.complete();
      expect(await resumed, isTrue);
      expect(drivers.single.resumeCalls, 1);
    });
  });

  test('the engine tells the gauge where the guide would be', () {
    const LiveMotionState moving = LiveMotionState(
      phase: LiveExercisePhase.moving,
      progress: 1.3,
      referencePhase: 0.25,
      referenceProgress: 0.6,
      isTracking: true,
    );
    final MotionGauge gauge = MotionGauge.fromMotion(moving, MotionGauge.idle);
    expect(gauge.progress, 1);
    expect(gauge.guide, 0.6);
    expect(gauge.reached, isTrue);
  });
}

/// A well-framed sample of someone standing [offset] picture widths aside.
MotionPoseSample _shifted(int timestampMs, double offset) =>
    shiftSample(armRaiseSample(10, timestampMs), offset);
