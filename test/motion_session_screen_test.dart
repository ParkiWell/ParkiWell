import 'dart:async';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_instructions.dart'
    show motionStopAdvice;
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_camera.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_message.dart';
import 'package:parkiwell/motion_coach/motion_session_outline.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_stage.dart';
import 'package:parkiwell/motion_coach/motion_session_view.dart';
import 'package:parkiwell/motion_coach/motion_session_words.dart';
import 'package:parkiwell/motion_coach/motion_skeleton_overlay.dart';
import 'package:parkiwell/motion_coach/motion_video_analyzer.dart';
import 'package:parkiwell/theme/app_theme.dart';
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
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  late FakeCaptureDriver driver;
  late FakeCueSpeaker speaker;
  late ReportCalls reports;
  late ArmRaises body;
  late MotionSessionHistory history;
  late List<MotionSessionRecord> logged;
  late List<MotionExerciseDefinition> helped;
  setUp(() {
    history = MotionSessionHistory();
    logged = <MotionSessionRecord>[];
    helped = <MotionExerciseDefinition>[];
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
      openHelp: (_, MotionExerciseDefinition exercise) async =>
          helped.add(exercise),
    );
  }

  /// A person who goes on with a raised hand, after a pause for example.
  Future<void> goOn(WidgetTester tester) => startByHand(tester, body);

  Finder headline(String text) => find.descendant(
    of: find.byType(MotionHeadline),
    matching: find.text(text),
  );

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
    testWidgets('waits in position until someone raises one hand', (
      tester,
    ) async {
      await open(tester);
      expect(speaker.spoken, <String>[seatedArmRaiseExercise.setupHint]);
      body.settle();
      await tester.pump();
      expect(headline('Raise one hand to start'), findsOneWidget);
      expect(find.text("You're in position"), findsOneWidget);
      expect(speaker.spoken.last, SessionLines.readyForHand);

      // Standing still in view starts nothing, however long it lasts.
      for (int second = 0; second < 60; second += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(driver.startCalls, 0);
      expect(headline('Raise one hand to start'), findsOneWidget);
      expect(
        speaker.spoken.where((line) => line == SessionLines.readyForHand),
        hasLength(2),
        reason: 'asked once, and once more after 20 seconds',
      );

      body.raiseHand();
      await tester.pump();
      expect(find.text('5'), findsOneWidget);
      expect(speaker.spoken.last, 'Starting in five.');
      for (final String left in <String>['4', '3', '2', '1']) {
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(left), findsOneWidget);
      }
      expect(driver.startCalls, 0);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(driver.startCalls, 1);
      expect(headline('Raise your arms'), findsOneWidget);
      expect(find.bySemanticsLabel('0 of 5 repetitions'), findsOneWidget);
      expect(find.bySemanticsLabel('Recording on this device'), findsOneWidget);
    });

    testWidgets('a hand on the way into position is no sign', (tester) async {
      await open(tester);
      body.raiseHand();
      await tester.pump();
      body.settle();
      await tester.pump();
      expect(headline('Raise one hand to start'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(driver.startCalls, 0);
    });

    testWidgets('drops the countdown when the person leaves the picture', (
      tester,
    ) async {
      await open(tester);
      body.settle();
      await tester.pump();
      body.raiseHand();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(MotionCountdownNumber), findsOneWidget);
      body.wait(25, wellFramed: false);
      await tester.pump();
      expect(
        headline('Move the phone farther away to show your hips'),
        findsOneWidget,
      );
      expect(find.byType(MotionCountdownNumber), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      expect(driver.startCalls, 0);

      // Back in position, the sign has to be given again.
      body.settle();
      await tester.pump();
      expect(headline('Raise one hand to start'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(driver.startCalls, 0);
    });

    testWidgets('waits for someone who is still walking', (tester) async {
      await open(tester);
      for (int index = 0; index < 80; index += 1) {
        driver.emit(_shifted(index * 60, index.isEven ? 0 : 0.12));
      }
      await tester.pump();
      expect(headline('Raise one hand to start'), findsNothing);
      expect(headline('Stay where you are'), findsOneWidget);
    });

    testWidgets('a tap on Start counts for the way back to the chair', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(find.text(SessionLines.startsWhenPlaced), findsOneWidget);
      expect(find.text('Not yet'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(driver.startCalls, 0, reason: 'nobody is in view yet');

      body.settle();
      await tester.pump();
      expect(find.byType(MotionCountdownNumber), findsOneWidget);
      // Someone who tapped from the phone walks through the picture.
      body.wait(25, wellFramed: false);
      await tester.pump();
      expect(find.byType(MotionCountdownNumber), findsNothing);
      body.settle();
      await tester.pump();
      await countDown(tester);
      expect(driver.startCalls, 1);
      expect(find.bySemanticsLabel('0 of 5 repetitions'), findsOneWidget);
    });

    testWidgets('Not yet takes back a start', (tester) async {
      await open(tester);
      body.settle();
      await tester.pump();
      await tester.tap(find.text('Start'));
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Not yet'));
      await tester.pump();
      expect(headline('Raise one hand to start'), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      expect(driver.startCalls, 0);
    });

    testWidgets('offers once to start by itself after 40 seconds', (
      tester,
    ) async {
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await open(tester, preferences: preferences);
      body.settle();
      await tester.pump();
      for (int second = 0; second < 39; second += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Start automatically'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Start automatically'), findsOneWidget);
      await tester.tap(find.text('Start automatically'));
      await tester.pump();
      expect(preferences.startsAutomatically, isTrue);

      await tester.pump(const Duration(seconds: 1));
      expect(headline('Starting in 10 seconds'), findsOneWidget);
      expect(speaker.spoken.last, SessionLines.startsByItself);
      await tester.pump(const Duration(seconds: 1));
      expect(headline('Starting in 9 seconds'), findsOneWidget);
      for (int second = 0; second < 4; second += 1) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('5'), findsOneWidget);
      await countDown(tester);
      expect(driver.startCalls, 1);

      // The next session has the setting and does not offer it.
      await tester.pumpWidget(const SizedBox());
      await preferences.setStartsAutomatically(false);
      await open(tester, preferences: preferences);
      body.settle();
      await tester.pump();
      for (int second = 0; second < 45; second += 1) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Start automatically'), findsNothing);
    });

    testWidgets('an automatic start can wait, and starts after a sign', (
      tester,
    ) async {
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await preferences.setStartsAutomatically(true);
      await open(tester, preferences: preferences);
      body.settle();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Not yet'));
      await tester.pump();
      for (int second = 0; second < 15; second += 1) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(driver.startCalls, 0);
      body.raiseHand();
      await tester.pump();
      await countDown(tester);
      expect(driver.startCalls, 1);
    });

    testWidgets('offers help after 30 seconds of trouble', (tester) async {
      await open(tester);
      body.wait(480, wellFramed: false);
      await tester.pump();
      expect(find.text('Positioning help'), findsNothing);
      body.wait(40, wellFramed: false);
      await tester.pump();
      final FakeCaptureDriver first = driver;
      driver = FakeCaptureDriver();
      await tester.tap(find.text('Positioning help'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(helped, <MotionExerciseDefinition>[seatedArmRaiseExercise]);
      expect(first.disposeCalls, 1, reason: 'the help needs the camera');
      expect(driver.isInitialized, isTrue);
    });

    testWidgets('someone who cannot get fully into view can start anyway', (
      tester,
    ) async {
      MotionCapsuleButton button(String label) =>
          tester.widget(find.widgetWithText(MotionCapsuleButton, label));
      await open(tester);
      body.wait(20, wellFramed: false);
      await tester.pump();
      expect(button('Start').isPrimary, isFalse, reason: 'it has to wait');
      body.settle();
      await tester.pump();
      expect(button('Start').isPrimary, isTrue);

      body.wait(540, wellFramed: false);
      await tester.pump();
      expect(button('Start anyway').isPrimary, isFalse);
      await tester.tap(find.text('Start anyway'));
      await tester.pump();
      expect(headline('Get ready'), findsOneWidget);
      expect(
        find.text('Motion Coach counts only what the camera can see.'),
        findsOneWidget,
      );
      body.wait(10, wellFramed: false);
      await countDown(tester);
      expect(driver.startCalls, 1);

      // The exercise goes on, and the coach does not repeat what it misses.
      final int said = speaker.spoken.length;
      body.wait(300, wellFramed: false);
      await tester.pump(const Duration(seconds: 5));
      expect(headline('Raise your arms'), findsOneWidget);
      expect(find.text('Counting is paused.'), findsOneWidget);
      expect(speaker.spoken.skip(said), isNot(contains(startsWith('Move'))));
      expect(find.byType(MotionBodyOutline), findsNothing);
      body.raise();
      await tester.pump();
      expect(find.bySemanticsLabel('1 of 5 repetitions'), findsOneWidget);

      // It still waits for someone who has left.
      for (int index = 0; index < 100; index += 1) {
        driver.emit(emptySample(body.timestampMs));
        body.timestampMs += 100;
      }
      await tester.pump();
      expect(headline('Come back into view'), findsOneWidget);
      body.wait(60, wellFramed: false);
      await tester.pump();
      expect(find.text('Continue anyway'), findsNothing);
    });

    testWidgets('explains a camera that takes long to start', (tester) async {
      await open(
        tester,
        camera: FakeCaptureDriver()..initializeGate = Completer<void>(),
      );
      expect(headline('Starting the camera'), findsOneWidget);
      expect(find.textContaining('This can take'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      expect(
        find.textContaining(
          "This can take a few seconds. Nothing starts until you're ready.",
        ),
        findsOneWidget,
      );
      driver.initializeGate!.complete();
      await tester.pump();
    });

    testWidgets('shows the joints only while the person gets in position', (
      tester,
    ) async {
      await open(tester);
      body.wait(4);
      await tester.pump();
      expect(find.byType(MotionSkeletonOverlay), findsOneWidget);
      await startByHand(tester, body);
      expect(find.byType(MotionSkeletonOverlay), findsNothing);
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
    body.wait(60, people: 2);
    await tester.pump();
    // A problem that lasts is worth a sentence, and one on the way is not.
    await tester.pump(const Duration(seconds: 3));
    expect(speaker.spoken, <String>[seatedArmRaiseExercise.setupHint]);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Stay in the middle'), findsOneWidget);
    expect(
      find.text('If someone is helping you, they can stand beside you.'),
      findsOneWidget,
    );
    expect(speaker.spoken.last, 'Stay in the middle');

    await startByHand(tester, body);
    final int said = speaker.spoken.length;
    body.wait(60, people: 2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Stay in the middle'), findsOneWidget);
    expect(find.text('Counting is paused.'), findsOneWidget);
    expect(speaker.spoken.skip(said), <String>['Stay in the middle']);
    expect(
      find.bySemanticsLabel('0 of 5 repetitions. Counting is paused.'),
      findsOneWidget,
    );
    handle.dispose();
  });

  group('behind another page', () {
    /// Opens a page of the app over the session, as a link from an email does.
    Future<NavigatorState> cover(WidgetTester tester) async {
      final NavigatorState navigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Account')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      return navigator;
    }

    Future<void> leaveAndReturn(WidgetTester tester) async {
      background(tester, AppLifecycleState.paused);
      await tester.pump();
      background(tester, AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('the camera stays off while the positioning help is open', (
      tester,
    ) async {
      final List<FakeCaptureDriver> cameras = <FakeCaptureDriver>[];
      await pumpSession(
        tester,
        MotionSessionScreen.exercise(
          exercise: seatedArmRaiseExercise,
          library: library,
          history: history,
          driverFactory: () {
            cameras.add(FakeCaptureDriver());
            return cameras.last;
          },
          cueSpeaker: speaker = FakeCueSpeaker(),
          openHelp: (BuildContext context, _) =>
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('Help')),
                ),
              ),
        ),
      );
      await tester.pump();
      await tester.pump();
      ArmRaises(cameras.single).wait(560, wellFramed: false);
      await tester.pump();
      await tester.tap(find.text('Positioning help'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Help'), findsOneWidget);
      expect(cameras.single.isInitialized, isFalse);

      await leaveAndReturn(tester);
      await leaveAndReturn(tester);
      expect(find.text('Help'), findsOneWidget);
      expect(cameras, hasLength(1));

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(cameras, hasLength(2));
      expect(cameras.last.isInitialized, isTrue);
      expect(find.text('Stay where you are'), findsNothing);
      expect(find.byType(MotionLiveLayout), findsOneWidget);
    });

    testWidgets('a session that has not started waits with its camera off', (
      tester,
    ) async {
      await open(tester);
      final FakeCaptureDriver first = driver;
      body.settle();
      await tester.pump();
      driver = FakeCaptureDriver();
      final NavigatorState navigator = await cover(tester);
      expect(first.isInitialized, isFalse);
      await leaveAndReturn(tester);
      expect(driver.isInitialized, isFalse);

      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(driver.isInitialized, isTrue);
    });

    testWidgets('a session under way pauses and keeps its count', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      final FakeCaptureDriver first = driver;
      driver = FakeCaptureDriver();
      final NavigatorState navigator = await cover(tester);
      expect(first.disposeCalls, 1);
      await leaveAndReturn(tester);

      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Session paused'), findsOneWidget);
      expect(driver.isInitialized, isFalse);
      expect(history.entries.single.completedRepetitions, 1);
    });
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
      expect(headline('Exercise completed'), findsOneWidget);
      expect(speaker.spoken.last, "That's five repetitions.");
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
      expect(find.text('Saved on this device.'), findsOneWidget);
      expect(find.text('Recording is paused.'), findsOneWidget);
      expect(
        find.text(
          'After 2 minutes, the camera turns off and only the video is deleted. '
          'Your repetition still counts.',
        ),
        findsOneWidget,
      );
      expect(driver.holdCalls, 1);
      expect(driver.disposeCalls, 0);

      // Nothing is measured while the person rests.
      body.raise();
      await tester.tap(find.text('Resume session'));
      await tester.pump();
      body.settle();
      await tester.pump();
      expect(headline('Raise one hand to continue'), findsOneWidget);
      await goOn(tester);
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
        find.textContaining("There's no video of this session"),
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
      await goOn(tester);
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

    testWidgets('a discarded session stays away when the app closes at once', (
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
      await tester.tap(find.text('Discard session'));
      await tester.pump();
      await tester.pump();
      // The page still slides away.
      expect(find.byType(MotionSessionScreen), findsOneWidget);
      background(tester, AppLifecycleState.paused);
      await tester.pump();
      background(tester, AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Before'), findsOneWidget);
      expect(history.entries, isEmpty);
      expect(logged, isEmpty);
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
      expect(
        find.textContaining('Your 1 repetition is saved on this device.'),
        findsOneWidget,
      );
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
      expect(headline('Session ended'), findsOneWidget);

      driver.initializeGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(headline('Session ended'), findsOneWidget);
      driver.disposeGate!.complete();
      await tester.pumpAndSettle();
      expect(reports.all, hasLength(1));
    });
  });

  group('pausing', () {
    /// Leaves the picture for [seconds] while an exercise runs.
    Future<void> leave(WidgetTester tester, int seconds) async {
      for (int second = 0; second < seconds; second += 1) {
        body.wait(17, wellFramed: false);
        await tester.pump(const Duration(seconds: 1));
      }
    }

    testWidgets('waits for someone who left until they give a sign', (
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
      expect(find.text('Paused'), findsOneWidget);

      // Coming back alone starts nothing.
      for (int second = 0; second < 12; second += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(driver.resumeCalls, 0);
      expect(headline('Raise one hand to continue'), findsOneWidget);
      await goOn(tester);
      expect(driver.resumeCalls, 1);
      expect(find.bySemanticsLabel('1 of 5 repetitions'), findsOneWidget);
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
      // 158 of the 180 seconds, then a few more out of view.
      body.wait(158000 ~/ 60);
      await tester.pump();
      expect(controller.isNearTimeLimit, isFalse);
      await leave(tester, 7);
      expect(controller.isNearTimeLimit, isFalse);
      // Back in view, they have the usual 20 seconds to begin again.
      body.wait(19000 ~/ 60);
      expect(controller.isNearTimeLimit, isFalse);
      body.wait(30);
      expect(controller.isNearTimeLimit, isTrue);
    });

    /// Each way in which an exercise can stop and go on.
    final Map<String, Future<void> Function(WidgetTester tester)> breaks =
        <String, Future<void> Function(WidgetTester tester)>{
          'a pause': (WidgetTester tester) async {
            await tester.tap(find.byTooltip('Pause session'));
            await tester.pump(const Duration(seconds: 60));
            await tester.tap(find.text('Resume session'));
            await tester.pump();
            await goOn(tester);
          },
          'leaving the view': (WidgetTester tester) async {
            await leave(tester, 10);
            // The coach waits a moment until the person is back for good.
            body.settle();
            await tester.pump();
            await goOn(tester);
          },
          'leaving the view for a moment': (WidgetTester tester) =>
              leave(tester, 6),
          'losing the camera to a call': (WidgetTester tester) async {
            body.timestampMs += 60000;
          },
        };
    for (final (String notice, String limit) in <(String, String)>[
      (SessionLines.endsUnlessMoving, 'a still person'),
      (SessionLines.endsSoon, 'five minutes'),
    ]) {
      for (final MapEntry<String, Future<void> Function(WidgetTester)> way
          in breaks.entries) {
        testWidgets('after ${way.key}, the end for $limit is announced again', (
          tester,
        ) async {
          await open(tester);
          await startByHand(tester, body);
          int said() =>
              speaker.spoken.where((String line) => line == notice).length;
          bool hasEnded() => headline('Session ended').evaluate().isNotEmpty;
          while (said() == 0) {
            expect(hasEnded(), isFalse);
            // Movements that are too small to count keep the exercise going.
            if (notice == SessionLines.endsSoon) {
              for (final double phase in repPhase.take(9)) {
                for (int ms = 0; ms < 450; ms += 60) {
                  body.hold(10 + 10 * phase, 60);
                }
              }
            }
            body.wait(10);
            await tester.pump();
          }
          // Ten of the fifteen seconds to react are over.
          body.wait(167);
          await tester.pump();
          expect(hasEnded(), isFalse);

          await way.value(tester);
          final int before = said();
          final int wentOnMs = body.timestampMs;
          while (said() == before) {
            expect(hasEnded(), isFalse);
            expect(body.timestampMs - wentOnMs, lessThan(30000));
            body.wait(1);
            await tester.pump();
          }
          final int announcedMs = body.timestampMs;
          while (!hasEnded()) {
            expect(body.timestampMs - announcedMs, lessThan(16000));
            body.wait(1);
            await tester.pump();
          }
          expect(body.timestampMs - announcedMs, greaterThanOrEqualTo(14900));
          await tester.pump(const Duration(seconds: 3));
          await tester.pump(const Duration(seconds: 3));
          expect(reports.all, hasLength(1));
        });
      }
    }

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
      expect(find.text('The camera turned off.'), findsOneWidget);
      expect(
        find.textContaining(
          'Your video was deleted. Your repetition still counts.',
        ),
        findsOneWidget,
      );
      expect(find.text('Saved on this device.'), findsOneWidget);
      expect(find.text('Resume session'), findsOneWidget);
    });

    testWidgets('the camera stays on for someone who has given the sign', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      for (int frame = 0; frame < 160; frame += 1) {
        driver.emit(emptySample(body.timestampMs));
        body.timestampMs += 60;
      }
      await tester.pump();
      expect(find.text('Paused'), findsOneWidget);
      await tester.pump(const Duration(seconds: 117));
      body.settle();
      await tester.pump();
      body.raiseHand();
      await tester.pump();
      for (int second = 0; second < 4; second += 1) {
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(MotionCountdownNumber), findsOneWidget);
      }
      // Someone who takes the sign back gets the whole two minutes again.
      await tester.tap(find.text('Not yet'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 118));
      expect(driver.disposeCalls, 0);
      await tester.pump(const Duration(seconds: 3));
      expect(driver.disposeCalls, 1);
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
      body.wait(15);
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
      await goOn(tester);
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

    testWidgets('the way to put off an automatic start fits every phone', (
      tester,
    ) async {
      await loadAppFont();
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await preferences.setStartsAutomatically(true);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.view.devicePixelRatio = 1;
      for (final Size size in const <Size>[
        Size(320, 568),
        Size(402, 874),
        Size(874, 402),
      ]) {
        for (final double scale in const <double>[1, 3.1]) {
          final String reason = '$size at $scale';
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpWidget(const SizedBox());
          await open(tester, preferences: preferences);
          body.settle();
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          expect(
            find.text('Not yet').hitTestable(),
            findsOneWidget,
            reason: reason,
          );
          final RenderParagraph words = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(motionStopAdvice),
              matching: find.byType(RichText),
            ),
          );
          expect(
            words.getMaxIntrinsicHeight(words.size.width),
            lessThanOrEqualTo(words.size.height),
            reason: reason,
          );
          expect(tester.takeException(), isNull, reason: reason);
        }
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
    testWidgets(
      'says the first movement, then the number before a suggestion',
      (tester) async {
        await open(tester);
        await startByHand(tester, body);
        speaker.spoken.clear();
        for (int index = 0; index < 5; index += 1) {
          body.raise(size: 85, stepMs: 340);
          await tester.pump();
        }
        expect(speaker.spoken, <String>[
          'Lower your arms',
          'One.',
          // The arms of the test body are bent.
          'Keep your arms a little straighter, if comfortable.',
          'Two.',
          'Three.',
          'Four.',
          "That's five repetitions.",
        ]);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('begins the exercise with the first movement', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      expect(speaker.spoken.last, 'Raise your arms');
    });

    testWidgets('speaks one sentence after the other', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      speaker
        ..spoken.clear()
        ..length = const Duration(milliseconds: 900);
      body.raise(size: 85, stepMs: 340);
      await tester.pump();
      expect(speaker.spoken, <String>['Lower your arms']);
      await tester.pump(const Duration(milliseconds: 900));
      expect(speaker.spoken, <String>['Lower your arms', 'One.']);
      await tester.pump(const Duration(milliseconds: 900));
      expect(speaker.spoken.last, startsWith('Keep your arms'));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('leaves out a number that would come late', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      speaker
        ..spoken.clear()
        ..length = const Duration(seconds: 6);
      body.raise();
      await tester.pump(const Duration(seconds: 7));
      expect(speaker.spoken, isNot(contains('One.')));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
    });

    testWidgets('can be turned off and on from the session', (tester) async {
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await open(tester, preferences: preferences);
      speaker.spoken.clear();
      await tester.tap(find.byType(MotionVoiceButton));
      await tester.pump();
      expect(preferences.speechEnabled, isFalse);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(speaker.spoken, isEmpty);

      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byType(MotionVoiceButton));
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
        body.raise(size: 85, stepMs: 340);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        expect(
          live(),
          speaks
              ? isEmpty
              : containsAll(<Matcher>[
                  startsWith('Keep your arms a little straighter'),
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
      for (final String name in <String>['Pause session', 'Close session']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel(name)),
          matchesSemantics(
            label: name,
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );
      }
      handle.dispose();
    });

    testWidgets('a screen reader comes to the words before the controls', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await open(tester);
      await startByHand(tester, body);
      expect(
        tester.semantics.simulatedAccessibilityTraversal().map(
          (SemanticsNode node) => node.label,
        ),
        containsAllInOrder(<String>[
          'Raise your arms',
          '0 of 5 repetitions',
          'Pause session',
          'Finish',
        ]),
      );
      handle.dispose();
    });

    testWidgets('a camera frame rebuilds nothing and paints two layers', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(402, 874)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
      // The words change once, when the arms are at the top.
      expect(rebuilt.where((String name) => name == 'MotionHeadline'), isEmpty);
      // The ring and the figure, with their boundaries.
      expect(painted / frames, lessThan(8));
    });

    testWidgets('fills the ring without rebuilding the screen', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body
        ..wait(6)
        ..lift(20);
      await tester.pump();

      final MotionSessionView view = tester.widget(
        find.byType(MotionSessionView),
      );
      final ValueNotifier<double> fill = view.controller.fill;
      final List<double> seen = <double>[];
      fill.addListener(() => seen.add(fill.value));
      final double before = fill.value;
      body.lift(36);
      await tester.pump();

      expect(seen, isNotEmpty);
      expect(seen.last, greaterThan(before));
      expect(
        tester.widget(find.byType(MotionSessionView)),
        same(view),
        reason: 'a camera frame must repaint the ring and rebuild nothing',
      );
    });

    testWidgets('the instruction follows the movement', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body.wait(10);
      await tester.pump();
      expect(headline('Raise your arms'), findsOneWidget);
      body.lift(60);
      await tester.pump();
      expect(headline('Raise your arms'), findsOneWidget);
      for (int frame = 0; frame < 20; frame += 1) {
        body.hold(85, 60);
      }
      await tester.pump();
      expect(headline('Lower your arms'), findsOneWidget);
      body.lift(10);
      body.wait(20);
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('a suggestion is one sentence while the person rests', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise(size: 85, stepMs: 500);
      await tester.pump();
      const String sentence =
          'Keep your arms a little straighter, if comfortable';
      expect(headline(sentence), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      // It gives way when the next movement begins.
      body.wait(15);
      body.lift(28);
      await tester.pump();
      expect(headline(sentence), findsNothing);
      expect(headline('Raise your arms'), findsOneWidget);
    });

    testWidgets('a pause shows no suggestion', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body.raise(size: 85, stepMs: 340);
      await tester.pump();
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('if comfortable'), findsNothing);
    });

    testWidgets('says that tracking was lost and what to do', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      body
        ..raise()
        ..wait(60, wellFramed: false);
      await tester.pump();
      const String help = 'Move the phone farther away to show your hips';
      expect(headline(help), findsOneWidget);
      expect(find.text('Counting is paused.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(speaker.spoken.last, help);

      body.wait(50);
      await tester.pump();
      expect(headline(help), findsNothing);
      expect(find.text('Counting is paused.'), findsNothing);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('shows the coming end when the voice is off', (tester) async {
      final MotionCoachPreferences silent = MotionCoachPreferences();
      await silent.setSpeechEnabled(false);
      await open(tester, preferences: silent);
      await startByHand(tester, body);
      body.wait(2600);
      await tester.pump();
      const String notice =
          "This exercise will end soon. Move again if you'd like to continue";
      expect(headline(notice), findsNothing);
      body.wait(200);
      await tester.pump();
      expect(headline(notice), findsOneWidget);
      expect(speaker.spoken, isEmpty);
    });

    testWidgets('warns before the time limit ends the recording', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      // The clock runs on frames, and a gap between them stops it.
      body.wait(2800);
      await tester.pump();
      expect(
        speaker.spoken.where(
          (String line) => line == SessionLines.endsUnlessMoving,
        ),
        hasLength(1),
      );
      driver.stopGate = Completer<void>();
      body.wait(300);
      await tester.pump(const Duration(seconds: 1));
      // The page and the voice say the same.
      expect(speaker.spoken.last, SessionLines.ended);
      expect(headline('Session ended'), findsOneWidget);
      driver.stopGate!.complete();
      await tester.pumpAndSettle();
      expect(reports.all, hasLength(1));
    });

    /// One movement for each of [lengths], in seconds, with a rest of
    /// [restS] after it, until the session ends. Returns how long it took.
    Future<int> moveSlowly(
      WidgetTester tester,
      List<int> lengths, {
      required int restS,
      double degrees = 60,
    }) async {
      final int fromMs = body.timestampMs;
      bool isOver() => find.text('Preparing your report').evaluate().isNotEmpty;
      for (final int length in lengths) {
        if (isOver()) break;
        for (final double phase in repPhase.take(9)) {
          for (int ms = 0; ms < length * 1000 / 9; ms += 60) {
            body.hold(10 + degrees * phase, 60);
          }
        }
        await tester.pump();
        for (int ms = 0; ms < restS * 1000 && !isOver(); ms += 600) {
          body.wait(10);
          await tester.pump();
        }
      }
      expect(isOver(), isTrue);
      return (body.timestampMs - fromMs) ~/ 1000;
    }

    testWidgets('a slow person can do every repetition', (tester) async {
      await open(tester);
      await startByHand(tester, body);
      final int seconds = await moveSlowly(
        tester,
        List<int>.filled(5, 34),
        restS: 6,
      );
      expect(seconds, greaterThan(185));
      expect(headline('Exercise completed'), findsOneWidget);
      expect(speaker.spoken, isNot(contains(SessionLines.endsSoon)));
      expect(speaker.spoken, isNot(contains(SessionLines.endsUnlessMoving)));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(reports.all.single.count!.completedRepetitions, 5);
    });

    testWidgets('five minutes are the most, and the end is announced', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      // Movements that are too small to count keep the exercise going.
      final int seconds = await moveSlowly(
        tester,
        List<int>.filled(64, 4),
        restS: 1,
        degrees: 10,
      );
      expect(seconds, inInclusiveRange(300, 325));
      expect(
        speaker.spoken.where((String line) => line == SessionLines.endsSoon),
        hasLength(1),
      );
      expect(speaker.spoken.last, SessionLines.ended);
      expect(headline('Session ended'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      expect(reports.all.single.count!.completedRepetitions, lessThan(5));
    });

    testWidgets('offers no more time once five minutes are nearly over', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      final controller = tester
          .widget<MotionSessionView>(find.byType(MotionSessionView))
          .controller;
      final int fromMs = body.timestampMs;
      Future<void> waitFor(bool Function() isReached) async {
        while (!isReached()) {
          expect(body.timestampMs - fromMs, lessThan(300000));
          body.wait(1);
          await tester.pump();
        }
      }

      // Small movements keep the exercise going, and then the person is still.
      while (body.timestampMs - fromMs < 255000) {
        for (final double phase in repPhase.take(9)) {
          for (int ms = 0; ms < 450; ms += 60) {
            body.hold(10 + 10 * phase, 60);
          }
        }
        body.wait(10);
        await tester.pump();
      }
      await waitFor(() => controller.isNearTimeLimit);
      expect(controller.isAtLongestEnd, isFalse);
      expect(speaker.spoken.last, SessionLines.endsUnlessMoving);
      await waitFor(() => controller.isAtLongestEnd);
      expect(headline('This exercise will end soon'), findsOneWidget);
      expect(speaker.spoken.last, SessionLines.endsSoon);
    });

    testWidgets('announces the end again when a rest had announced it', (
      tester,
    ) async {
      await open(tester);
      await startByHand(tester, body);
      int said(String notice) =>
          speaker.spoken.where((String line) => line == notice).length;
      // A long rest nearly ends the exercise, and then the person moves on.
      while (said(SessionLines.endsUnlessMoving) == 0) {
        body.wait(10);
        await tester.pump();
      }
      await moveSlowly(tester, List<int>.filled(32, 4), restS: 1, degrees: 10);
      expect(said(SessionLines.endsUnlessMoving), greaterThanOrEqualTo(1));
      expect(said(SessionLines.endsSoon), 1);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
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

    testWidgets('the count is large on every phone and at every text size', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final (Size size, double least) in const <(Size, double)>[
        (Size(320, 568), 80),
        (Size(402, 874), 110),
        (Size(874, 402), 110),
      ]) {
        for (final double scale in const <double>[1, 3.1]) {
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          await open(tester);
          await startByHand(tester, body);
          expect(
            tester.getRect(find.text('0')).height,
            greaterThan(least),
            reason: '$size at $scale',
          );
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
        }
      }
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

  group('the advice when to stop', () {
    setUpAll(loadAppFont);

    const List<(Size, double)> pages = <(Size, double)>[
      (Size(320, 568), 1),
      (Size(320, 568), 3.1),
      (Size(360, 640), 1),
      (Size(402, 874), 1),
      (Size(402, 874), 3.1),
      (Size(568, 320), 1),
      (Size(874, 402), 3.1),
      (Size(820, 1180), 2),
    ];

    Future<void> openOn(
      WidgetTester tester,
      (Size, double) page, {
      FakeCaptureDriver? camera,
      MotionCoachPreferences? preferences,
    }) async {
      final (Size size, double scale) = page;
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: session(camera: camera, preferences: preferences),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('is there while the camera starts', (tester) async {
      for (final (Size, double) page in pages) {
        final Completer<void> gate = Completer<void>();
        await openOn(
          tester,
          page,
          camera: FakeCaptureDriver()..initializeGate = gate,
        );
        expect(headline('Starting the camera'), findsOneWidget);
        expectWhole(tester, motionStopAdvice, reason: '$page');
        await tester.pump(const Duration(seconds: 6));
        expect(find.textContaining('This can take a few seconds'), findsOne);
        expectWhole(tester, motionStopAdvice, reason: '$page, slow camera');
        expect(tester.takeException(), isNull);
        gate.complete();
        await tester.pump();
      }
    });

    testWidgets('is there before the first movement', (tester) async {
      final MotionCoachPreferences automatic = MotionCoachPreferences();
      await automatic.setStartsAutomatically(true);
      for (final (Size, double) page in pages) {
        for (final bool isAutomatic in const <bool>[false, true]) {
          await openOn(
            tester,
            page,
            preferences: isAutomatic ? automatic : null,
          );
          body.settle();
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          expectWhole(
            tester,
            motionStopAdvice,
            reason: '$page, automatic start: $isAutomatic',
          );
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('does not come again after a pause', (tester) async {
      await openOn(tester, (const Size(402, 874), 1));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.tap(find.text('Resume session'));
      await tester.pump();
      body.settle();
      await tester.pump();
      expect(find.text("You're in position"), findsOneWidget);
      expect(find.textContaining(motionStopAdvice), findsNothing);
      expect(find.textContaining('You can also tap Continue.'), findsOneWidget);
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
}

/// A well-framed sample of someone standing [offset] picture widths aside.
MotionPoseSample _shifted(int timestampMs, double offset) =>
    shiftSample(armRaiseSample(10, timestampMs), offset);
