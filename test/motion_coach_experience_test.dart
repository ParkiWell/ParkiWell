import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_results_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_intro_sheet.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_PreviewLibrary.templates.loadTemplates);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openIntro(
    WidgetTester tester,
    _PreviewLibrary library, {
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
                routine: _PreviewLibrary.routine,
                library: library,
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

  testWidgets('shows the demonstration of the tapped exercise only', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final library = _PreviewLibrary()
      ..finishLoading(seatedAlternatingMarchExercise.exerciseId)
      ..finishLoading(seatedTrunkLeanExercise.exerciseId);
    await openIntro(tester, library);

    Finder demonstration(MotionExerciseDefinition exercise) =>
        find.bySemanticsLabel('Demonstration of ${exercise.shortTitle}');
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

    expect(demonstration(seatedAlternatingMarchExercise), findsNothing);
    await tap(seatedAlternatingMarchExercise);
    expect(demonstration(seatedAlternatingMarchExercise), findsOneWidget);
    expect(find.text(seatedAlternatingMarchExercise.instructions), findsOne);

    await tap(seatedTrunkLeanExercise);
    expect(demonstration(seatedAlternatingMarchExercise), findsNothing);
    expect(find.text(seatedTrunkLeanExercise.instructions), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a compact, large-text preview keeps its button in reach', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final library = _PreviewLibrary()
      ..finishLoading(seatedAlternatingMarchExercise.exerciseId)
      ..finishLoading(seatedTrunkLeanExercise.exerciseId);
    bool? begin;
    await openIntro(
      tester,
      library,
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

class _PreviewLibrary extends MotionReferenceLibrary {
  static final routine = RoutineDefinition(
    routineId: seatedFoundationRoutine.routineAssetId,
    routineVersion: 1,
    displayName: seatedFoundationRoutine.title,
    steps: [
      for (final exercise in [
        seatedAlternatingMarchExercise,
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

  static final templates = MotionReferenceLibrary();

  @override
  Map<String, Object?> template(String exerciseId) =>
      templates.template(exerciseId);

  final _loads = <String, Completer<MotionDemonstrationLoop>>{};

  @override
  Future<RoutineDefinition> loadRoutine(String routineId) async => routine;

  @override
  Future<MotionDemonstrationLoop> loadDemonstration(String exerciseId) =>
      _loads.putIfAbsent(exerciseId, Completer.new).future;

  void finishLoading(String exerciseId) {
    _loads
        .putIfAbsent(exerciseId, Completer.new)
        .complete(
          MotionDemonstrationLoop(
            exerciseId: exerciseId,
            frameCount: 1,
            frameIntervalMs: 100,
            pointsXy: List.generate(66, (index) => (index % 7) / 7),
          ),
        );
  }
}
