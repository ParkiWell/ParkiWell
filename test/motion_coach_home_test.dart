import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/figure/motion_figure_player.dart';
import 'package:parkiwell/motion_coach/motion_clip_track.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_feedback_copy.dart'
    show suggestionOf;
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/practice_week.dart' show motionVideoId;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_report_fixtures.dart';
import 'motion_session_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = MotionReferenceLibrary();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // A save cannot wait for work that began on the clock of an earlier test.
    Singleton();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(402, 874),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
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

  /// The page for someone who has answered the introduction.
  Future<Widget> introducedHome() async {
    final preferences = MotionCoachPreferences();
    await preferences.setIntroduced();
    return MotionCoachHomeScreen(
      library: library,
      history: MotionSessionHistory(),
      preferences: preferences,
    );
  }

  group('reference pictures', () {
    test('every exercise has a guide pose for its report', () async {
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
      expect(clips, 4);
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

  testWidgets('a first visit says what Motion Coach does and names one '
      'exercise', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    Future<void> visit() => pump(
      tester,
      MotionCoachHomeScreen(
        key: UniqueKey(),
        library: library,
        history: MotionSessionHistory(),
        preferences: MotionCoachPreferences(),
      ),
    );
    await visit();
    expect(find.text('Exercise with Motion Coach'), findsOneWidget);
    expect(find.text('An exercise to begin with'), findsOneWidget);
    expect(find.text('Arm raises').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Learn how it works'), findsOneWidget);
    expect(find.text('See how it works').hitTestable(), findsOneWidget);
    // One filled button and no start of the camera before the introduction.
    expect(
      tester
          .widgetList<ModernButton>(find.byType(ModernButton))
          .where((button) => !button.isOutlined)
          .map((button) => button.text),
      <String>['See how it works'],
    );

    await tester.tap(find.text('Not now'));
    await tester.pump();
    expect(find.text('Exercise with Motion Coach'), findsNothing);
    expect(find.text('Suggested exercise'), findsOneWidget);
    await visit();
    expect(find.text('Exercise with Motion Coach'), findsNothing);
    expect(find.byTooltip('Learn how it works'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the home leads with one seated exercise and its button', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await pump(tester, await introducedHome());
    expect(find.text('Suggested exercise'), findsOneWidget);
    expect(find.text('Start with the camera'), findsOneWidget);
    expect(find.text('Seated · 3 to 5 repetitions · Chair'), findsOneWidget);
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
      MotionCoachHomeScreen(
        library: library,
        history: history,
        preferences: MotionCoachPreferences(),
      ),
      size: const Size(402, 3200),
    );
    expect(find.text('Seated basics'), findsNothing);
    await tester.tap(find.text('Routines'));
    await tester.pump();
    expect(find.text('Seated basics'), findsOneWidget);
    expect(find.textContaining('no video is recorded'), findsOneWidget);
    expect(find.text('Toe lifts'), findsNothing);
    expect(find.text('Analyze a video'), findsOneWidget);
    expect(find.text('Exercise with Motion Coach'), findsOneWidget);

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
    singleton.recoverySessions.add({
      'id': 'done',
      'type': Singleton.recoveryTypePhysical,
      'video_id': motionVideoId('check:${seatedArmRaiseExercise.exerciseId}'),
      'title': 'Motion coach: ${seatedArmRaiseExercise.shortTitle}',
      'completed_at': DateTime.now().toUtc().toIso8601String(),
    });
    // A new goal changes the version of the records as a new session does.
    await tester.runAsync(
      () => singleton.setTherapyGoals(weeklySpeech: 1, weeklyPhysical: 1),
    );
    // The open page follows both without being opened again.
    await tester.pump();
    await tester.pump();
    expect(find.text('Motion Coach results'), findsOneWidget);
    expect(find.text('1 session · Last session: Today'), findsOneWidget);
    // The exercise that was just done is no longer the suggested one, and
    // nobody needs an introduction after a session.
    expect(find.text('Seated · 4 to 8 repetitions · Chair'), findsOneWidget);
    expect(find.text('Exercise with Motion Coach'), findsNothing);
    expect(find.byTooltip('Learn how it works'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('groups exercises by position and body area', (tester) async {
    await pump(tester, await introducedHome(), size: const Size(402, 3200));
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
    expect(find.text('Counts reps and gives feedback'), findsNWidgets(3));
    expect(find.text('Practice without the camera'), findsNWidgets(2));

    // A list ignores touches for a moment after it appears.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Standing'));
    await tester.pump();
    expect(find.text('Toe lifts'), findsNothing);
    expect(find.text('Arms'), findsNothing);
    expect(find.text('Leg curls'), findsOneWidget);
    expect(find.text('Side leg raises'), findsOneWidget);
    expect(find.text('Practice without the camera'), findsNWidgets(2));
  });

  testWidgets(
    'an exercise leads with the figure, then how to do it, and offers '
    'both ways to start',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pump(
        tester,
        MotionExercisePage(
          exercise: standingHipFlexionExercise,
          library: library,
          history: MotionSessionHistory(),
        ),
        size: const Size(402, 2000),
      );
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      final List<String> order = <String>[
        'Shown from the side. Face your phone.',
        'Knee raises',
        'Standing · 4 to 8 repetitions',
        'Stand beside a stable chair and hold its back.',
        'Lift one knee toward hip height. Lower your foot to the floor, then '
            'lift the other knee.',
        'Each knee lift is one repetition.',
        'Stop if you feel pain, dizziness, or shortness of breath.',
        'Listen to the instructions',
        "What you'll need",
        'A stable chair',
        'A safe place to set up your phone',
        'With the camera',
        'Place your phone about 8 feet (2.5 meters) away.',
        'Keep your head, hips, and both knees in view.',
        'What Motion Coach measures',
        'Start with the camera',
        'Practice without the camera',
      ];
      for (int i = 1; i < order.length; i += 1) {
        expect(top(order[i - 1]), lessThan(top(order[i])), reason: order[i]);
      }
      expect(
        tester.getBottomLeft(find.byType(MotionFigurePlayer)).dy,
        lessThan(top(order.first)),
      );
      expect(find.textContaining('something stable'), findsOneWidget);
      // Its clip showed another person and is gone.
      expect(find.text('Watch an instructor'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('says what the last report suggested', (tester) async {
    final List<Object?> stored =
        jsonDecode(
              File(
                'test/fixtures/stored-motion-results.v1.json',
              ).readAsStringSync(),
            )
            as List<Object?>;
    final MotionSessionRecord last = stored
        .map(
          (entry) =>
              MotionSessionRecord.fromJson(entry! as Map<String, Object?>),
        )
        .firstWhere((record) => record.id == 'one-reach');
    final MotionSessionHistory history = MotionSessionHistory();
    await history.add(last);
    await pump(
      tester,
      MotionExercisePage(
        exercise: seatedForwardReachExercise,
        library: library,
        history: history,
      ),
      size: const Size(402, 2000),
    );
    expect(find.text('Last time'), findsOneWidget);
    expect(
      find.textContaining(RegExp('^1 repetition, .*\n${suggestionOf(last)!}')),
      findsOneWidget,
    );
  });

  testWidgets('reads the instructions after a tap, and stops with the page', (
    tester,
  ) async {
    final FakeCueSpeaker speaker = FakeCueSpeaker()
      ..length = const Duration(seconds: 9);
    await pump(
      tester,
      MotionExercisePage(
        exercise: seatedArmRaiseExercise,
        library: library,
        history: MotionSessionHistory(),
        speaker: speaker,
      ),
      size: const Size(402, 1400),
    );
    expect(speaker.spoken, isEmpty);
    await tester.tap(find.text('Listen to the instructions'));
    await tester.pump();
    expect(speaker.spoken, <String>[
      'Sit facing the phone with your arms by your sides. Raise both arms out '
          'to your sides. Lower them back to your sides. One repetition is up '
          'and back down.',
    ]);
    expect(find.text('Stop reading'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Listen to the instructions'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(speaker.disposed, isTrue);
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
    expect(find.text('Start with the camera'), findsNothing);
    expect(find.text('Analyze a video'), findsNothing);
    expect(find.text('What Motion Coach measures'), findsNothing);
    expect(
      find.textContaining("so it won't count repetitions"),
      findsOneWidget,
    );
    expect(find.text('Practice without the camera'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final (label, size, scale) in <(String, Size, double)>[
    ('a small phone', const Size(320, 568), 1),
    ('the largest text', const Size(402, 874), 3.1),
    ('a small phone with the largest text', const Size(320, 568), 3.1),
    ('an iPad', const Size(1032, 1376), 1),
  ]) {
    testWidgets('both pages lay out on $label', (tester) async {
      await pump(
        tester,
        MotionCoachHomeScreen(
          library: library,
          history: MotionSessionHistory(),
          preferences: MotionCoachPreferences(),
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
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        await pump(
          tester,
          MotionExercisePage(
            key: ValueKey<String>(exercise.exerciseId),
            exercise: exercise,
            library: library,
            history: MotionSessionHistory(),
          ),
          size: size,
          textScale: scale,
        );
        expect(tester.takeException(), isNull, reason: exercise.exerciseId);
        // Both ways to start can be reached, and the first one at once.
        final Finder manual = find.text('Practice without the camera');
        if (exercise.isMeasurable) {
          expect(
            find.text('Start with the camera').hitTestable(),
            findsOneWidget,
          );
        }
        await tester.ensureVisible(manual);
        await tester.pump();
        expect(manual.hitTestable(), findsOneWidget);
        expect(find.byTooltip('Back').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull, reason: exercise.exerciseId);
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
