import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_coach_practice.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();

  setUpAll(() async {
    await library.loadGuidePoses();
    await library.loadDemonstration('seated_bilateral_lateral_arm_raise');
  });
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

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
            onPressed: () => showFirstMotionPractice(context, library),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> run(WidgetTester tester, int milliseconds) async {
    for (int passed = 0; passed < milliseconds; passed += 40) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('a finger completes the first two lessons', (tester) async {
    await open(tester);
    expect(find.text('Fit the figure inside the outline'), findsOneWidget);
    expect(find.text('Next'), findsNothing);

    await tester.dragFrom(const Offset(200, 200), const Offset(0, 330));
    await tester.pump();
    expect(find.text('Good. Stay right there'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();

    await tester.dragFrom(const Offset(200, 260), const Offset(0, -200));
    await run(tester, 1600);
    expect(find.text('1 repetition counted'), findsOneWidget);
  });

  testWidgets('buttons complete every lesson without a drag', (tester) async {
    await open(tester);
    expect(find.text('Step 1 of 4'), findsOneWidget);
    for (int step = 0; step < 3; step += 1) {
      await tester.tap(find.text('Move figure back'));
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
    expect(find.text("Close to the guide's pace"), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();

    await run(tester, 3400);
    await tester.tap(find.text('Raise arms'));
    await run(tester, 2700);
    expect(find.text('Range of motion increased'), findsOneWidget);
    expect(find.text('Open the camera'), findsOneWidget);
  });

  testWidgets('each lesson can be watched, and a small movement is explained', (
    tester,
  ) async {
    await open(tester);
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
    await tester.tap(find.text('Open the camera'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('it is offered once, and Skip counts', (tester) async {
    await open(tester);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('it works with a screen reader and reduced motion', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await open(tester, still: true);
    final slider = find.semantics.byLabel('Distance from the camera');
    for (int i = 0; i < 4; i += 1) {
      tester.semantics.increase(slider);
      await tester.pump();
    }
    expect(find.text('Good. Stay right there'), findsOneWidget);
    // The haptic pattern of a finished lesson runs for a moment.
    await tester.pump(const Duration(seconds: 1));
    handle.dispose();
  });
}
