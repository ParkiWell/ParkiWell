import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_instructions.dart'
    show motionStopAdvice;
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_message.dart';
import 'package:parkiwell/motion_coach/motion_session_outline.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/motion_coach/motion_session_stage.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_instructor.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_screen.dart';
import 'package:parkiwell/motion_coach/motion_voice_lines.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_session_fakes.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();
  late FakeCaptureDriver driver;
  late FakeCueSpeaker speaker;
  late ArmRaises body;

  /// What the tutorial returned, or nothing while it is open.
  late List<bool?> answers;

  setUpAll(() async {
    await loadAppFont();
    await library.templateFor(seatedArmRaiseExercise.exerciseId);
    await library.templateFor(sitToStandExercise.exerciseId);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LegalAcceptance.shared.load();
    await LegalAcceptance.shared.give(LegalConsent.motionCoach);
    driver = FakeCaptureDriver();
    speaker = FakeCueSpeaker();
    body = ArmRaises(driver);
    answers = <bool?>[];
  });

  Future<void> run(WidgetTester tester, int milliseconds) async {
    for (int passed = 0; passed < milliseconds; passed += 100) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    bool still = false,
    double textScale = 1,
    Size size = const Size(402, 874),
    bool leadsToExercise = false,
    MotionExerciseDefinition? positionFor,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final TutorialInstructor instructor = (await tester.runAsync(
      TutorialInstructor.load,
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async => answers.add(
              await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => MotionTutorialScreen(
                    instructor: instructor,
                    library: library,
                    leadsToExercise: leadsToExercise,
                    positionFor: positionFor,
                    driverFactory: () => driver,
                    cueSpeaker: speaker,
                    preferences: MotionCoachPreferences(),
                  ),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await run(tester, 700);
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await run(tester, 300);
  }

  Finder headline(String text) => find.descendant(
    of: find.byType(MotionHeadline),
    matching: find.text(text),
  );

  Future<void> getInPosition(WidgetTester tester) async {
    body.settle();
    await run(tester, 200);
    expect(headline("You're in position"), findsOneWidget);
  }

  Future<void> raiseHand(WidgetTester tester) async {
    body.raiseHand();
    await run(tester, 200);
  }

  testWidgets('doing every step leads to the end, one sign at a time', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    expect(find.text('Step 1 of 4'), findsOneWidget);
    await getInPosition(tester);

    // Nothing goes on by itself, and the way on is as large as the result.
    for (int second = 0; second < 90; second += 1) {
      body.wait(4);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(headline('Raise one hand to continue'), findsOneWidget);

    // This hand is already the sign that the second step is about.
    await raiseHand(tester);
    expect(find.text('Step 2 of 4'), findsOneWidget);
    expect(find.byType(MotionCountdownNumber), findsOneWidget);
    expect(find.text("Good. You're ready to start."), findsOneWidget);
    await run(tester, 5000);

    expect(find.text('Step 3 of 4'), findsOneWidget);
    expect(headline('Raise your arms'), findsOneWidget);
    body
      ..raise()
      ..wait(12);
    await run(tester, 200);
    expect(headline("That's one repetition"), findsOneWidget);
    expect(find.bySemanticsLabel('1 of 1 repetition'), findsOneWidget);
    for (int second = 0; second < 90; second += 1) {
      body.wait(4);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.text('Step 3 of 4'), findsOneWidget);

    await raiseHand(tester);
    expect(find.text('Step 4 of 4'), findsOneWidget);
    expect(headline('Tap Pause whenever you need a break'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause session'));
    await run(tester, 300);
    expect(find.text('Session paused'), findsOneWidget);
    await press(tester, 'Resume session');

    expect(find.text("You're ready to exercise"), findsOneWidget);
    expect(driver.disposeCalls, 1);
    expect(driver.startCalls, 0, reason: 'nothing is recorded');
    expect(coachVoiceLines(), containsAll(speaker.spoken.toSet()));
    await press(tester, 'Done');
    await run(tester, 600);
    expect(answers, <bool?>[true]);
  });

  testWidgets('Continue leads through every step without a movement', (
    tester,
  ) async {
    await open(tester, leadsToExercise: true);
    await press(tester, 'Try it with the camera');
    for (int step = 1; step <= 4; step += 1) {
      expect(find.text('Step $step of 4'), findsOneWidget);
      await press(tester, 'Continue');
      // The second step shows the countdown that a sign starts.
      if (step == 2) await run(tester, 5000);
    }
    expect(find.text("You're ready to exercise"), findsOneWidget);
    await press(tester, 'Start the exercise');
    await run(tester, 600);
    expect(answers, <bool?>[true]);
  });

  testWidgets('it can be left at every step, and no exercise follows', (
    tester,
  ) async {
    for (int step = 0; step <= 4; step += 1) {
      driver = FakeCaptureDriver();
      body = ArmRaises(driver);
      await open(tester, leadsToExercise: true);
      if (step > 0) await press(tester, 'Try it with the camera');
      for (int done = 1; done < step; done += 1) {
        await press(tester, 'Continue');
        if (done == 2) await run(tester, 5000);
      }
      await tester.tap(find.byType(MotionCloseButton));
      await run(tester, 700);
      expect(find.text('Open'), findsOneWidget);
      expect(driver.isInitialized, isFalse);
    }
    expect(answers, List<bool?>.filled(5, false));
  });

  testWidgets('it works without the camera', (tester) async {
    await open(tester);
    await press(tester, 'Show me without the camera');
    expect(headline('Get into position'), findsOneWidget);
    expect(find.byType(MotionBodyOutline), findsOneWidget);
    await press(tester, 'Continue');
    expect(headline('Raise one hand to start'), findsOneWidget);
    await press(tester, 'Continue');
    await run(tester, 5000);
    expect(headline('Raise your arms'), findsOneWidget);
    await run(tester, 3000);
    expect(headline('Lower your arms'), findsOneWidget);
    await run(tester, 2600);
    expect(headline("That's one repetition"), findsOneWidget);
    await run(tester, 30000);
    expect(headline('Tap Continue for the next step'), findsOneWidget);
    expect(find.text('Step 3 of 4'), findsOneWidget);
    await press(tester, 'Continue');
    await press(tester, 'Continue');
    expect(find.text("You're ready to exercise"), findsOneWidget);
    expect(driver.isInitialized, isFalse);
    expect(coachVoiceLines(), containsAll(speaker.spoken.toSet()));
  });

  testWidgets('says what the camera misses, in a movement as well', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    body.wait(60, wellFramed: false);
    await run(tester, 200);
    expect(
      headline('Move the phone farther away to show your hips'),
      findsOneWidget,
    );
    await getInPosition(tester);
    await raiseHand(tester);
    await run(tester, 5000);
    body.wait(60, wellFramed: false);
    await run(tester, 200);
    expect(
      headline('Move the phone farther away to show your hips'),
      findsOneWidget,
    );
    body.settle();
    await run(tester, 200);
    expect(headline('Raise your arms'), findsOneWidget);
  });

  testWidgets('positioning help is one step for the exercise at hand', (
    tester,
  ) async {
    await library.templateFor(sitToStandExercise.exerciseId);
    await open(tester, positionFor: sitToStandExercise);
    expect(driver.isInitialized, isTrue, reason: 'it was just in use');
    expect(find.textContaining('Step 1'), findsNothing);
    expect(
      tester
          .widget<MotionBodyOutline>(find.byType(MotionBodyOutline))
          .exercise
          .exerciseId,
      sitToStandExercise.exerciseId,
    );
    body.settle();
    await run(tester, 200);
    expect(find.text('Good distance'), findsOneWidget);
    expect(
      tester
          .widget<MotionCapsuleButton>(
            find.widgetWithText(MotionCapsuleButton, 'Done'),
          )
          .isPrimary,
      isTrue,
    );
    await press(tester, 'Done');
    await run(tester, 600);
    expect(answers, hasLength(1));
    expect(driver.isInitialized, isFalse);
  });

  testWidgets('a screen reader leaves what the coach says to the voice', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await open(tester);
    await press(tester, 'Try it with the camera');
    await getInPosition(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel("You're in position")),
      isNot(isSemantics(isLiveRegion: true)),
    );
    handle.dispose();
  });

  testWidgets('the Back button turns the camera off before it leaves', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(driver.disposeCalls, 1);
    await run(tester, 700);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a camera that fails leads to the version without one', (
    tester,
  ) async {
    driver = FakeCaptureDriver(initializeError: StateError('no camera'));
    await open(tester);
    await press(tester, 'Try it with the camera');
    expect(find.text('Try again'), findsOneWidget);
    await press(tester, 'Show me without the camera');
    expect(find.text('Step 1 of 4'), findsOneWidget);
    expect(find.byType(TutorialInstructorView), findsWidgets);
  });

  testWidgets('leaving the app turns the camera off', (tester) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    await getInPosition(tester);
    await raiseHand(tester);
    await run(tester, 5000);
    expect(find.text('Step 3 of 4'), findsOneWidget);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await run(tester, 100);
    expect(driver.disposeCalls, 1);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await run(tester, 100);
    // Nobody is asked to move before they are in position again.
    await press(tester, 'Turn on the camera');
    expect(find.text('Step 1 of 4'), findsOneWidget);
    await getInPosition(tester);
  });

  testWidgets('a movement after a break counts for someone who stepped out', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    await getInPosition(tester);
    await raiseHand(tester);
    await run(tester, 5000);
    expect(find.text('Step 3 of 4'), findsOneWidget);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await run(tester, 100);
    await press(tester, 'Turn on the camera');
    await getInPosition(tester);
    await raiseHand(tester);
    // They leave the picture during the countdown and come back.
    body.wait(60, wellFramed: false);
    await run(tester, 5000);
    expect(find.text('Step 3 of 4'), findsOneWidget);
    body.settle();
    await run(tester, 200);
    body.raise();
    await run(tester, 200);
    expect(headline("That's one repetition"), findsOneWidget);
  });

  testWidgets('another page over the tutorial turns the camera off', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    await getInPosition(tester);
    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator),
    );
    navigator
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Account')),
          ),
        )
        .ignore();
    await run(tester, 1000);
    expect(driver.disposeCalls, 1);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await run(tester, 100);
    navigator.pop();
    await run(tester, 1000);
    expect(driver.isInitialized, isFalse);
    expect(find.text('Turn on the camera'), findsOneWidget);
  });

  testWidgets('the camera turns off when nobody comes into view', (
    tester,
  ) async {
    await open(tester);
    await press(tester, 'Try it with the camera');
    await tester.pump(const Duration(seconds: 110));
    expect(driver.disposeCalls, 0);
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(driver.disposeCalls, 1);
    await press(tester, 'Turn on the camera');
    await getInPosition(tester);
    // The camera stays on for someone in view.
    for (int second = 0; second < 130; second += 1) {
      body.wait(4);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(driver.disposeCalls, 1);
  });

  testWidgets('it fits large text, a small phone, and reduced motion', (
    tester,
  ) async {
    for (final (double scale, Size size) in const <(double, Size)>[
      (3.1, Size(402, 874)),
      (2, Size(320, 568)),
      (1, Size(874, 402)),
    ]) {
      for (final String way in const <String>[
        'Try it with the camera',
        'Show me without the camera',
      ]) {
        driver = FakeCaptureDriver();
        body = ArmRaises(driver);
        await open(tester, textScale: scale, size: size, still: true);
        await tester.ensureVisible(find.text(way));
        await run(tester, 300);
        await press(tester, way);
        for (int step = 1; step <= 4; step += 1) {
          final String reason = '$way at $size, step $step';
          expect(find.text('Continue').hitTestable(), findsOne, reason: reason);
          expect(tester.takeException(), isNull, reason: reason);
          await press(tester, 'Continue');
          if (step == 2) await run(tester, 5000);
        }
        expect(find.text('Done').hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await run(tester, 6000);
      }
    }
  });

  testWidgets('says when to stop before the arm raise', (tester) async {
    for (final (double scale, Size size) in const <(double, Size)>[
      (1, Size(320, 568)),
      (3.1, Size(320, 568)),
      (3.1, Size(402, 874)),
      (1, Size(568, 320)),
    ]) {
      for (final String way in const <String>[
        'Try it with the camera',
        'Show me without the camera',
      ]) {
        driver = FakeCaptureDriver();
        body = ArmRaises(driver);
        await open(tester, textScale: scale, size: size, still: true);
        // The first page can be longer than the screen.
        expect(find.textContaining(motionStopAdvice), findsOneWidget);
        await tester.ensureVisible(find.text(way));
        await run(tester, 300);
        await press(tester, way);
        await press(tester, 'Continue');
        await press(tester, 'Continue');
        expect(headline('Get ready'), findsOneWidget);
        expectWhole(tester, motionStopAdvice, reason: '$way at $size, $scale');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await run(tester, 6000);
      }
    }
  });

  test('the stills of the instructor are in order', () async {
    final Map<String, Object?> document =
        jsonDecode(
              await rootBundle.loadString(
                'assets/motion/tutorial/arm_raise.json',
              ),
            )
            as Map<String, Object?>;
    final List<num> heights = (document['heights']! as List<Object?>)
        .cast<num>();
    expect(heights.first, 0);
    expect(heights.last, 1);
    for (int index = 1; index < heights.length; index += 1) {
      expect(heights[index], greaterThan(heights[index - 1]));
    }
  });
}
