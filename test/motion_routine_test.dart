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
import 'package:parkiwell/motion_coach/motion_exercise_instructions.dart'
    show motionStopAdvice;
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_controller.dart';
import 'package:parkiwell/motion_coach/motion_session_message.dart';
import 'package:parkiwell/motion_coach/motion_session_pages.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/motion_coach/motion_session_launcher.dart';
import 'package:parkiwell/motion_coach/motion_session_words.dart';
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

      // The exercise video as the model on the phone measures it, with the
      // time that the counter sees.
      expect(config.reference.romDeg, closeTo(89.1, 0.5));
      expect(config.reference.tempoS, closeTo(4.22, 0.05));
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
  });

  group('MotionRoutineController', () {
    test('gates the start on stable framing', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);

      expect(controller.isFramingReady, isFalse);
      for (int index = 0; index < 13; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      expect(controller.isFramingReady, isTrue);
      expect(controller.framingStatus, MotionFramingStatus.ready);
      expect(controller.isSettled, isFalse);
      for (int index = 13; index < 40; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      expect(controller.isSettled, isTrue, reason: 'in place for two seconds');
    });

    test('notices a raised hand only while it is asked for', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);
      int time = 0;
      void feed(int frames, MotionPoseSample Function(int) sample) {
        for (int index = 0; index < frames; index += 1) {
          controller.handleSample(sample(time));
          time += 60;
        }
      }

      void raise() {
        feed(14, (int at) => armRaiseSample(10, at));
        feed(17, raisedHandSample);
      }

      expect(controller.seesHands, isFalse);
      raise();
      expect(controller.seesHands, isTrue);
      expect(controller.handSerial, 0);
      controller.awaitHand(isOn: true);
      feed(17, raisedHandSample);
      expect(controller.handSerial, 0, reason: 'the hand was up before');
      raise();
      expect(controller.handSerial, 1);
      controller.awaitHand(isOn: false);
      raise();
      expect(controller.handSerial, 1);
      feed(30, emptySample);
      expect(controller.seesHands, isFalse);
    });

    test('nobody in the first picture is no reason to fail', () async {
      final MotionRoutineController controller = await _controller(
        targetRepetitions: 2,
      );
      addTearDown(controller.dispose);
      for (int index = 0; index < 40; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      controller.handleSample(emptySample(2400));
      expect(controller.isFramingReady, isTrue);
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
            ),
            RoutineStepDefinition(
              exerciseId: 'seated_bilateral_forward_reach',
              targetRepetitions: 1,
              maximumDurationS: 600,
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
      // Neither the time nor being in view starts the exercise.
      for (int index = 0; index < 60; index += 1) {
        controller.handleSample(armRaiseSample(10, 90_000 + index * 60));
      }
      expect(controller.phase, MotionRoutinePhase.rest);
      expect(controller.isSettled, isTrue);
      controller.startNextStep();
      expect(controller.phase, MotionRoutinePhase.active);
      expect(controller.stepIndex, 1);
    });

    test('names the right exercise after two that were left out', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      await library.loadTemplates();
      final MotionRoutineController controller = MotionRoutineController(
        routine: _routine(<_Step>[
          (_armRaise, 1),
          (_forwardReach, 1),
          ('standing_hip_flexion', 1),
          ('standing_knee_flexion', 1),
        ]),
        library: library,
      );
      addTearDown(controller.dispose);
      controller.start();
      _driveRepetitions(controller, count: 1, startMs: 200);
      expect(controller.upcomingExercise, seatedForwardReachExercise);
      controller.skipUpcomingStep();
      expect(controller.upcomingExercise, standingHipFlexionExercise);
      expect(controller.stepIndex, 1);
      expect(controller.completedRepetitions, 0);
      // The person has not moved from the chair.
      expect(controller.placedExercise, seatedArmRaiseExercise);
      controller.skipUpcomingStep();
      expect(controller.upcomingExercise, standingKneeFlexionExercise);
      controller.skipUpcomingStep();
      expect(controller.phase, MotionRoutinePhase.complete);
    });

    test('an evaluation in between leaves the session as it is', () async {
      Future<Map<String, Object?>> run({required bool looks}) async {
        final MotionRoutineController controller = await _controller(
          targetRepetitions: 3,
        );
        addTearDown(controller.dispose);
        controller.start();
        for (int count = 0; count < 3; count += 1) {
          _driveRepetitions(controller, count: 1, startMs: 200 + count * 3600);
          if (looks && count < 2) {
            final MotionSessionRecord record =
                MotionSessionRecord.fromEvaluation(
                  controller.evaluationSoFar(),
                  completedAt: DateTime(2026, 12, 30),
                  endedEarly: true,
                );
            expect(record.completedRepetitions, count + 1);
          }
        }
        return controller.evaluation!;
      }

      expect(await run(looks: true), await run(looks: false));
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
      expect(controller.live.isSuggestion, isFalse);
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
      for (int index = 0; index < 15; index += 1) {
        controller.handleSample(armRaiseSample(10, index * 60));
      }
      expect(controller.resume(), isTrue);
      _driveRepetitions(controller, count: 1, startMs: 960);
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

    test('asks someone with a small range for more only once', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      await library.templateFor(seatedArmRaiseExercise.exerciseId);
      final MotionRoutineController controller = MotionRoutineController(
        routine: singleExerciseRoutine(seatedArmRaiseExercise),
        library: library,
      );
      addTearDown(controller.dispose);
      final List<String> said = <String>[];
      int serial = 0;
      controller.addListener(() {
        if (controller.promptSerial == serial) return;
        serial = controller.promptSerial;
        said.addAll(controller.prompt);
      });
      int now = 0;
      void hold(double angle, int ms) {
        for (int passed = 0; passed < ms; passed += 75) {
          controller.handleSample(armRaiseSample(angle, now));
          now += 75;
        }
      }

      hold(10, 3600);
      controller.start();
      while (now < 160000) {
        for (int frame = 0; frame <= 40; frame += 1) {
          hold(10 + 8 * math.sin(math.pi * frame / 40), 75);
        }
        hold(10, 2000);
      }
      expect(controller.completedRepetitions, 0);
      int times(String line) => said.where((String one) => one == line).length;
      expect(times(SessionLines.tooSmall), 3);
      expect(times('Raise your arms a little higher, if comfortable.'), 1);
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

      // The coach asks for more from the third repetition on.
      List<String> suggestions({double? usual}) {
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
        final List<String> said = <String>[];
        int serial = 0;
        controller.start();
        for (int count = 1; count <= 4; count += 1) {
          for (int frame = 0; frame < 110; frame += 1, time += 60) {
            final double lift =
                (1 - math.cos(math.min(frame, 80) / 80 * 2 * math.pi)) / 2;
            controller.handleSample(
              armRaiseSample(10 + 45 * lift, time, straightArms: true),
            );
            if (controller.promptSerial != serial) {
              serial = controller.promptSerial;
              said.addAll(controller.prompt);
            }
          }
          expect(controller.completedRepetitions, count);
        }
        return said;
      }

      final String more = seatedArmRaiseExercise.engineSpec.amplitudeCue;
      expect(suggestions(usual: 80), contains(more));
      expect(suggestions(usual: 45), isNot(contains(more)));
      expect(suggestions(), isNot(contains(more)));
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
      SharedPreferences.setMockInitialValues(<String, Object>{});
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
      await open(tester, _routine(<_Step>[(_armRaise, 3)]));
      await startByHand(tester, body);
      body.lift(70);
      for (int index = 0; index < 240; index += 1) {
        body.hold(70, 60);
      }
      await tester.pump();
      const String adjustment = "Lower your arms when you're ready.";
      expect(find.text("Lower your arms when you're ready"), findsOneWidget);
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
      await open(tester, _routine(<_Step>[(_armRaise, 5)]));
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
      body = ArmRaises(drivers.last);
      await startByHand(tester, body);

      // Movements made behind the question do not count.
      await tester.tap(find.byTooltip('Close session'));
      await tester.pumpAndSettle();
      body.raise();
      await tester.pump();
      await tester.tap(find.text('End and save results'));
      await tester.pumpAndSettle();
      expect(history.entries.single.endedEarly, isTrue);
      expect(history.entries.single.completedRepetitions, 1);
      expect(
        logged.map((MotionSessionRecord record) => record.id).toSet(),
        <String>{history.entries.single.id},
      );
      expect(drivers.last.isInitialized, isFalse);
    });

    testWidgets('a session without a repetition is saved nowhere', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 1)], maximumDurationS: 1),
      );
      await startByHand(tester, body);
      // The time is over, and nobody has moved for 35 seconds.
      body.wait(620);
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
      await open(tester, _routine(<_Step>[(_armRaise, 2)]));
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
      await open(tester, _routine(<_Step>[(_armRaise, 3), (_forwardReach, 3)]));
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
      expect(logged.last.id, history.entries.single.id);

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Routine results'), findsOneWidget);
    });

    testWidgets('leaving without saving keeps nothing', (tester) async {
      await open(tester, _routine(<_Step>[(_armRaise, 5)]));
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

    /// Taps [label] and lets a sheet open or close.
    Future<void> press(WidgetTester tester, String label) async {
      await tester.tap(find.text(label).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
    }

    testWidgets('a rest lasts until the person is ready', (tester) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(find.text('Rest'), findsOneWidget);
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      expect(find.text('Exercise 2 of 2'), findsOneWidget);
      expect(find.textContaining('second'), findsNothing);
      expect(speaker.spoken.sublist(speaker.spoken.length - 2), <String>[
        'One.',
        'Take a break if you need to. Forward reaches are next.',
      ]);

      // Being in view for minutes starts nothing.
      final int said = speaker.spoken.length;
      for (int index = 0; index < 180; index += 1) {
        body.wait(17);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Rest'), findsOneWidget);
      expect(speaker.spoken, hasLength(said));
      expect(find.text('Raise one hand or tap "I\'m ready".'), findsOneWidget);

      // One hand ends the rest, and a second one starts the exercise.
      body.raiseHand();
      await tester.pump();
      expect(find.text('Rest'), findsNothing);
      expect(speaker.spoken.last, seatedForwardReachExercise.setupHint);
      body.settle();
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('Raise one hand to start'), findsOneWidget);
      await startByHand(tester, body);
      expect(find.bySemanticsLabel('0 of 3 repetitions'), findsOneWidget);
      expect(speaker.spoken.last, 'Reach forward');
    });

    testWidgets('the count stays with the exercise that it belongs to', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 2), (_forwardReach, 3)]));
      final Finder count = find.textContaining('of 2 repetitions');
      await startByHand(tester, body);
      body.raise();
      await tester.pump();

      // Someone who goes on with the same exercise sees how far they are.
      await press(tester, 'Skip');
      await press(tester, 'Continue exercise');
      body.wait(5);
      await tester.pump();
      expect(find.text('1 of 2 repetitions'), findsOneWidget);
      body.settle();
      await tester.pump();
      expect(find.textContaining('1 of 2 repetitions.'), findsOneWidget);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(find.text('Rest'), findsOneWidget);

      // The next exercise begins with its own name.
      await press(tester, "I'm ready");
      body.wait(5);
      await tester.pump();
      expect(find.text('Forward reaches'), findsOneWidget);
      expect(count, findsNothing);
      body.settle();
      await tester.pump();
      expect(find.text('You can also tap Start.'), findsOneWidget);
      expect(count, findsNothing);
    });

    testWidgets('a rest goes on without the camera', (tester) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.pump();
      expect(history.entries.single.completedRepetitions, 1);
      Future<void> nobody({required int seconds}) async {
        for (int second = 0; second < seconds; second += 1) {
          drivers.last.emit(emptySample(body.timestampMs));
          body.timestampMs += 1000;
          await tester.pump(const Duration(seconds: 1));
        }
      }

      await nobody(seconds: 110);
      expect(drivers.last.disposeCalls, 0);
      // Someone in the picture starts the wait again.
      body.wait(20, wellFramed: false);
      await tester.pump();
      await nobody(seconds: 110);
      expect(drivers.last.disposeCalls, 0);
      await nobody(seconds: 15);
      expect(drivers.last.disposeCalls, 1);
      expect(find.text('Rest'), findsOneWidget);
      expect(
        find.text('The camera is off. Tap "I\'m ready" to turn it back on.'),
        findsOneWidget,
      );

      await tester.tap(find.text("I'm ready"));
      await tester.pump();
      await tester.pump();
      expect(drivers, hasLength(2));
      body = ArmRaises(drivers.last);
      await startByHand(tester, body);
      expect(find.bySemanticsLabel('0 of 3 repetitions'), findsOneWidget);
    });

    for (final (String question, Finder Function() button, String answer)
        in <(String, Finder Function(), String)>[
          (
            'Skip forward reaches?',
            () => find.text('Skip this exercise'),
            'Go back',
          ),
          (
            'End this session?',
            () => find.byTooltip('Close session'),
            'Continue routine',
          ),
        ]) {
      testWidgets('"$question" in a rest does not keep the camera on', (
        tester,
      ) async {
        await open(
          tester,
          _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]),
        );
        await startByHand(tester, body);
        body.raise();
        await tester.pump();
        body.wait(30);
        await tester.pump();
        await tester.tap(button());
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.text(question), findsOneWidget);
        await tester.pump(const Duration(seconds: 117));
        expect(drivers.single.disposeCalls, 0);
        await tester.pump(const Duration(seconds: 5));
        expect(drivers.single.disposeCalls, 1);

        // The answer leads back to the rest, which goes on without the camera.
        await press(tester, answer);
        expect(find.text('Rest'), findsOneWidget);
        await press(tester, "I'm ready");
        expect(drivers, hasLength(2));
        body = ArmRaises(drivers.last);
        await startByHand(tester, body);
        expect(find.bySemanticsLabel('0 of 3 repetitions'), findsOneWidget);
      });
    }

    testWidgets('leaving the app during a rest keeps the rest', (tester) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 1),
      );
      expect(drivers.single.isInitialized, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(MotionRestPage), findsOneWidget);
      expect(drivers, hasLength(1));
    });

    testWidgets('says how to change the position before it is needed', (
      tester,
    ) async {
      await tester.runAsync(library.loadTemplates);
      await open(
        tester,
        _routine(<_Step>[
          (_armRaise, 1),
          ('standing_hip_flexion', 1),
          ('standing_knee_flexion', 1),
          (_forwardReach, 1),
        ]),
      );
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      expect(
        find.text(
          'The next exercises are standing. Move your phone back and place a '
          'stable chair beside you.',
        ),
        findsOneWidget,
      );
      // Two exercises in the same position need no change between them.
      await press(tester, 'Skip this exercise');
      expect(find.text("You'll move on to leg curls."), findsOneWidget);
      await press(tester, 'Skip exercise');
      expect(
        find.textContaining('The next exercise is standing'),
        findsOneWidget,
      );
      await press(tester, 'Skip this exercise');
      await press(tester, 'Skip exercise');
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      expect(find.textContaining('The next exercise'), findsNothing);
      await press(tester, 'Skip this exercise');
      expect(
        find.text(
          'This is the last exercise, so skipping it ends the routine.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the camera waits two minutes for someone before the start', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1)]));
      await tester.pump(const Duration(seconds: 121));
      await tester.pump();
      expect(drivers.single.disposeCalls, 1);
      expect(find.text('The camera turned off'), findsOneWidget);
      await tester.tap(find.text('Turn on the camera'));
      await tester.pump();
      await tester.pump();
      body.driver = drivers.last;
      await startByHand(tester, body);
      expect(find.bySemanticsLabel('0 of 1 repetition'), findsOneWidget);
    });

    testWidgets('an exercise belongs to one person, and a rest does not', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]));
      expect(drivers.single.keepsPerson, isFalse);
      await startByHand(tester, body);
      expect(drivers.single.keepsPerson, isTrue);
      body.raise();
      await tester.pump();
      expect(find.text('Rest'), findsOneWidget);
      expect(drivers.single.keepsPerson, isFalse);

      await tester.tap(find.text("I'm ready"));
      await tester.pump();
      await startByHand(tester, body);
      expect(drivers.single.keepsPerson, isTrue);
      // Someone who was away for a while can be another person afterwards.
      body.wait(140, wellFramed: false);
      await tester.pump();
      expect(drivers.single.keepsPerson, isFalse);
    });

    testWidgets('says when to stop before the first exercise only', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]));
      body.settle();
      await tester.pump();
      expect(find.text(motionStopAdvice), findsOneWidget);
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await tester.tap(find.text("I'm ready"));
      await tester.pump();
      body.settle();
      await tester.pump();
      expect(find.text("You're in position"), findsOneWidget);
      expect(find.text(motionStopAdvice), findsNothing);
    });

    testWidgets('an exercise that does not fit the room can be left out', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[(_armRaise, 3), (_forwardReach, 3), (_armRaise, 2)]),
      );
      // The first exercise has not started yet.
      body.wait(10, wellFramed: false);
      await tester.pump();
      await press(tester, 'Skip exercise');
      await press(tester, 'Skip exercise');

      // The page of the rest introduces the exercise after it.
      expect(find.text('Next: Forward reaches'), findsOneWidget);
      await press(tester, 'Skip this exercise');
      await press(tester, 'Skip exercise');
      expect(find.text('Next: Arm raises'), findsOneWidget);
      await press(tester, "I'm ready");
      await startByHand(tester, body);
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

    testWidgets('Pause before the next exercise goes back to the rest', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 1), (_forwardReach, 3)]));
      await startByHand(tester, body);
      body.raise();
      await tester.pump();
      await press(tester, "I'm ready");
      expect(find.text('Rest'), findsNothing);
      await tester.tap(find.byTooltip('Pause session'));
      await tester.pump();
      expect(find.text('Rest'), findsOneWidget);
      expect(drivers.single.isInitialized, isTrue);
    });

    testWidgets('nothing counts behind the question whether to skip', (
      tester,
    ) async {
      await open(tester, _routine(<_Step>[(_armRaise, 2), (_forwardReach, 5)]));
      await startByHand(tester, body);
      await press(tester, 'Skip');
      expect(find.text('Skip arm raises?'), findsOneWidget);
      expect(drivers.single.isMeasuring, isFalse);
      body.raise();
      await tester.pump();

      await press(tester, 'Continue exercise');
      await startByHand(tester, body);
      expect(find.bySemanticsLabel('0 of 2 repetitions'), findsOneWidget);

      await press(tester, 'Skip');
      await press(tester, 'Skip exercise');
      expect(find.text('Next: Forward reaches'), findsOneWidget);
    });

    testWidgets('warns before an exercise ends, and lets a movement finish', (
      tester,
    ) async {
      await open(
        tester,
        _routine(<_Step>[
          (_armRaise, 3),
          (_forwardReach, 5),
        ], maximumDurationS: 60),
      );
      await startByHand(tester, body);
      body.wait(760);
      await tester.pump();
      expect(
        speaker.spoken.where(
          (String line) => line == SessionLines.endsUnlessMoving,
        ),
        hasLength(1),
      );
      // Someone who moves again gets the time to do so.
      body
        ..wait(200)
        ..raise(stepMs: 400);
      await tester.pump();
      expect(speaker.spoken, contains('One.'));
      expect(find.byType(MotionHeadline), findsOneWidget);
      body.wait(640);
      await tester.pump();
      expect(find.text('Next: Forward reaches'), findsOneWidget);
    });
  });

  group('MotionCoachPreferences', () {
    test('persists toggles and defaults to everything on', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final MotionCoachPreferences preferences = MotionCoachPreferences();
      await preferences.load();

      expect(preferences.speechEnabled, isTrue);
      expect(preferences.hapticsEnabled, isTrue);
      expect(preferences.startsAutomatically, isFalse);
      expect(preferences.wasAutoStartOffered, isFalse);
      expect(preferences.isIntroduced, isFalse);

      await preferences.setSpeechEnabled(false);
      await preferences.setHapticsEnabled(false);
      await preferences.setStartsAutomatically(true);
      await preferences.setAutoStartOffered();
      await preferences.setIntroduced();

      final MotionCoachPreferences reloaded = MotionCoachPreferences();
      await reloaded.load();
      expect(reloaded.speechEnabled, isFalse);
      expect(reloaded.hapticsEnabled, isFalse);
      expect(reloaded.startsAutomatically, isTrue);
      expect(reloaded.wasAutoStartOffered, isTrue);
      expect(reloaded.isIntroduced, isTrue);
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

/// An exercise and its target count.
typedef _Step = (String, int);

RoutineDefinition _routine(List<_Step> steps, {double maximumDurationS = 600}) {
  return RoutineDefinition(
    routineId: 'test_routine',
    routineVersion: 1,
    displayName: 'Test routine',
    steps: <RoutineStepDefinition>[
      for (final (String exerciseId, int target) in steps)
        RoutineStepDefinition(
          exerciseId: exerciseId,
          targetRepetitions: target,
          maximumDurationS: maximumDurationS,
        ),
    ],
  );
}
