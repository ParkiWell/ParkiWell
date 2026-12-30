import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_clip_track.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_reference_view.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/practice_week.dart' show motionVideoId;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_report_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = MotionReferenceLibrary();

  // The store saves outside of the clock of a widget test, so it is created
  // outside of all of them.
  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    Singleton();
  });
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

    test('a clip shows the whole head at every width of the page', () async {
      for (final exercise in motionExerciseCatalog) {
        final track = await library.loadClipTrack(exercise);
        if (track == null) continue;
        for (final double width in const [280, 362, 402, 720]) {
          for (final double height in const [150, 200, 245]) {
            final box = Size(width, height);
            final placed = placeClip(
              box,
              track.aspectRatio,
              track,
              active: exercise.activeLandmarks,
            );
            expect(
              placed.width / placed.height,
              closeTo(track.aspectRatio, 1e-6),
            );
            // The clip covers the box on every side.
            expect(placed.contains(Offset.zero), isTrue);
            expect(placed.right, greaterThanOrEqualTo(width - 1e-6));
            expect(placed.bottom, greaterThanOrEqualTo(height - 1e-6));
            expect(
              placed.top + track.headTop * placed.height,
              greaterThanOrEqualTo(-1e-6),
              reason: '${exercise.exerciseId} at $box',
            );
          }
        }
      }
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
    expect(find.text('3 to 5 repetitions · Seated'), findsOneWidget);
    expect(find.text('Motion Coach results'), findsNothing);
    expect(find.text('Arm raises'), findsWidgets);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('separates routines, exercises, analysis, and the tutorial', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final MotionSessionHistory history = MotionSessionHistory();
    await pump(
      tester,
      MotionCoachHomeScreen(library: library, history: history),
      size: const Size(402, 3200),
    );
    expect(find.text('Seated foundation'), findsNothing);
    await tester.tap(find.text('Routines'));
    await tester.pump();
    expect(find.text('Seated foundation'), findsOneWidget);
    expect(find.textContaining('Routines are not recorded.'), findsOneWidget);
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
        repetitions: repetitionsOf(3),
      ),
    );
    // A finished exercise is also a practice record.
    final singleton = Singleton()..recoverySessions.clear();
    addTearDown(singleton.recoverySessions.clear);
    singleton
      ..recoverySessions.add({
        'id': 'done',
        'type': Singleton.recoveryTypePhysical,
        'video_id': motionVideoId('check:${seatedArmRaiseExercise.exerciseId}'),
        'title': 'Motion coach: ${seatedArmRaiseExercise.shortTitle}',
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      })
      ..setPage(AppTab.practice);
    // The open page follows both without being opened again.
    await tester.pump();
    expect(find.text('Motion Coach results'), findsOneWidget);
    expect(find.text('1 session · Last session: Today'), findsOneWidget);
    // The exercise that was just done is no longer the suggested one.
    expect(find.text('4 to 8 repetitions · Seated'), findsOneWidget);
    expect(find.text('How it works'), findsNothing);
    expect(find.text('View the tutorial'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('groups exercises by position and body area', (tester) async {
    await pump(
      tester,
      MotionCoachHomeScreen(library: library, history: MotionSessionHistory()),
      size: const Size(402, 3200),
    );
    double top(String text) => tester.getTopLeft(find.text(text).last).dy;
    expect(top('Arms'), lessThan(top('Chest presses')));
    expect(top('Chest presses'), lessThan(top('Upper body')));
    expect(top('Upper body'), lessThan(top('Side leans')));
    expect(top('Side leans'), lessThan(top('Legs')));
    expect(top('Legs'), lessThan(top('Marching')));
    expect(top('Marching'), lessThan(top('Feet')));
    expect(top('Feet'), lessThan(top('Toe lifts')));
    expect(find.text('Leg curls'), findsNothing);
    // One row says how much there is to do, what it takes, and what the
    // camera can do.
    expect(
      find.text('3\u00A0to\u00A05\u00A0repetitions · Chair'),
      findsNWidgets(3),
    );
    expect(find.text('Counts and compares'), findsNWidgets(3));
    expect(find.text('Without the camera'), findsNothing);

    await tester.tap(find.text('Standing'));
    await tester.pump();
    expect(find.text('Toe lifts'), findsNothing);
    expect(find.text('Arms'), findsNothing);
    expect(find.text('Leg curls'), findsOneWidget);
    expect(find.text('Side leg raises'), findsOneWidget);
    expect(find.text('Without the camera'), findsNWidgets(2));
  });

  testWidgets('an exercise leads with the camera and offers a way without it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(
      tester,
      MotionExercisePage(
        exercise: standingHipFlexionExercise,
        library: library,
        history: MotionSessionHistory(),
      ),
      size: const Size(402, 1400),
    );
    expect(find.textContaining('something stable'), findsOneWidget);
    expect(find.textContaining('You need a stable chair'), findsOneWidget);
    expect(
      find.text('The camera needs to see you from head to knees.'),
      findsOneWidget,
    );
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Knee raises'), lessThan(top('Set up')));
    expect(top('Set up'), lessThan(top('What Motion Coach measures')));
    expect(top('Start exercise'), lessThan(top('Do it without the camera')));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('an exercise the camera cannot measure starts without it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(
      tester,
      MotionExercisePage(
        exercise: motionExerciseById('standing_side_leg_raise'),
        library: library,
        history: MotionSessionHistory(),
      ),
      size: const Size(402, 1400),
    );
    expect(find.text('Start exercise'), findsNothing);
    expect(find.text('Analyze a video'), findsNothing);
    expect(find.text('What Motion Coach measures'), findsNothing);
    expect(
      find.textContaining('The camera cannot measure this exercise.'),
      findsOneWidget,
    );
    expect(find.text('Do it without the camera'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('an exercise without the camera is added once, with an undo', (
    tester,
  ) async {
    final singleton = Singleton()..recoverySessions.clear();
    final history = MotionSessionHistory();
    await pump(
      tester,
      MotionExercisePage(
        exercise: seatedArmRaiseExercise,
        library: library,
        history: history,
      ),
      size: const Size(402, 1400),
    );
    await tester.tap(find.text('Do it without the camera'));
    await tester.pumpAndSettle();
    // Opening the page records nothing.
    expect(singleton.recoverySessions, isEmpty);
    expect(
      find.textContaining("Repetitions won't be counted."),
      findsOneWidget,
    );

    Future<void> settleSave() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Mark as complete'));
    await tester.tap(find.text('Mark as complete'));
    await settleSave();
    expect(find.text('Mark as complete'), findsNothing);
    expect(
      find.text('Arm raises added to your practice history'),
      findsOneWidget,
    );
    final session = singleton.recoverySessions.single;
    expect(session['title'], 'Motion coach: Arm raises');
    expect(session['type'], Singleton.recoveryTypePhysical);
    // Nothing was measured, so there is no Motion Coach result.
    expect(history.entries, isEmpty);

    await tester.tap(find.text('Undo'));
    await settleSave();
    expect(singleton.recoverySessions, isEmpty);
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
