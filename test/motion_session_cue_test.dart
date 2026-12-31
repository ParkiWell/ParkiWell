import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_session_cue.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';

import 'real_font.dart';

/// Every sentence the engine can send while [spec] is coached.
List<LiveExerciseCue> _cuesOf(ExerciseSpec spec) {
  final ExerciseWording wording = wordingFor(spec.exerciseId);
  LiveExerciseCue fix(ExerciseCueKind kind, String text) =>
      LiveExerciseCue(kind: kind, text: text, isCorrective: true);
  LiveExerciseCue say(ExerciseCueKind kind, String text) =>
      LiveExerciseCue(kind: kind, text: text, isCorrective: false);
  return <LiveExerciseCue>[
    fix(ExerciseCueKind.amplitude, spec.cues.amplitude),
    fix(ExerciseCueKind.tooSmall, spec.cues.amplitude),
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

  test('every cue has one or two short words for across the room', () {
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      for (final LiveExerciseCue cue in _cuesOf(exercise.engineSpec)) {
        final String words = MotionMessage.fromCue(cue).words!;
        expect(words.split(' ').length, lessThanOrEqualTo(2), reason: words);
        expect(
          words.split(' ').every((String word) => word.length <= 8),
          isTrue,
          reason: words,
        );
      }
    }
  });

  testWidgets('those words are at least 64 points on an ordinary phone', (
    tester,
  ) async {
    await loadAppFont();
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Map<String, double> sizes = <String, double>{};
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      for (final LiveExerciseCue cue in _cuesOf(exercise.engineSpec)) {
        final MotionMessage message = MotionMessage.fromCue(cue);
        if (sizes.containsKey(message.words)) continue;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Align(
              alignment: Alignment.bottomCenter,
              child: MotionSessionPanel(
                headline: MotionMessageBand(message: message),
                status: const SizedBox(),
              ),
            ),
          ),
        );
        sizes[message.words!] = tester
            .widget<Text>(find.text(message.words!))
            .style!
            .fontSize!;
      }
    }
    expect(sizes, hasLength(greaterThan(15)));
    expect(
      sizes.entries.where((MapEntry<String, double> e) => e.value < 64),
      isEmpty,
    );
  });

  testWidgets('a request for more never loses its comfort condition', (
    tester,
  ) async {
    await loadAppFont();
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final Size size in const <Size>[
      Size(402, 874),
      Size(375, 667),
      Size(320, 568),
    ]) {
      tester.view.physicalSize = size;
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        for (final LiveExerciseCue cue in _cuesOf(exercise.engineSpec)) {
          if (!cue.text.contains('if comfortable')) continue;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme(),
              home: Align(
                alignment: Alignment.bottomCenter,
                child: MotionSessionPanel(
                  headline: MotionMessageBand(
                    message: MotionMessage.fromCue(cue),
                  ),
                  status: const SizedBox(),
                ),
              ),
            ),
          );
          final Finder condition = find.text('Only if comfortable.');
          expect(condition, findsOneWidget, reason: '$size: ${cue.text}');
          final Rect line = tester.getRect(condition);
          final Rect band = tester.getRect(find.byType(MotionMessageBand));
          expect(band.contains(line.topLeft), isTrue, reason: '$size');
          expect(band.contains(line.bottomRight), isTrue, reason: '$size');
          expect(tester.takeException(), isNull);
        }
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
    expect(long.text, 'Keep your arms a little straighter');
    expect(long.detail, 'Only if comfortable.');
    expect(long.spoken, 'Keep your arms a little straighter, if comfortable.');
  });

  test('reads whole sentences, and the comfort condition once', () {
    expect(
      MotionMessage.fromCue(
        LiveExerciseCue(
          kind: ExerciseCueKind.amplitude,
          text: seatedArmRaiseExercise.engineSpec.cues.amplitude,
          isCorrective: true,
        ),
      ).label,
      'Raise your arms a little higher, if comfortable.',
    );
    expect(
      const MotionMessage(
        tone: MotionMessageTone.adjust,
        text: 'Raise your arms a little higher',
        detail: onlyIfComfortable,
      ).label,
      'Raise your arms a little higher. Only if comfortable.',
    );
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
