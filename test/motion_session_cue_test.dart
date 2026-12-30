import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_session_cue.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';

/// Every sentence the engine can send while [spec] is coached.
List<LiveExerciseCue> _cuesOf(ExerciseSpec spec) {
  final ExerciseWording wording = wordingFor(spec.exerciseId);
  LiveExerciseCue fix(ExerciseCueKind kind, String text) =>
      LiveExerciseCue(kind: kind, text: text, isCorrective: true);
  LiveExerciseCue say(ExerciseCueKind kind, String text) =>
      LiveExerciseCue(kind: kind, text: text, isCorrective: false);
  return <LiveExerciseCue>[
    fix(ExerciseCueKind.amplitude, spec.cues.amplitude),
    fix(ExerciseCueKind.tempo, spec.cues.tempo),
    fix(ExerciseCueKind.smoothness, spec.cues.smoothness),
    fix(
      ExerciseCueKind.slowerPace,
      'Move a little slower on the next repetition.',
    ),
    fix(ExerciseCueKind.slowerPace, 'Try that again, a little slower.'),
    fix(ExerciseCueKind.symmetry, 'Move both sides evenly, if comfortable.'),
    fix(
      ExerciseCueKind.alternation,
      'Use your other side for the next repetition.',
    ),
    fix(
      ExerciseCueKind.returnToStart,
      "When you're ready, return to the starting position.",
    ),
    fix(ExerciseCueKind.bothSides, wording.bothSidesCue),
    fix(ExerciseCueKind.sideLean, 'Sit tall as you move.'),
    fix(ExerciseCueKind.sideLean, 'Hold your support and stay tall.'),
    fix(
      ExerciseCueKind.straighterElbows,
      'Keep your arms a little straighter, if comfortable.',
    ),
    fix(
      ExerciseCueKind.straighterKnee,
      'Keep the lifted leg a little straighter, if comfortable.',
    ),
    fix(ExerciseCueKind.smallerRange, 'Keep the bend small and easy.'),
    fix(ExerciseCueKind.differentMovement, wording.expectedCue),
    say(ExerciseCueKind.readyToStart, "Whenever you're ready, start gently."),
    say(ExerciseCueKind.positive, spec.cues.positive),
    say(ExerciseCueKind.positive, 'Your largest range of motion this session.'),
    say(ExerciseCueKind.positive, neutralEncouragement),
  ];
}

void main() {
  test('covers every kind of cue the engine has', () {
    final Set<ExerciseCueKind> kinds = <ExerciseCueKind>{
      for (final LiveExerciseCue cue in _cuesOf(
        seatedArmRaiseExercise.engineSpec,
      ))
        cue.kind,
    };
    expect(kinds, ExerciseCueKind.values.toSet());
  });

  test('every cue of every exercise fits six words on screen', () {
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      for (final LiveExerciseCue cue in _cuesOf(exercise.engineSpec)) {
        final String text = MotionMessage.fromCue(cue).text;
        expect(
          text.split(' ').length,
          lessThanOrEqualTo(maximumCueWords),
          reason: '${exercise.exerciseId}: $text',
        );
      }
    }
  });

  test("keeps the engine's sentence when it is short, and always says it", () {
    final MotionMessage short = MotionMessage.fromCue(
      const LiveExerciseCue(
        kind: ExerciseCueKind.sideLean,
        text: 'Sit tall as you move.',
        isCorrective: true,
      ),
    );
    expect(short.text, 'Sit tall as you move.');
    final MotionMessage long = MotionMessage.fromCue(
      const LiveExerciseCue(
        kind: ExerciseCueKind.straighterElbows,
        text: 'Keep your arms a little straighter, if comfortable.',
        isCorrective: true,
      ),
    );
    expect(long.text, 'Straighten your arms, if comfortable');
    expect(long.spoken, 'Keep your arms a little straighter, if comfortable.');
  });

  test('says that a different movement was not counted', () {
    final MotionMessage message = MotionMessage.fromCue(
      const LiveExerciseCue(
        kind: ExerciseCueKind.differentMovement,
        text: 'Raise both arms to the side.',
        isCorrective: true,
      ),
    );
    expect(message.text, 'Raise both arms to the side.');
    expect(message.detail, "That repetition wasn't counted.");
    expect(message.tone, MotionMessageTone.adjust);
  });

  test('praise and correction differ by sign as well as by color', () {
    for (final LiveExerciseCue cue in _cuesOf(
      seatedArmRaiseExercise.engineSpec,
    )) {
      final MotionMessage message = MotionMessage.fromCue(cue);
      final bool praise = message.tone == MotionMessageTone.praise;
      expect(message.icon == AppIcons.check, praise, reason: cue.text);
      if (cue.isCorrective) {
        expect(message.tone, MotionMessageTone.adjust);
        expect(message.icon, isNotNull);
      }
    }
    // This one is sent for a movement that did not earn praise.
    expect(
      MotionMessage.fromCue(
        const LiveExerciseCue(
          kind: ExerciseCueKind.positive,
          text: neutralEncouragement,
          isCorrective: false,
        ),
      ).tone,
      MotionMessageTone.notice,
    );
  });

  testWidgets('a band reads its message and detail as one live region', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: const Center(
          child: SizedBox(
            width: 320,
            height: 100,
            child: MotionMessageBand(
              message: MotionMessage(
                tone: MotionMessageTone.adjust,
                icon: AppIcons.refresh,
                text: 'Raise both arms to the side.',
                detail: "That repetition wasn't counted.",
                spoken: 'Raise both arms to the side.',
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(
        "Raise both arms to the side. That repetition wasn't counted.",
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
