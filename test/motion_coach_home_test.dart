import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_clip_track.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = MotionReferenceLibrary();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(402, 874),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(library.loadGuidePoses);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: page,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  group('reference pictures', () {
    test('every exercise has a guide pose', () async {
      final poses = await library.loadGuidePoses();
      for (final exercise in motionExerciseCatalog) {
        expect(poses[exercise.exerciseId], hasLength(33));
      }
    });

    test('every clip has a track that keeps the person in the frame', () async {
      var clips = 0;
      for (final exercise in motionExerciseCatalog) {
        final track = await library.loadClipTrack(exercise);
        expect(track == null, exercise.demoVideoAsset == null);
        if (track == null) continue;
        clips++;
        expect(track.exerciseId, exercise.exerciseId);
        final joints = track.at(const Duration(seconds: 2));
        for (final joint in const [11, 12, 23, 24]) {
          expect(joints[joint]!.dx, inInclusiveRange(0.0, 1.0));
          expect(joints[joint]!.dy, inInclusiveRange(0.0, 1.0));
        }
      }
      expect(clips, 8);
    });

    test('a track blends between frames and stops at the last one', () {
      final track = MotionClipTrack.fromJson(<String, Object?>{
        'schema_version': 'clip-track.v1',
        'exercise_id': 'x',
        'width': 640,
        'height': 480,
        'frame_interval_ms': 100,
        'joints': <int>[11],
        'points': <int>[0, 0, 10000, 5000],
      });
      expect(
        track.at(const Duration(milliseconds: 50))[11],
        const Offset(0.5, 0.25),
      );
      expect(track.at(const Duration(minutes: 1))[11], const Offset(1, 0.5));
    });
  });

  testWidgets('the home leads with one seated exercise and its button', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(
      tester,
      MotionCoachHomeScreen(library: library, history: MotionSessionHistory()),
    );
    expect(find.text('Suggested exercise'), findsOneWidget);
    expect(find.text('Start exercise'), findsOneWidget);
    expect(find.text('3–5 repetitions · Seated'), findsOneWidget);
    expect(find.text('Movement progress'), findsNothing);
    expect(find.text('Arm raise'), findsWidgets);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('separates routines, exercises, analysis, and the tutorial', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final MotionSessionHistory history = MotionSessionHistory();
    Future<void> show() => pump(
      tester,
      MotionCoachHomeScreen(library: library, history: history),
      size: const Size(402, 3200),
    );
    await show();
    expect(find.text('Exercises and routines'), findsOneWidget);
    expect(find.text('Seated foundation'), findsNothing);
    await tester.tap(find.text('Routines'));
    await tester.pump();
    expect(find.text('Seated foundation'), findsOneWidget);
    expect(find.textContaining('no recording'), findsOneWidget);
    expect(find.text('Toe lifts'), findsNothing);
    expect(find.text('Analyze a video'), findsOneWidget);
    // One way into the tutorial before the first session and after it.
    expect(find.text('How it works'), findsOneWidget);
    expect(find.text('View the tutorial'), findsOneWidget);

    await history.add(
      MotionSessionRecord.fromMotionCheck(
        exerciseId: seatedArmRaiseExercise.exerciseId,
        exerciseTitle: 'Arm raise',
        completedAt: DateTime.now(),
        assessed: true,
        coverage: 1,
        targetRepetitions: 3,
        engineVersion: '0.4.0',
        repetitions: const <MotionSessionRep>[],
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await show();
    expect(find.text('Movement progress'), findsOneWidget);
    expect(find.text('How it works'), findsNothing);
    expect(find.text('View the tutorial'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the standing tab shows standing exercises only', (tester) async {
    await pump(
      tester,
      MotionCoachHomeScreen(library: library, history: MotionSessionHistory()),
      size: const Size(402, 3200),
    );
    expect(find.text('Toe lifts'), findsOneWidget);
    expect(find.text('Leg curl'), findsNothing);
    await tester.tap(find.text('Standing'));
    await tester.pump();
    expect(find.text('Toe lifts'), findsNothing);
    expect(find.text('Leg curl'), findsOneWidget);
  });

  testWidgets('a standing exercise adds safety advice', (tester) async {
    await pump(
      tester,
      MotionExercisePage(
        exercise: standingHipFlexionExercise,
        library: library,
        history: MotionSessionHistory(),
      ),
    );
    expect(find.textContaining('something stable'), findsOneWidget);
    expect(find.textContaining('You need a stable chair'), findsOneWidget);
    expect(find.text('Without the camera'), findsOneWidget);
  });

  for (final (label, size, scale) in <(String, Size, double)>[
    ('a small phone', const Size(320, 568), 1),
    ('the largest text', const Size(402, 874), 3.1),
    ('an iPad', const Size(1032, 1376), 1),
  ]) {
    testWidgets('both pages lay out on $label', (tester) async {
      await pump(
        tester,
        MotionCoachHomeScreen(
          library: library,
          history: MotionSessionHistory(),
        ),
        size: size,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 12; i++) {
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -500),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      await pump(
        tester,
        MotionExercisePage(
          exercise: supportedShallowKneeBendExercise,
          library: library,
          history: MotionSessionHistory(),
        ),
        size: size,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
