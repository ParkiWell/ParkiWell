import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_tutorial_launcher.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();

  setUpAll(() async {
    await library.templateFor('seated_bilateral_lateral_arm_raise');
    await library.loadGuidePoses();
    await library.loadDemonstration('seated_bilateral_lateral_arm_raise');
  });
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // A cached asset belongs to the clock of the test that loaded it.
    rootBundle.clear();
  });

  /// The picture of the instructor is decoded outside the test's clock.
  Future<void> arrive(WidgetTester tester) async {
    for (int i = 0; i < 20; i += 1) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> practice(WidgetTester tester) async {
    await tester.tap(find.text('Practice without the camera'));
    await tester.pump();
  }

  Future<void> open(WidgetTester tester, {bool still = false}) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFirstMotionTutorial(context, library),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await arrive(tester);
  }

  Future<void> run(WidgetTester tester, int milliseconds) async {
    for (int passed = 0; passed < milliseconds; passed += 40) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('a finger completes the first two lessons', (tester) async {
    await open(tester);
    await practice(tester);
    expect(find.text('Fit the instructor inside the outline'), findsOneWidget);
    expect(find.text('Next'), findsNothing);

    await tester.dragFrom(const Offset(200, 200), const Offset(0, 330));
    await tester.pump();
    expect(find.text("You're in view."), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();

    await tester.dragFrom(const Offset(200, 260), const Offset(0, -200));
    await run(tester, 1600);
    expect(find.text('1 repetition counted'), findsOneWidget);
  });

  testWidgets('buttons complete every lesson without a drag', (tester) async {
    await open(tester);
    await practice(tester);
    expect(find.text('Step 1 of 4'), findsOneWidget);
    for (int step = 0; step < 3; step += 1) {
      await tester.tap(find.text('Move back'));
      await run(tester, 700);
    }
    await tester.tap(find.text('Next'));
    await tester.pump();

    Future<void> raiseAndLower() async {
      await tester.tap(find.text('Raise arms'));
      await run(tester, 2700);
      await tester.tap(find.text('Lower arms'));
      await run(tester, 2700);
    }

    await raiseAndLower();
    expect(find.text('1 repetition counted'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();

    await raiseAndLower();
    expect(find.text("Your pace is close to the guide's"), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();

    await run(tester, 3400);
    await tester.tap(find.text('Raise arms'));
    await run(tester, 2700);
    expect(find.text('Range of motion increased'), findsOneWidget);
    expect(find.text('Start exercise'), findsOneWidget);
    expect(find.textContaining('the pause button'), findsOneWidget);
  });

  testWidgets('each lesson can be watched, and a small movement is explained', (
    tester,
  ) async {
    await open(tester);
    await practice(tester);
    for (int lesson = 0; lesson < 3; lesson += 1) {
      await tester.tap(find.text('Show me'));
      await run(tester, 9000);
      await tester.tap(find.text('Next'));
      await tester.pump();
    }
    await run(tester, 3400);
    expect(find.text('Raise your arms a little higher'), findsOneWidget);
    expect(find.byType(MotionPoseCompare), findsOneWidget);

    await tester.tap(find.text('Show me'));
    await run(tester, 4500);
    expect(find.byType(MotionPoseCompare), findsNothing);
    expect(find.text('Range of motion increased'), findsOneWidget);
    await tester.tap(find.text('Start exercise'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('the comparison steps aside while a finger raises the arms', (
    tester,
  ) async {
    await open(tester);
    await practice(tester);
    for (int lesson = 0; lesson < 3; lesson += 1) {
      await tester.tap(find.text('Show me'));
      await run(tester, 9000);
      await tester.tap(find.text('Next'));
      await tester.pump();
    }
    await run(tester, 3400);
    expect(find.byType(MotionPoseCompare), findsOneWidget);

    final TestGesture finger = await tester.startGesture(
      const Offset(200, 400),
    );
    for (int step = 0; step < 8; step += 1) {
      await finger.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(MotionPoseCompare), findsNothing);

    // Halfway is too low, so the comparison returns with the arms down.
    await finger.up();
    await run(tester, 1800);
    expect(find.byType(MotionPoseCompare), findsOneWidget);
  });

  testWidgets('a screen reader hears how high the arms are', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await open(tester);
    await practice(tester);
    await tester.tap(find.text('Show me'));
    await run(tester, 2200);
    await tester.tap(find.text('Next'));
    await run(tester, 600);
    String height() =>
        tester.getSemantics(find.bySemanticsLabel('Height of the arms')).value;
    expect(height(), '0 percent');
    final slider = find.semantics.byLabel('Height of the arms');
    for (final String expected in <String>['25 percent', '50 percent']) {
      tester.semantics.increase(slider);
      await run(tester, 600);
      expect(height(), expected);
    }
    handle.dispose();
  });

  testWidgets('it is offered once, and Skip counts', (tester) async {
    await open(tester);
    await tester.tap(find.text('Skip tutorial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await arrive(tester);
    expect(find.text('Skip tutorial'), findsNothing);
  });

  testWidgets('it works with a screen reader and reduced motion', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await open(tester, still: true);
    await practice(tester);
    final slider = find.semantics.byLabel('Distance from the camera');
    for (int i = 0; i < 4; i += 1) {
      tester.semantics.increase(slider);
      await tester.pump();
    }
    expect(find.text("You're in view."), findsOneWidget);
    // The haptic pattern of a finished lesson runs for a moment.
    await tester.pump(const Duration(seconds: 1));
    handle.dispose();
  });
}
