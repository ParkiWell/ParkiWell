import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/figure/figure_specs.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_catalog.dart';
import 'package:parkiwell/services/practice_suggestion.dart'
    show suggestedExercises;
import 'package:parkiwell/services/practice_week.dart'
    show motionSessionIdPrefix;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('motion exercise catalog', () {
    test('the coach does not offer what the phone cannot measure', () {
      final Set<String> hidden = <String>{
        for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
          if (!measurableExercises.contains(exercise)) exercise.exerciseId,
      };
      expect(hidden, <String>{
        'standing_heel_raise',
        'standing_side_leg_raise',
        'seated_alternating_march',
        'seated_toe_lift',
      });
      expect(suggestedExercises.first, seatedArmRaiseExercise);
    });

    test('no routine has an exercise that is not counted', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      for (final MotionRoutineDescription routine in motionRoutineCatalog) {
        final List<RoutineStepDefinition> steps = (await library.loadRoutine(
          routine.routineAssetId,
        )).steps;
        expect(steps.length, greaterThan(1));
        for (final RoutineStepDefinition step in steps) {
          expect(
            motionExerciseById(step.exerciseId).isMeasurable,
            isTrue,
            reason: '${routine.title}: ${step.exerciseId}',
          );
        }
      }
    });

    test('covers every exercise the engine implements, exactly once', () {
      final Set<String> catalogIds = <String>{
        for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
          exercise.exerciseId,
      };

      expect(catalogIds, hasLength(motionExerciseCatalog.length));
      expect(catalogIds, exerciseRegistry.keys.toSet());
    });

    test('names an engine specification and readable copy for each entry', () {
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        expect(exercise.engineSpec.exerciseId, exercise.exerciseId);
        expect(exercise.title, isNotEmpty);
        for (final String sentence in <String>[
          exercise.start,
          exercise.movement,
          exercise.finish,
          exercise.counts,
          exercise.setupHint,
        ]) {
          expect(sentence, endsWith('.'));
        }
        // A session shows these to someone who stands far from the phone.
        for (final String words in <String>[
          exercise.goingOut,
          exercise.goingOutOther,
          exercise.comingBack,
        ]) {
          expect(words.split(' ').length, lessThanOrEqualTo(7));
          expect(words, isNot(endsWith('.')));
        }
        // The other side has words of its own where the sides take turns.
        expect(
          exercise.goingOutOther != exercise.goingOut,
          figureSpecs[exercise.exerciseId]!.alternates,
          reason: exercise.exerciseId,
        );
        expect(
          exercise.maximumRecordingRepetitions,
          greaterThanOrEqualTo(exercise.minimumRecordingRepetitions),
        );
      }
    });

    test('asks the person to keep in view what the engine needs', () {
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        final String? line = exercise.framing;
        if (exercise.isMeasurable) expect(line, isNotNull);
        if (line == null) continue;
        final Set<MotionBodyPart> needed = <MotionBodyPart>{
          for (final int index in framingLandmarksFor(exercise.engineSpec))
            MotionBodyPart.ofLandmark(index),
        };
        expect(line, contains('head'));
        // Whatever is between two named parts is in view as well.
        if (needed.contains(MotionBodyPart.hands)) {
          expect(line, contains('upper body, and both hands'));
          continue;
        }
        final MotionBodyPart lowest = <MotionBodyPart>[
          MotionBodyPart.feet,
          MotionBodyPart.knees,
          MotionBodyPart.hips,
        ].firstWhere(needed.contains, orElse: () => MotionBodyPart.hips);
        expect(line, contains(lowest.name), reason: exercise.exerciseId);
        if (lowest == MotionBodyPart.hips) {
          expect(line, isNot(anyOf(contains('knees'), contains('feet'))));
        }
      }
    });

    test('names the chair or the support that the figure shows', () {
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        final bool sits =
            figureSpecs[exercise.exerciseId]!.prop == FigureProp.seat;
        expect(exercise.equipment == MotionEquipment.chair, sits);
        expect(
          exercise.instructions.contains('stable support'),
          exercise.equipment == MotionEquipment.support,
        );
      }
    });

    test('offers a clip only where it shows the exercise well', () {
      expect(
        <String>[
          for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
            if (exercise.demoVideoAsset != null) exercise.shortTitle,
        ],
        <String>[
          'Arm raises',
          'Forward reaches',
          'Elbow bends',
          'Sit to stand',
        ],
      );
    });

    test('posture agrees with the engine specification', () {
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        final ExercisePosture expected =
            exercise.posture == MotionExercisePosture.seated
            ? ExercisePosture.seated
            : ExercisePosture.standing;
        expect(exercise.engineSpec.posture, expected);
      }
    });

    test('video segments are unique and well formed where present', () {
      final Set<String> segmentIds = <String>{};
      int withVideo = 0;

      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        final MotionExerciseVideoSegment? segment = exercise.videoSegment;
        if (segment == null) continue;
        withVideo += 1;
        expect(segmentIds.add(segment.segmentId), isTrue);
        expect(segment.videoId, matches(RegExp(r'^[A-Za-z0-9_-]{11}$')));
        expect(segment.startSeconds, greaterThanOrEqualTo(0));
        expect(segment.endSeconds, greaterThan(segment.startSeconds));
        expect(
          segment.sourceReviewDate,
          matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
        );
      }

      expect(withVideo, 1);
    });

    test('maps the Sit n Fit video to the arm raise definition', () {
      final MotionExerciseDefinition? exercise = motionExerciseForVideo(
        'AZV3_NfcpVs',
      );

      expect(exercise, same(seatedArmRaiseExercise));
      expect(exercise!.videoSegment!.demoDurationSeconds, 23);
      expect(exercise.videoSegment!.demoTimeRangeLabel, '0:32–0:55');
      expect(exercise.videoSegment!.demonstrationRepetitions, 3);
      expect(exercise.recordingRepetitionLabel, '3 to 5');
      expect(exercise.clinicalStatus, MotionExerciseClinicalStatus.development);
      expect(motionExerciseForVideo('QbWyxn8XE-I'), isNull);
      expect(motionExerciseForVideo(null), isNull);
    });

    test('looks exercises up by their engine id', () {
      expect(motionExerciseById('sit_to_stand'), same(sitToStandExercise));
      expect(() => motionExerciseById('not_an_exercise'), throwsArgumentError);
      // A record of a newer version of the app can name one.
      expect(findMotionExercise('not_an_exercise'), isNull);
      expect(exerciseName('not_an_exercise'), 'not an exercise');
    });

    test('builds an official bounded YouTube embed URL', () {
      final Uri uri = sitNFitArmRaiseSegment.youtubeEmbedUri(demoOnly: true);

      expect(uri.scheme, 'https');
      expect(uri.host, 'www.youtube-nocookie.com');
      expect(uri.path, '/embed/AZV3_NfcpVs');
      expect(uri.queryParameters['playsinline'], '1');
      expect(uri.queryParameters['controls'], '1');
      expect(uri.queryParameters['start'], '32');
      expect(uri.queryParameters['end'], '55');
      expect(youTubeEmbeddedPlayerHeaders, <String, String>{
        'Referer': 'https://com.parkiwell.app',
      });
    });

    test('builds a timestamped external watch URL', () {
      final Uri uri = sitNFitArmRaiseSegment.youtubeWatchUri(demoOnly: true);

      expect(uri.path, '/watch');
      expect(uri.queryParameters['v'], 'AZV3_NfcpVs');
      expect(uri.queryParameters['t'], '32s');
    });

    test('every catalog exercise has a reference for its main angle', () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        final Map<String, Object?> json = await library.templateFor(
          exercise.exerciseId,
        );
        // Angles from another coordinate space are not comparable with what
        // the device produces.
        expect(
          (json['pose_contract']! as Map<String, Object?>)['coordinate_space'],
          'mediapipe_world_3d',
        );
        final ReferenceMotion reference = ReferenceMotion.fromTemplate(json);
        expect(reference.exerciseId, exercise.exerciseId);
        expect(reference.primarySignal, exercise.engineSpec.primarySignal);
        expect(reference.romDeg, greaterThan(0));
        expect(reference.tempoS, greaterThan(0));
      }
    });
  });

  test('groups exercises by the body area that does the work', () {
    final Map<MotionBodyArea, Set<String>> areas =
        <MotionBodyArea, Set<String>>{};
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      areas
          .putIfAbsent(exercise.bodyArea, () => <String>{})
          .add(exercise.shortTitle);
    }
    expect(areas, <MotionBodyArea, Set<String>>{
      MotionBodyArea.arms: <String>{
        'Arm raises',
        'Forward reaches',
        'Elbow bends',
        'Chest presses',
      },
      MotionBodyArea.upperBody: <String>{'Side leans', 'Upper-body turns'},
      MotionBodyArea.legs: <String>{
        'Marching',
        'Knee extensions',
        'Sit to stand',
        'Knee raises',
        'Leg curls',
        'Side leg raises',
        'Backward leg reaches',
        'Shallow knee bends',
      },
      MotionBodyArea.feet: <String>{'Heel raises', 'Toe lifts'},
    });
  });

  test('says what the camera can do from the reference data', () async {
    final MotionReferenceLibrary library = MotionReferenceLibrary();
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      final ReferenceMotion reference = ReferenceMotion.fromTemplate(
        await library.templateFor(exercise.exerciseId),
      );
      expect(
        hasMeasuredReference(exercise.exerciseId),
        reference.isMeasured,
        reason: exercise.exerciseId,
      );
      expect(
        exercise.cameraFeedback,
        !measurableExercises.contains(exercise)
            ? MotionCameraFeedback.none
            : reference.isMeasured
            ? MotionCameraFeedback.compares
            : MotionCameraFeedback.approximate,
      );
    }
  });

  test('gives each exercise its own id for practice without the camera', () {
    // The server and older versions accept at most 32 characters.
    final Set<String> ids = <String>{
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
        '$motionSessionIdPrefix${manualExerciseId(exercise)}',
    };
    expect(ids, hasLength(motionExerciseCatalog.length));
    for (final String id in ids) {
      expect(id.length, lessThanOrEqualTo(32));
      // A measured session has a hash with another prefix.
      expect(id, startsWith('motion:manual:'));
    }
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      expect(
        manualExerciseFor('motion:${manualExerciseId(exercise)}'),
        same(exercise),
      );
    }
    expect(manualExerciseFor('motion:seated_foundation_v1'), isNull);
  });

  test('states the length of each routine as its steps add up', () async {
    final MotionReferenceLibrary library = MotionReferenceLibrary();
    final Map<String, double> seconds = <String, double>{
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
        exercise.exerciseId: ReferenceMotion.fromTemplate(
          await library.templateFor(exercise.exerciseId),
        ).durationS,
    };
    for (final MotionRoutineDescription routine in motionRoutineCatalog) {
      expect(
        routine.approximateMinutes,
        estimatedRoutineMinutes(
          await library.loadRoutine(routine.routineAssetId),
          (String id) => seconds[id]!,
        ),
        reason: routine.title,
      );
    }
  });

  test(
    'gives every step three minutes without a longer stated length',
    () async {
      final MotionReferenceLibrary library = MotionReferenceLibrary();
      RoutineDefinition limited(RoutineDefinition routine, double seconds) =>
          RoutineDefinition(
            routineId: routine.routineId,
            routineVersion: routine.routineVersion,
            displayName: routine.displayName,
            steps: <RoutineStepDefinition>[
              for (final RoutineStepDefinition step in routine.steps)
                RoutineStepDefinition(
                  exerciseId: step.exerciseId,
                  targetRepetitions: step.targetRepetitions,
                  maximumDurationS: seconds,
                  restDurationS: step.restDurationS,
                ),
            ],
          );
      for (final MotionRoutineDescription description in motionRoutineCatalog) {
        final String id = description.routineAssetId;
        // The file also holds the steps that are left out without the camera.
        final RoutineDefinition stored = RoutineDefinition.fromJson(
          jsonDecode(
                await rootBundle.loadString('assets/motion/routines/$id.json'),
              )
              as Map<String, Object?>,
        );
        expect(
          stored.steps.map(
            (RoutineStepDefinition step) => step.maximumDurationS,
          ),
          everyElement(180),
          reason: id,
        );
        final RoutineDefinition routine = await library.loadRoutine(id);
        for (final double limit in const <double>[1, 3600]) {
          expect(
            estimatedRoutineMinutes(limited(routine, limit), (_) => 4),
            estimatedRoutineMinutes(routine, (_) => 4),
            reason: '$id with a limit of $limit seconds',
          );
        }
      }
    },
  );

  test('history shows the short name of an exercise', () {
    for (final (String stored, String shown) in const <(String, String)>[
      ('Motion coach: Seated bilateral arm raise', 'Arm raises'),
      ('Motion coach: Arm raises', 'Arm raises'),
      // Earlier versions stored the short name in the singular.
      ('Motion coach: Arm raise', 'Arm raises'),
      ('Motion Coach: Seated foundation', 'Seated foundation'),
      ('Seated bilateral arm raise', 'Arm raises'),
      ('An exercise that was removed', 'An exercise that was removed'),
    ]) {
      expect(motionSessionTitle(stored), shown);
    }
  });
}
