import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart'
    show motionCoachEngineVersion;
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_controller.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'motion_pose_fixtures.dart';
import 'motion_report_fixtures.dart' show openRow;
import 'motion_session_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MotionRoutineCatalog', () {
    test('every routine id fits the synced video_id length cap', () {
      // recovery_sessions.video_id is capped at 32 chars in schema.sql;
      // 'motion:' + an oversized routine id would dead-letter every
      // completed session for that routine.
      for (final routine in motionRoutineCatalog) {
        final videoId = 'motion:${routine.routineAssetId}';
        expect(
          videoId.length,
          lessThanOrEqualTo(32),
          reason: '${routine.routineAssetId} exceeds the schema cap',
        );
      }
    });
  });

  group('MotionReferenceLibrary', () {
    test('loads a template for every catalog exercise', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      await library.loadTemplates();

      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        final Map<String, Object?> template = library.template(
          exercise.exerciseId,
        );
        expect(template['schema_version'], 'exercise-template.v1');
        expect(template['exercise_id'], exercise.exerciseId);
        expect(template['primary_signal'], exercise.engineSpec.primarySignal);
      }
    });

    test('refuses a synchronous lookup before the asset is read', () {
      expect(
        () => MotionReferenceLibrary().template('sit_to_stand'),
        throwsStateError,
      );
    });

    test('derives live thresholds from the template, not the app', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      await library.templateFor('seated_bilateral_lateral_arm_raise');
      final LiveExerciseCoachConfig config = library.configFor(
        'seated_bilateral_lateral_arm_raise',
      );

      // The exercise video as the model on the phone measures it, at the
      // 4.3-second threshold-crossing tempo of the template.
      expect(config.reference.romDeg, closeTo(89.1, 0.5));
      expect(config.reference.tempoS, closeTo(4.34, 0.05));
    });

    test('loads every routine and preloads the templates it names', () async {
      for (final MotionRoutineDescription description in motionRoutineCatalog) {
        final MotionReferenceLibrary library = MotionReferenceLibrary();
        final RoutineDefinition routine = await library.loadRoutine(
          description.routineAssetId,
        );

        expect(routine.steps, isNotEmpty);
        for (final RoutineStepDefinition step in routine.steps) {
          expect(
            () => motionExerciseById(step.exerciseId),
            returnsNormally,
            reason: '${description.routineAssetId} names ${step.exerciseId}',
          );
          // Preloaded, so RoutineSession can build its coaches synchronously.
          expect(() => library.template(step.exerciseId), returnsNormally);
        }
      }
    });

    test('decodes a demonstration loop of consistent size', () async {
      final MotionDemonstrationLoop loop = await MotionReferenceLibrary()
          .loadDemonstration('sit_to_stand');

      expect(loop.exerciseId, 'sit_to_stand');
      expect(loop.frameCount, greaterThan(0));
      expect(loop.pointsXy, hasLength(loop.frameCount * 33 * 2));
      expect(loop.frame(0), hasLength(33));
      // Frame indices wrap, so an animation clock can run past the end.
      expect(loop.frame(loop.frameCount), loop.frame(0));
      expect(loop.frameIndexAt(loop.duration), 0);
    });
  });

  group('MotionRoutineController', () {
    test('gates the start on stable framing', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);

      expect(controller.isFramingReady, isFalse);
      for (int index = 0; index < 6; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      expect(controller.isFramingReady, isTrue);
      expect(controller.framingStatus, MotionFramingStatus.ready);
    });

    test('scores repetitions, then completes with an evaluation', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);

      controller.start();
      expect(controller.phase, MotionRoutinePhase.active);
      expect(controller.currentExercise, same(seatedArmRaiseExercise));

      _driveRepetitions(controller, count: 2, startMs: 200);

      expect(controller.completedRepetitions, 2);
      expect(controller.lastRepScore, isNotNull);
      expect(controller.phase, MotionRoutinePhase.complete);

      final Map<String, Object?> evaluation = controller.evaluation!;
      expect(evaluation['schema_version'], 'session-evaluation.v1');
      final Map<String, Object?> overall =
          evaluation['overall']! as Map<String, Object?>;
      expect(overall['total_steps'], 1);
      expect(overall['assessed_steps'], 1);
      expect(overall['score'], isNull, reason: 'A score needs three.');
    });

    test('gives a session of three repetitions a score', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 3,
      );
      addTearDown(controller.dispose);
      controller.start();
      _driveRepetitions(controller, count: 3, startMs: 200);
      final Map<String, Object?> overall =
          controller.evaluation!['overall']! as Map<String, Object?>;
      expect(overall['score'], inInclusiveRange(1, 100));
    });

    test('reports progress across the whole routine', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 4,
      );
      addTearDown(controller.dispose);

      controller.start();
      expect(controller.progress, 0);
      _driveRepetitions(controller, count: 2, startMs: 200);
      expect(controller.progress, closeTo(0.5, 1e-9));
    });

    test('does not charge camera setup time against the step', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
        maximumDurationS: 30,
      );
      addTearDown(controller.dispose);

      // Two minutes of framing before the person taps start — far past the
      // step's own 30-second limit.
      for (int index = 0; index < 6; index += 1) {
        controller.handleSample(armRaiseSample(10, 120000 + index * 60));
      }
      controller.start();
      _driveRepetitions(controller, count: 2, startMs: 120400);

      expect(controller.completedRepetitions, 2);
      expect(controller.phase, MotionRoutinePhase.complete);
      final Map<String, Object?> overall =
          controller.evaluation!['overall']! as Map<String, Object?>;
      expect(overall['assessed_steps'], 1);
    });

    test('debounces the published framing status', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);

      for (int index = 0; index < 6; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      expect(controller.framingStatus, MotionFramingStatus.ready);

      // A single marginal frame must not change the published status.
      controller.handleSample(armRaiseSample(10, 400, wellFramed: false));
      expect(controller.framingStatus, MotionFramingStatus.ready);
      controller.handleSample(armRaiseSample(10, 460));
      expect(controller.framingStatus, MotionFramingStatus.ready);

      // Three consecutive identical readings do.
      for (int index = 0; index < 3; index += 1) {
        controller.handleSample(
          armRaiseSample(10, 520 + index * 60, wellFramed: false),
        );
      }
      expect(controller.framingStatus, MotionFramingStatus.showMoreBody);
    });

    test('exposes the upcoming exercise during rest', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      await library.templateFor('seated_bilateral_lateral_arm_raise');
      await library.templateFor('seated_bilateral_forward_reach');
      final MotionRoutineController controller = MotionRoutineController(
        routine: RoutineDefinition(
          routineId: 'two_step',
          routineVersion: 1,
          displayName: 'Two step',
          steps: <RoutineStepDefinition>[
            RoutineStepDefinition(
              exerciseId: 'seated_bilateral_lateral_arm_raise',
              targetRepetitions: 1,
              maximumDurationS: 600,
              restDurationS: 10,
            ),
            RoutineStepDefinition(
              exerciseId: 'seated_bilateral_forward_reach',
              targetRepetitions: 1,
              maximumDurationS: 600,
              restDurationS: 0,
            ),
          ],
        ),
        library: library,
      );
      addTearDown(controller.dispose);

      controller.start();
      expect(controller.upcomingExercise, isNull);
      _driveRepetitions(controller, count: 1, startMs: 200);

      expect(controller.phase, MotionRoutinePhase.rest);
      expect(
        controller.upcomingExercise?.exerciseId,
        'seated_bilateral_forward_reach',
      );
      expect(controller.restRemainingSeconds, greaterThan(0));

      for (int index = 0; index < 8; index += 1) {
        controller.handleSample(
          armRaiseSample(10, 30_000 + index * 60, wellFramed: false),
        );
      }
      expect(controller.phase, MotionRoutinePhase.rest);
      expect(controller.restRemainingSeconds, 0);
      expect(controller.isRestOver, isTrue);

      // Being in view does not start the exercise. The countdown does.
      for (int index = 0; index < 60; index += 1) {
        controller.handleSample(armRaiseSample(10, 31_000 + index * 60));
      }
      expect(controller.phase, MotionRoutinePhase.rest);
      expect(controller.isSettled, isTrue);
      controller.startNextStep();
      expect(controller.phase, MotionRoutinePhase.active);
      expect(controller.stepIndex, 1);
    });

    test('ignores rep geometry when the user moves out of view', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);
      controller.start();

      int timestamp = 200;
      for (final double phase in repPhase) {
        controller.handleSample(
          armRaiseSample(10 + 60 * phase, timestamp, wellFramed: false),
        );
        timestamp += 300;
      }
      expect(controller.completedRepetitions, 0);
      expect(controller.cue, isNull);
      _driveRepetitions(controller, count: 1, startMs: timestamp);
      expect(controller.completedRepetitions, 1);
    });

    test('counts the time out of view against the time in view', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 4,
        maximumDurationS: 60,
      );
      addTearDown(controller.dispose);
      int now = 0;
      int inView = 0;
      int frames = 0;
      void feed(double seconds, MotionPoseSample Function(int at) sample) {
        for (int index = 0; index < seconds * 15; index += 1) {
          final MotionPoseSample next = sample(now);
          controller.handleSample(next);
          if (next.detection.poseCount == 1) inView += 1;
          frames += 1;
          now += 66;
        }
      }

      void raise() {
        final int from = now;
        feed(5, (int at) {
          final double turn = 2 * math.pi * (at - from) / 4950;
          return armRaiseSample(10 + 36 * (1 - math.cos(turn)), at);
        });
        feed(1, (int at) => armRaiseSample(10, at));
      }

      controller.start();
      feed(1, (int at) => armRaiseSample(10, at));
      raise();
      raise();
      // Too short for a pause each, and long enough together to matter.
      for (int absence = 0; absence < 3; absence += 1) {
        feed(7, emptySample);
        feed(1, (int at) => armRaiseSample(10, at));
      }
      raise();
      raise();

      expect(controller.phase, MotionRoutinePhase.complete);
      final Map<String, Object?> step =
          (controller.evaluation!['steps']! as List<Object?>).single!
              as Map<String, Object?>;
      expect(step['completed_repetitions'], 4);
      expect(step['coverage'], closeTo(inView / frames, 0.03));
      expect(step['reason_codes'], contains(reasonLowCoverage));
    });

    test(
      'a camera that was away for a minute costs no exercise time',
      () async {
        final MotionRoutineController controller = await _controller(
          targetRepetitions: 3,
          maximumDurationS: 60,
        );
        addTearDown(controller.dispose);
        controller.start();
        _driveRepetitions(controller, count: 1, startMs: 200);
        for (int index = 0; index < 5; index += 1) {
          controller.handleSample(armRaiseSample(10, 80_000 + index * 300));
        }
        _driveRepetitions(controller, count: 1, startMs: 81_500);
        expect(controller.phase, MotionRoutinePhase.active);
        expect(controller.isNearTimeLimit, isFalse);
        expect(controller.completedRepetitions, 2);
      },
    );

    test('resumes with a new camera clock and keeps measured reps', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 3,
        maximumDurationS: 25,
      );
      addTearDown(controller.dispose);
      controller.start();
      _driveRepetitions(controller, count: 1, startMs: 200);
      expect(controller.completedRepetitions, 1);

      controller.pause();
      expect(controller.isPaused, isTrue);
      expect(controller.isFramingReady, isFalse);
      expect(controller.resume(), isFalse);
      for (int index = 0; index < 6; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      expect(controller.resume(), isTrue);
      _driveRepetitions(controller, count: 1, startMs: 600);
      expect(controller.phase, MotionRoutinePhase.active);
      expect(controller.completedRepetitions, 2);

      expect(controller.finishEarly(), isTrue);
      final MotionSessionRecord record = MotionSessionRecord.fromEvaluation(
        controller.evaluation!,
        completedAt: DateTime(2026, 11, 24),
        endedEarly: true,
      );
      expect(record.completedRepetitions, 2);
      expect(record.assessedSteps, 1);
      expect(MotionSessionRecord.fromJson(record.toJson()).endedEarly, isTrue);
    });

    test('skips the active step while keeping measured movements', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 3,
      );
      addTearDown(controller.dispose);

      // Skip is a no-op before the routine starts.
      controller.skipCurrentStep();
      expect(controller.isStarted, isFalse);

      controller.start();
      _driveRepetitions(controller, count: 1, startMs: 200);
      expect(controller.completedRepetitions, 1);

      controller.skipCurrentStep();

      // A one-step routine completes immediately; the finished movement
      // stays in the evaluation with timeout semantics.
      expect(controller.phase, MotionRoutinePhase.complete);
      final List<Object?> steps =
          controller.evaluation!['steps']! as List<Object?>;
      final Map<String, Object?> step = steps.single! as Map<String, Object?>;
      expect(step['completed_repetitions'], 1);
      expect(step['target_repetitions'], 3);
      // Skip after completion stays a no-op.
      controller.skipCurrentStep();
      expect(controller.phase, MotionRoutinePhase.complete);
    });

    test('keeps the measured samples in order, without the pauses', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 5,
        keepsSamples: true,
      );
      addTearDown(controller.dispose);
      controller.handleSample(armRaiseSample(10, 0));
      controller.start();
      for (final int timestampMs in <int>[100, 200, 150, 300]) {
        controller.handleSample(armRaiseSample(10, timestampMs));
      }
      controller.pause();
      controller.handleSample(armRaiseSample(10, 400));

      final List<int> kept = <int>[
        for (final MotionPoseSample sample in controller.takeSamples())
          sample.detection.timestampMs,
      ];
      expect(kept, <int>[100, 200, 300]);
      expect(controller.takeSamples(), isEmpty);
    });

    test('keeps no samples unless a report needs them', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 5,
      );
      addTearDown(controller.dispose);
      controller.start();
      controller.handleSample(armRaiseSample(10, 100));
      expect(controller.takeSamples(), isEmpty);
    });

    test('does not ask for more than the usual range of the person', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      await library.templateFor(seatedArmRaiseExercise.exerciseId);
      MotionSessionRecord earlier(int day, double range, {String? version}) =>
          MotionSessionRecord.fromMotionCheck(
            exerciseId: seatedArmRaiseExercise.exerciseId,
            exerciseTitle: seatedArmRaiseExercise.title,
            completedAt: DateTime(2026, 12, day),
            assessed: true,
            coverage: 1,
            targetRepetitions: 1,
            engineVersion: version ?? motionCoachEngineVersion,
            repetitions: <MotionSessionRep>[
              MotionSessionRep(
                index: 1,
                side: 'both',
                romDeg: range,
                romPctOfReference: range,
                tempoSeconds: 4,
                overallScore: 60,
              ),
            ],
          );
      final List<MotionSessionRecord> records = <MotionSessionRecord>[
        earlier(4, 40),
        earlier(3, 90, version: '0.1.0'),
        earlier(2, 38),
        earlier(1, 42),
      ];
      double? usual(int sessions) => usualRangeOf(
        seatedArmRaiseExercise.exerciseId,
        records.take(sessions).toList(),
      );
      expect(usual(3), isNull);
      expect(usual(4), 40);

      ExerciseCueKind? firstCue({double? usual}) {
        final MotionRoutineController controller = MotionRoutineController(
          routine: singleExerciseRoutine(seatedArmRaiseExercise),
          library: library,
          usualRange: (_) => usual,
        );
        addTearDown(controller.dispose);
        int time = 0;
        for (; time < 1200; time += 60) {
          controller.handleSample(armRaiseSample(10, time));
        }
        controller.start();
        for (int frame = 0; frame < 90; frame += 1, time += 60) {
          final double lift =
              (1 - math.cos(math.min(frame, 80) / 80 * 2 * math.pi)) / 2;
          controller.handleSample(armRaiseSample(10 + 45 * lift, time));
        }
        expect(controller.completedRepetitions, 1);
        return controller.cue?.kind;
      }

      expect(firstCue(), ExerciseCueKind.amplitude);
      expect(firstCue(usual: 45), isNot(ExerciseCueKind.amplitude));
    });

    test('does not notify after it is disposed', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 5,
      );
      controller
        ..start()
        ..dispose();
      expect(
        () => controller.handleSample(armRaiseSample(10, 100)),
        returnsNormally,
      );
    });

    test('reset abandons the run without producing an evaluation', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 4,
      );
      addTearDown(controller.dispose);

      controller.start();
      _driveRepetitions(controller, count: 1, startMs: 200);
      controller.reset();

      expect(controller.isStarted, isFalse);
      expect(controller.evaluation, isNull);
      expect(controller.completedRepetitions, 0);
      expect(controller.phase, MotionRoutinePhase.framing);
    });
  });

  group('a routine session', () {
    // Asset I/O must load outside testWidgets bodies: the widget-test zone
    // controls the clock and a real bundle read awaited there never
    // completes.
    late MotionReferenceLibrary library;
    setUpAll(() async {
      library = MotionReferenceLibrary();
      await library.templateFor('seated_bilateral_lateral_arm_raise');
      await library.templateFor('seated_bilateral_forward_reach');
    });

    late List<FakeCaptureDriver> drivers;
    late FakeCueSpeaker speaker;
    late MotionSessionHistory history;
    late List<MotionSessionRecord> logged;
    late ArmRaises body;

    Future<void> open(WidgetTester tester, RoutineDefinition routine) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        motionTipsGivenKey: true,
      });
      drivers = <FakeCaptureDriver>[];
      speaker = FakeCueSpeaker();
      history = MotionSessionHistory();
      logged = <MotionSessionRecord>[];
      tester.view
        ..physicalSize = const Size(402, 874)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSession(
        tester,
        MotionSessionScreen.routine(
          title: 'Test routine',
          routine: routine,
          library: library,
          driverFactory: () {
            drivers.add(FakeCaptureDriver());
            return drivers.last;
          },
          cueSpeaker: speaker,
          history: history,
          onSessionLogged: (MotionSessionRecord record) async {
            logged.add(record);
          },
        ),
      );
      await tester.pump();
      await tester.pump();
      body = ArmRaises(drivers.single);
    }

    testWidgets('speaks an adjustment during motion and recaps it in results', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 3, 0)]));
      await startByHand(tester, body);
      body.lift(70);
      for (int index = 0; index < 100; index += 1) {
        body.hold(70, 60);
      }
      await tester.pump();
      const String adjustment =
          "When you're ready, return to the starting position.";
      expect(find.text('Return'), findsOneWidget);
      expect(find.text('Return to the starting position'), findsOneWidget);
      expect(speaker.spoken, contains(adjustment));
      expect(find.text('0'), findsOneWidget);

      for (final double angle in const <double>[60, 45, 30, 15, 10, 10, 10]) {
        body.hold(angle, 200);
      }
      await tester.pump();
      await tester.tap(find.byTooltip('Close session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End and save results'));
      await tester.pumpAndSettle();
      expect(
        history.entries.single.steps.single.cueCounts['return_to_start'],
        1,
      );
      await openRow(tester, 'More about this session');
      expect(find.text('Suggestions during the session'), findsOneWidget);
      expect(
        find.text('Return to the starting position (suggested once)'),
        findsOneWidget,
      );
    });

    testWidgets('reopens a paused session and saves an early finish', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 5, 0)]));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(find.text('1'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(drivers.single.isInitialized, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Session paused'), findsOneWidget);
      expect(drivers, hasLength(1));

      await tester.tap(find.text('Resume session'));
      await tester.pump();
      await tester.pump();
      expect(drivers, hasLength(2));
      body = ArmRaises(drivers.last)..wait(8);
      await tester.pump();
      await tester.tap(find.text('Resume now'));
      await tester.pump();
      await tester.pump();

      // Movements made behind the question do not count.
      await tester.tap(find.byTooltip('Close session'));
      await tester.pumpAndSettle();
      body.raise();
      await tester.pump();
      await tester.tap(find.text('End and save results'));
      await tester.pumpAndSettle();
      expect(history.entries.single.endedEarly, isTrue);
      expect(history.entries.single.completedRepetitions, 1);
      expect(logged.single.id, history.entries.single.id);
      expect(drivers.last.isInitialized, isFalse);
    });

    testWidgets('a session without a repetition is saved nowhere', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1, 0)], maximumDurationS: 1),
      );
      await startByHand(tester, body);
      body.wait(25);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Routine results'), findsOneWidget);
      expect(
        find.textContaining("didn't count any repetitions"),
        findsOneWidget,
      );
      expect(history.entries, isEmpty);
      expect(logged, isEmpty);
    });

    testWidgets('completes, saves once, logs once, and records nothing', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 2, 0)]));
      await startByHand(tester, body);
      expect(find.text('Recording'), findsNothing);
      body
        ..raise()
        ..raise();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Test routine'), findsOneWidget);
      expect(find.textContaining('2 repetitions'), findsWidgets);
      expect(logged, hasLength(1));
      expect(history.entries, hasLength(1));
      expect(history.entries.single.steps.single.repetitions, isNotEmpty);
      expect(drivers.single.startCalls, 0);
      expect(drivers.single.disposeCalls, 1);
    });

    testWidgets('a camera that stopped answering keeps no results back', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 3, 0), (_forwardReach, 3, 0)]),
      );
      await startByHand(tester, body);
      body
        ..raise()
        ..raise();
      await tester.pump();
      drivers.single
        ..disposeGate = Completer<void>()
        ..reportPersistentFailure!();
      await tester.pump();
      expect(find.text('Movement tracking stopped'), findsOneWidget);

      await tester.tap(find.text('End session and save results'));
      await tester.pump();
      await tester.pump();
      expect(history.entries.single.completedRepetitions, 2);
      expect(logged, hasLength(1));

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Routine results'), findsOneWidget);
    });

    testWidgets('leaving without saving keeps nothing', (tester) async {
      await open(tester, _routine(<_Step>[(_armRaise, 5, 0)]));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.tap(find.byTooltip('Close session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard session'));
      await tester.pumpAndSettle();
      expect(history.entries, isEmpty);
      expect(logged, isEmpty);
      expect(drivers.single.disposeCalls, 1);
    });

    /// The seconds that the page shows during a rest.
    int restLeft(WidgetTester tester) =>
        tester.widget<MotionBigNumber>(find.byType(MotionBigNumber)).value;

    /// Taps [label] and lets a sheet open or close.
    Future<void> press(WidgetTester tester, String label) async {
      await tester.tap(find.text(label).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
    }

    testWidgets('rests, then gets into place before the next exercise', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1, 5), (_forwardReach, 3, 0)]),
      );
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      // The routine asks for 5 seconds, which is too short to recover.
      expect(find.text('20'), findsOneWidget);
      expect(speaker.spoken.sublist(speaker.spoken.length - 2), <String>[
        'One.',
        'Rest. Next: forward reaches.',
      ]);

      // Being in view for the whole rest starts nothing.
      for (int index = 0; index < 20; index += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Next: Forward reaches'), findsNothing);
      expect(speaker.spoken, contains(seatedForwardReachExercise.setupHint));
      expect(speaker.spoken.last, 'Three. Two. One.');
      for (int second = 0; second < 4; second += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.bySemanticsLabel('0 of 3 repetitions'), findsOneWidget);
      expect(speaker.spoken.last, seatedForwardReachExercise.instructions);
    });

    testWidgets('the camera waits two minutes for someone after a rest', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1, 5), (_forwardReach, 3, 0)]),
      );
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      Future<void> nobody({required int seconds}) async {
        for (int second = 0; second < seconds; second += 1) {
          drivers.last.emit(emptySample(body.timestampMs));
          body.timestampMs += 1000;
          await tester.pump(const Duration(seconds: 1));
        }
      }

      // The rest takes 20 seconds, and the wait starts after it.
      await nobody(seconds: 130);
      expect(drivers.last.disposeCalls, 0);
      // Someone in the picture starts the wait again.
      body.wait(4, wellFramed: false);
      await tester.pump();
      await nobody(seconds: 110);
      expect(drivers.last.disposeCalls, 0);
      await nobody(seconds: 15);
      expect(drivers.last.disposeCalls, 1);
      expect(
        find.textContaining('The camera turned off after 2 minutes.'),
        findsOneWidget,
      );
      expect(find.textContaining('Your repetition is kept'), findsOneWidget);

      await tester.tap(find.text('Resume session'));
      await tester.pump();
      await tester.pump();
      expect(drivers, hasLength(2));
      body.driver = drivers.last;
      await startByHand(tester, body);
      expect(find.bySemanticsLabel('0 of 3 repetitions'), findsOneWidget);
    });

    testWidgets('the camera waits two minutes for someone before the start', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1, 0)]));
      await tester.pump(const Duration(seconds: 121));
      await tester.pump();
      expect(drivers.single.disposeCalls, 1);
      expect(
        find.textContaining('The camera turned off after 2 minutes.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Open the camera'));
      await tester.pump();
      await tester.pump();
      body.driver = drivers.last;
      await startByHand(tester, body);
      expect(find.bySemanticsLabel('0 of 1 repetitions'), findsOneWidget);
    });

    testWidgets('an exercise belongs to one person, and a rest does not', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1, 5), (_forwardReach, 3, 0)]),
      );
      expect(drivers.single.keepsPerson, isFalse);
      await startByHand(tester, body);
      expect(drivers.single.keepsPerson, isTrue);
      body.raise();
      await tester.pump();
      expect(find.text('Rest'), findsOneWidget);
      expect(drivers.single.keepsPerson, isFalse);

      await tester.tap(find.text('Skip rest'));
      await tester.pump();
      await startByHand(tester, body);
      expect(drivers.single.keepsPerson, isTrue);
      // Someone who was away for a while can be another person afterwards.
      body.wait(140, wellFramed: false);
      await tester.pump();
      expect(drivers.single.keepsPerson, isFalse);
    });

    testWidgets('a rest and a countdown can both be cut short', (tester) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1, 40), (_forwardReach, 3, 0)]),
      );
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      expect(find.text('40'), findsOneWidget);
      await press(tester, 'Skip rest');
      expect(find.text('Skip rest'), findsNothing);
      body.wait(8);
      await tester.pump();
      await press(tester, 'Start now');
      expect(find.bySemanticsLabel('0 of 3 repetitions'), findsOneWidget);
    });

    testWidgets('an exercise that does not fit the room can be left out', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[
          (_armRaise, 3, 5),
          (_forwardReach, 3, 5),
          (_armRaise, 2, 0),
        ]),
      );
      // The first exercise has not started yet.
      body.wait(10, wellFramed: false);
      await tester.pump();
      await press(tester, 'Skip exercise');
      await press(tester, 'Skip exercise');

      // Nobody needs a rest after an exercise that was left out.
      expect(find.text('Forward reaches'), findsOneWidget);
      expect(speaker.spoken.last, seatedForwardReachExercise.setupHint);
      await press(tester, 'Skip exercise');
      await press(tester, 'Skip exercise');

      body.wait(8);
      await tester.pump();
      await press(tester, 'Start now');
      body
        ..raise()
        ..raise();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final MotionSessionRecord record = history.entries.single;
      expect(record.steps.map((step) => step.completedRepetitions), <int>[
        0,
        0,
        2,
      ]);
    });

    testWidgets('a pause during a rest goes on with the rest', (tester) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1, 40), (_forwardReach, 3, 0)]),
      );
      await startByHand(tester, body);
      body
        ..raise()
        ..wait(40);
      await tester.pump();
      final int left = restLeft(tester);
      expect(left, lessThan(39));
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Session paused'), findsOneWidget);
      expect(drivers.single.isInitialized, isFalse);

      await press(tester, 'Resume session');
      // Nobody has to be in view to rest, and the new camera has a new clock.
      body = ArmRaises(drivers.last)..wait(20, wellFramed: false);
      await tester.pump();
      expect(restLeft(tester), left - 1);
      expect(find.text('Next: Forward reaches'), findsOneWidget);
    });

    testWidgets('nothing counts behind the question whether to skip', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 2, 5), (_forwardReach, 5, 0)]),
      );
      await startByHand(tester, body);
      await press(tester, 'Skip');
      expect(find.text('Skip arm raises?'), findsOneWidget);
      expect(drivers.single.isMeasuring, isFalse);
      body.raise();
      await tester.pump();

      await press(tester, 'Continue exercise');
      body.wait(8);
      await tester.pump();
      await press(tester, 'Resume now');
      expect(find.bySemanticsLabel('0 of 2 repetitions'), findsOneWidget);

      await press(tester, 'Skip');
      await press(tester, 'Skip exercise');
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      body.wait(20);
      await tester.pump();
      expect(find.text('19'), findsOneWidget);
    });

    testWidgets('warns before an exercise ends, and lets a movement finish', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[
          (_armRaise, 3, 5),
          (_forwardReach, 5, 0),
        ], maximumDurationS: 60),
      );
      await startByHand(tester, body);
      body.wait(760);
      await tester.pump();
      const String warning =
          'Fifteen seconds left. The exercise will end automatically.';
      expect(
        speaker.spoken.where((String line) => line == warning),
        hasLength(1),
      );
      // A movement begins 58 seconds in and ends after the minute is over.
      body
        ..wait(200)
        ..raise(stepMs: 400);
      await tester.pump();
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      expect(speaker.spoken, contains('One.'));
    });
  });

  group('MotionCoachPreferences', () {
    test('persists toggles and defaults to everything on', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        motionTipsGivenKey: true,
      });
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await preferences.load();

      expect(preferences.speechEnabled, isTrue);
      expect(preferences.hapticsEnabled, isTrue);

      await preferences.setSpeechEnabled(false);
      await preferences.setHapticsEnabled(false);

      final MotionCoachPreferences reloaded = MotionCoachPreferences();
      await reloaded.load();
      expect(reloaded.speechEnabled, isFalse);
      expect(reloaded.hapticsEnabled, isFalse);
    });
  });

  group('single-exercise practice', () {
    test('is a one-step routine over the same engine path', () {
      final RoutineDefinition routine = singleExerciseRoutine(
        sitToStandExercise,
      );

      expect(routine.steps, hasLength(1));
      expect(routine.steps.single.exerciseId, 'sit_to_stand');
      expect(
        routine.steps.single.targetRepetitions,
        sitToStandExercise.maximumRecordingRepetitions,
      );
      expect(routine.steps.single.restDurationS, 0);
    });

    test('every catalog exercise builds a valid routine', () {
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        expect(() => singleExerciseRoutine(exercise), returnsNormally);
      }
    });
  });
}

Future<MotionRoutineController> _controller({
  required int targetRepetitions,
  double maximumDurationS = 600,
  bool keepsSamples = false,
}) async {
  final MotionReferenceLibrary library = MotionReferenceLibrary();
  await library.templateFor(seatedArmRaiseExercise.exerciseId);
  return MotionRoutineController(
    keepsSamples: keepsSamples,
    routine: RoutineDefinition(
      routineId: 'test_routine',
      routineVersion: 1,
      displayName: 'Test routine',
      steps: <RoutineStepDefinition>[
        RoutineStepDefinition(
          exerciseId: seatedArmRaiseExercise.exerciseId,
          targetRepetitions: targetRepetitions,
          maximumDurationS: maximumDurationS,
          restDurationS: 0,
        ),
      ],
    ),
    library: library,
  );
}

/// Feed [count] complete raises, slow and large enough that the engine
/// accepts them against the shipped template's thresholds.
void _driveRepetitions(
  MotionRoutineController controller, {
  required int count,
  required int startMs,
}) {
  int timestampMs = startMs;
  for (int repetition = 0; repetition < count; repetition += 1) {
    for (final double phase in repPhase) {
      controller.handleSample(armRaiseSample(10 + 60 * phase, timestampMs));
      // 300 ms per sample keeps a synthetic repetition above the measured
      // reference's minimum-tempo gate (0.35x of a 4.3 s reference).
      timestampMs += 300;
    }
  }
}

const String _armRaise = 'seated_bilateral_lateral_arm_raise';
const String _forwardReach = 'seated_bilateral_forward_reach';

/// An exercise, its target count, and the rest after it in seconds.
typedef _Step = (String, int, double);

RoutineDefinition _routine(List<_Step> steps, {double maximumDurationS = 600}) {
  return RoutineDefinition(
    routineId: 'test_routine',
    routineVersion: 1,
    displayName: 'Test routine',
    steps: <RoutineStepDefinition>[
      for (final (String exerciseId, int target, double restS) in steps)
        RoutineStepDefinition(
          exerciseId: exerciseId,
          targetRepetitions: target,
          maximumDurationS: maximumDurationS,
          restDurationS: restS,
        ),
    ],
  );
}
