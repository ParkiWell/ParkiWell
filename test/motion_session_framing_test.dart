import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_routine_controller.dart';
import 'package:parkiwell/motion_coach/motion_session_framing.dart';
import 'package:parkiwell/motion_coach/motion_session_launcher.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_theme.dart';

import 'motion_pose_fixtures.dart';
import 'real_font.dart';

/// A person whose hands the camera misses at height [y] of the picture.
MotionPoseSample _withoutHands(double y, int timestampMs, {int people = 1}) {
  final MotionPoseSample whole = armRaiseSample(10, timestampMs);
  return MotionPoseSample(
    detection: MotionPoseDetection(
      timestampMs: timestampMs,
      normalizedLandmarks: <MotionPoseLandmark>[
        for (final (int index, MotionPoseLandmark mark)
            in whole.detection.normalizedLandmarks!.indexed)
          index == 15 || index == 16
              ? MotionPoseLandmark(
                  x: 0.3,
                  y: y,
                  z: 0,
                  visibility: 0.1,
                  presence: 0.1,
                )
              : mark,
      ],
      worldLandmarks: whole.detection.worldLandmarks,
      inferenceMs: 8,
      poseCount: people,
    ),
    frameWidth: 480,
    frameHeight: 640,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MotionReferenceLibrary library = MotionReferenceLibrary();

  setUpAll(() async {
    await loadAppFont();
    await library.templateFor(seatedArmRaiseExercise.exerciseId);
  });

  (String, String?) wordsFor(double y, {int people = 1}) {
    final MotionRoutineController controller = MotionRoutineController(
      routine: singleExerciseRoutine(seatedArmRaiseExercise),
      library: library,
    );
    addTearDown(controller.dispose);
    for (int t = 0; t < 12000; t += 60) {
      controller.handleSample(_withoutHands(y, t, people: people));
    }
    expect(controller.isFramingStuck, isTrue);
    return (
      framingMessage(controller, seatedArmRaiseExercise).text,
      framingHelp(controller),
    );
  }

  test('a second person sees where to stand', () {
    final (String text, String? help) = wordsFor(0.4, people: 2);
    expect(text, 'Stay in the middle');
    expect(help, 'If someone is helping you, they can stand beside you.');
  });

  test('a covered hand asks for light, and a cut-off one for distance', () {
    final (String, String?) covered = wordsFor(0.6);
    expect(covered.$1, "The camera can't see your hands clearly");
    expect(covered.$2, contains('light'));
    // Just below the picture, within the tolerance of the framing check.
    final (String text, String? help) = wordsFor(1.03);
    expect(text, 'Move farther from the phone to show your hands');
    expect(help, 'You can also move the phone farther away.');
  });

  test('someone who bends their elbows does not need their feet', () async {
    await library.templateFor(seatedElbowFlexionExercise.exerciseId);
    final MotionRoutineController controller = MotionRoutineController(
      routine: singleExerciseRoutine(seatedElbowFlexionExercise),
      library: library,
    );
    addTearDown(controller.dispose);
    int time = 0;
    // The model guesses where feet outside the picture are.
    MotionPoseSample guessing(MotionPoseSample sample) => MotionPoseSample(
      detection: MotionPoseDetection(
        timestampMs: sample.detection.timestampMs,
        normalizedLandmarks: <MotionPoseLandmark>[
          for (final (int index, MotionPoseLandmark mark)
              in sample.detection.normalizedLandmarks!.indexed)
            index < 25
                ? mark
                : MotionPoseLandmark(
                    x: 0.5,
                    y: 1.2 + (time % 180) / 600,
                    z: 0,
                    visibility: 0.1,
                    presence: 0.1,
                  ),
        ],
        worldLandmarks: sample.detection.worldLandmarks,
        inferenceMs: 8,
        poseCount: 1,
      ),
      frameWidth: 480,
      frameHeight: 640,
    );
    for (; time < 4000; time += 60) {
      controller.handleSample(guessing(armRaiseSample(10, time)));
    }
    expect(controller.isSettled, isTrue);
    for (; time < 16000; time += 60) {
      controller.handleSample(guessing(_withoutHands(1.2, time)));
    }
    expect(
      framingMessage(controller, seatedElbowFlexionExercise).text,
      'Move farther from the phone to show your hands',
    );
  });

  testWidgets('every hint fits beside the figure', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final List<String> hints = <String>[
      wordsFor(0.6).$2!,
      wordsFor(0.4, people: 2).$2!,
      'Use a well-lit room, and keep the phone steady.',
      'You can also tilt the phone down slightly.',
      'You can also move the phone farther away.',
    ];
    for (final Size size in const <Size>[
      Size(402, 874),
      Size(375, 667),
      Size(360, 740),
      Size(320, 568),
      Size(874, 402),
    ]) {
      tester.view.physicalSize = size;
      for (final double scale in <double>[1, 1.4, 3.1]) {
        for (final String hint in hints) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: AppTextScaler(TextScaler.linear(scale)),
                ),
                child: MotionLiveLayout(
                  picture: const SizedBox.expand(),
                  headline: const SizedBox(),
                  status: MotionStatus(
                    title: seatedArmRaiseExercise.shortTitle,
                    body: hint,
                    actions: <Widget>[
                      MotionCapsuleButton(
                        label: 'Skip exercise',
                        isPrimary: false,
                        onPressed: () {},
                      ),
                    ],
                  ),
                  figure: const SizedBox(),
                ),
              ),
            ),
          );
          final RenderParagraph words = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(hint),
              matching: find.byType(RichText),
            ),
          );
          final String reason = '"$hint" at $size and $scale';
          expect(tester.takeException(), isNull, reason: reason);
          expect(
            words.getMaxIntrinsicHeight(words.size.width),
            lessThanOrEqualTo(words.size.height),
            reason: reason,
          );
        }
      }
    }
  });
}
