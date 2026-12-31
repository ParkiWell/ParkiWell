import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/figure/motion_figure.dart';
import 'package:parkiwell/motion_coach/figure/motion_figure_player.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_instructions.dart';
import 'package:parkiwell/motion_coach/motion_feedback_copy.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_intro_sheet.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openIntro(
    WidgetTester tester, {
    double scale = 1,
    void Function(bool begin)? onClosed,
  }) async {
    await _show(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final bool begin = await showMotionSessionIntro(
                context,
                description: seatedFoundationRoutine,
                routine: _routine,
              );
              onClosed?.call(begin);
            },
            child: const Text('Preview'),
          ),
        ),
      ),
      scale: scale,
    );
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows every exercise, and plays the tapped one only', (
    tester,
  ) async {
    // Tall enough for the whole list.
    await tester.binding.setSurfaceSize(const Size(402, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openIntro(tester);
    // Nobody starts without having seen this advice.
    expect(find.textContaining(motionStopAdvice).hitTestable(), findsOneWidget);
    // Each row has a still picture, a name, and the repetitions.
    expect(find.byType(MotionFigure), findsNWidgets(2));
    expect(find.text('3 repetitions'), findsNWidgets(2));
    expect(find.byType(MotionFigurePlayer), findsNothing);

    Future<void> tap(MotionExerciseDefinition exercise) async {
      final row = find.text(exercise.shortTitle);
      await tester.scrollUntilVisible(
        row,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    MotionExerciseDefinition played() => tester
        .widget<MotionFigurePlayer>(find.byType(MotionFigurePlayer))
        .exercise;

    await tap(seatedKneeExtensionExercise);
    expect(played(), seatedKneeExtensionExercise);
    expect(find.text(seatedKneeExtensionExercise.start), findsOneWidget);
    expect(find.text(seatedKneeExtensionExercise.counts), findsOneWidget);

    await tap(seatedTrunkLeanExercise);
    expect(played(), seatedTrunkLeanExercise);
    expect(find.text(seatedTrunkLeanExercise.start), findsOneWidget);
    expect(find.text(seatedKneeExtensionExercise.start), findsNothing);
  });

  test('asks for what the exercises of the routine need', () async {
    final library = MotionReferenceLibrary();
    Future<String> setup(MotionRoutineDescription routine) async =>
        routineSetup([
          for (final step in (await library.loadRoutine(
            routine.routineAssetId,
          )).steps)
            motionExerciseById(step.exerciseId),
        ]);
    expect(
      await setup(seatedFoundationRoutine),
      "You'll stay seated for this routine. Use a stable chair with room to "
      'move your arms. Place your phone about 8 feet (2.5 meters) away, where '
      'the camera can see your head, both hands, and both feet.',
    );
    expect(
      await setup(fullBodyRoutine),
      startsWith('This routine includes standing. Use a stable chair with'),
    );
    expect(
      await setup(supportedMovementRoutine),
      'This routine includes standing. Use a stable support with space around '
      'it, and keep a hand near it when you stand. Place your phone about 8 '
      'feet (2.5 meters) away, where the camera can see your head and both '
      'feet.',
    );
  });

  testWidgets('a compact, large-text preview keeps its button in reach', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    bool? begin;
    await openIntro(
      tester,
      scale: 2,
      onClosed: (bool answer) => begin = answer,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Start routine'));
    await tester.pumpAndSettle();
    expect(begin, isTrue);
  });

  testWidgets('shows an early finish on a large-text result', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 670));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _show(
      tester,
      MotionRoutineResultsScreen(
        title: 'Seated foundation',
        record: MotionSessionRecord(
          id: '92e102ec-8151-442d-ac2c-3ab800e3592a',
          completedAt: DateTime.now(),
          routineId: 'seated_foundation_v1',
          routineName: 'Seated foundation',
          engineVersion: '0.3.0',
          overallScore: 81,
          assessedSteps: 1,
          totalSteps: 4,
          endedEarly: true,
          strengths: const [],
          focusAreas: const [],
          steps: const [
            MotionSessionStep(
              exerciseId: 'seated_bilateral_lateral_arm_raise',
              assessed: true,
              completedRepetitions: 3,
              targetRepetitions: 3,
              overallScore: 81,
              rangeScore: null,
              tempoScore: null,
              smoothnessScore: null,
              symmetryScore: null,
            ),
          ],
        ),
      ),
      scale: 2,
    );
    // An earlier version stored only the exercises that were reached, so the
    // page does not say how many there were.
    expect(find.text('3 repetitions completed'), findsOneWidget);
    expect(
      find.text('1 exercise completed. Your results are saved on this device.'),
      findsOneWidget,
    );
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  double scale = 1,
  bool dark = false,
}) => tester.pumpWidget(
  MaterialApp(
    theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: true, textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: screen,
  ),
);

final RoutineDefinition _routine = RoutineDefinition(
  routineId: seatedFoundationRoutine.routineAssetId,
  routineVersion: 1,
  displayName: seatedFoundationRoutine.title,
  steps: [
    for (final exercise in [
      seatedKneeExtensionExercise,
      seatedTrunkLeanExercise,
    ])
      RoutineStepDefinition(
        exerciseId: exercise.exerciseId,
        targetRepetitions: 3,
        maximumDurationS: 90,
        restDurationS: 0,
      ),
  ],
);
