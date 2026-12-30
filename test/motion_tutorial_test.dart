import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_practice.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_stage.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_instructor.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_screen.dart';
import 'package:parkiwell/motion_coach/motion_voice_lines.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_session_fakes.dart';

const String _arms = 'seated_bilateral_lateral_arm_raise';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();
  late MotionDemonstrationLoop loop;
  late FakeCaptureDriver driver;
  late FakeCueSpeaker speaker;
  late ArmRaises body;

  setUpAll(() async {
    await library.templateFor(_arms);
    await library.loadGuidePoses();
    loop = await library.loadDemonstration(_arms);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LegalAcceptance.shared.load();
    await LegalAcceptance.shared.give(LegalConsent.motionCoach);
    driver = FakeCaptureDriver();
    speaker = FakeCueSpeaker();
    body = ArmRaises(driver);
  });

  Future<void> run(WidgetTester tester, int milliseconds) async {
    for (int passed = 0; passed < milliseconds; passed += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    bool still = false,
    double textScale = 1,
    Size size = const Size(402, 874),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final TutorialInstructor instructor = (await tester.runAsync(
      TutorialInstructor.load,
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MotionTutorialScreen(
                  instructor: instructor,
                  library: library,
                  loop: loop,
                  driverFactory: () => driver,
                  cueSpeaker: speaker,
                  preferences: MotionCoachPreferences(),
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await run(tester, 600);
  }

  Future<void> start(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Start with the camera'));
    await tester.pump();
    await tester.tap(find.text('Start with the camera'));
    await run(tester, 300);
  }

  /// Gets into view, sees the result, and watches the first demonstration.
  Future<void> getInPlace(WidgetTester tester) async {
    body.wait(60);
    await run(tester, 100);
    expect(find.text("You're in view"), findsOneWidget);
    await run(tester, 2400);
    expect(find.text('Watch the instructor'), findsOneWidget);
    await run(tester, 5600);
    expect(find.text('Raise both arms, then lower them'), findsOneWidget);
  }

  /// One movement and the rest after it, which ends it for the engine.
  Future<void> raise(WidgetTester tester, {double size = 60}) async {
    body
      ..raise(size: size)
      ..wait(12);
    await run(tester, 100);
  }

  testWidgets('doing every movement completes the tutorial without a tap', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    expect(find.text('Step 1 of 4'), findsOneWidget);
    await getInPlace(tester);

    await raise(tester);
    expect(find.text('1 repetition counted'), findsOneWidget);
    await run(tester, 2400);
    expect(find.text('Next, move with the instructor'), findsOneWidget);
    await run(tester, 5600);

    await raise(tester);
    expect(find.bySemanticsLabel('1 of 2 repetitions'), findsOneWidget);
    await raise(tester);
    expect(find.text('2 repetitions counted'), findsOneWidget);
    await run(tester, 2400);
    expect(find.text('See how a suggestion works'), findsOneWidget);
    await run(tester, 5600);

    await raise(tester, size: 32);
    expect(find.text('Raise your arms a little higher'), findsOneWidget);
    expect(find.byType(MotionPoseCompare), findsOneWidget);
    await raise(tester);
    expect(find.text('Your range of motion increased'), findsOneWidget);
    await run(tester, 600);
    expect(find.byType(MotionPoseCompare), findsNothing);
    await run(tester, 1800);

    expect(find.text('Tutorial complete'), findsOneWidget);
    expect(driver.disposeCalls, 1);
    expect(driver.startCalls, 0, reason: 'nothing is recorded');
    expect(coachVoiceLines(), containsAll(speaker.spoken));
    await run(tester, 8200);
    await tester.tap(find.text('Done'));
    await run(tester, 600);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a movement that does not fit the step says what to change', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    await getInPlace(tester);

    await raise(tester, size: 20);
    await run(tester, 1400);
    expect(find.text('Raise your arms a little higher'), findsOneWidget);
    expect(find.text('Only if comfortable.'), findsOneWidget);
    await raise(tester);
    await run(tester, 2400);

    await tester.tap(find.text('Skip step'));
    await run(tester, 5600);
    expect(find.text('Raise your arms only halfway'), findsOneWidget);
    await raise(tester, size: 95);
    expect(
      speaker.spoken.last,
      'That was a full movement. Try raising your arms only halfway.',
    );
    expect(coachVoiceLines(), containsAll(speaker.spoken));
    await run(tester, 400);
  });

  testWidgets('leaving the view asks to come back', (tester) async {
    await open(tester);
    await start(tester);
    await getInPlace(tester);
    body.wait(30, wellFramed: false);
    await run(tester, 100);
    expect(find.text('Raise both arms, then lower them'), findsNothing);
    body.wait(60);
    await run(tester, 100);
    expect(find.text('Raise both arms, then lower them'), findsOneWidget);
  });

  testWidgets('every step can be skipped', (tester) async {
    await open(tester);
    await start(tester);
    for (int step = 0; step < 4; step += 1) {
      expect(find.text('Step ${step + 1} of 4'), findsOneWidget);
      await tester.tap(find.text('Skip step'));
      await run(tester, 100);
    }
    expect(find.textContaining('tap the pause button'), findsOneWidget);
    expect(driver.disposeCalls, 1);
    await run(tester, 8800);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('it can start at any topic, with or without the camera', (
    tester,
  ) async {
    Future<void> choose(String topic) async {
      await tester.tap(find.text('Choose a topic'));
      await run(tester, 800);
      await tester.tap(find.text(topic));
      await run(tester, 600);
      expect(find.text(topic), findsOneWidget);
    }

    await open(tester);
    await choose('Keep pace with the guide');
    await start(tester);
    expect(find.text('Step 3 of 4'), findsOneWidget);
    expect(find.text('Next, move with the instructor'), findsOneWidget);
    await tester.tap(find.byType(MotionCloseButton));
    await run(tester, 600);

    await open(tester);
    await choose('Use a suggestion');
    await tester.tap(find.text('Practice without the camera'));
    await run(tester, 3600);
    expect(find.text('Step 4 of 4'), findsOneWidget);
    expect(find.text('Raise your arms a little higher'), findsOneWidget);
  });

  testWidgets('a screen reader leaves what the coach says to the voice', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await open(tester);
    await start(tester);
    body.wait(60);
    await run(tester, 100);
    expect(
      tester.getSemantics(find.bySemanticsLabel("You're in view")),
      isNot(isSemantics(isLiveRegion: true)),
    );
    handle.dispose();
    await run(tester, 2400);
  });

  testWidgets('the Back button turns the camera off before it leaves', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(driver.disposeCalls, 1);
    await run(tester, 600);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a camera that fails leads to the version without one', (
    tester,
  ) async {
    driver = FakeCaptureDriver(initializeError: StateError('no camera'));
    await open(tester);
    await start(tester);
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Practice without the camera'));
    await run(tester, 300);
    expect(find.byType(MotionCoachPractice), findsOneWidget);
    expect(find.byType(TutorialInstructorView), findsOneWidget);
  });

  testWidgets('leaving the app turns the camera off, and the step resumes', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    await getInPlace(tester);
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
    await tester.tap(find.text('Open the camera'));
    await run(tester, 300);
    expect(find.text('Step 2 of 4'), findsOneWidget);
    await run(tester, 5600);
    body.wait(60);
    await raise(tester);
    expect(find.text('1 repetition counted'), findsOneWidget);
    await run(tester, 2400);
  });

  testWidgets('the camera turns off when nobody comes into view', (
    tester,
  ) async {
    await open(tester);
    await start(tester);
    await tester.pump(const Duration(seconds: 110));
    expect(driver.disposeCalls, 0);
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(driver.disposeCalls, 1);
    await tester.tap(find.text('Open the camera'));
    await run(tester, 300);
    await getInPlace(tester);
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
    for (final (double scale, Size size) in <(double, Size)>[
      (3.1, const Size(402, 874)),
      (2, const Size(320, 568)),
    ]) {
      driver = FakeCaptureDriver();
      body = ArmRaises(driver);
      await open(tester, textScale: scale, size: size, still: true);
      await start(tester);
      body.wait(60);
      await run(tester, 2600);
      await run(tester, 3400);
      await raise(tester);
      expect(find.text('1 repetition counted'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await run(tester, 6000);
    }
  });

  test('the instructor stills cover the whole movement in order', () async {
    final TutorialInstructor instructor = await TutorialInstructor.load();
    addTearDown(instructor.dispose);
    const Rect box = Rect.fromLTWH(0, 0, 504, 432);
    double wrist = double.infinity;
    for (double lift = 0; lift <= 1; lift += 0.05) {
      final Map<int, Offset> joints = instructor.joints(box, lift);
      expect(joints[15]!.dy, lessThanOrEqualTo(wrist + 1));
      wrist = joints[15]!.dy;
      expect(box.contains(joints[15]!) && box.contains(joints[16]!), isTrue);
    }
  });
}
