import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/figure/motion_figure.dart'
    show FigurePhase;
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_live_cue.dart';
import 'package:parkiwell/motion_coach/motion_session_message.dart';
import 'package:parkiwell/motion_coach/motion_session_panel.dart';
import 'package:parkiwell/motion_coach/motion_session_words.dart';
import 'package:parkiwell/theme/app_theme.dart';

import 'real_font.dart';

/// Follows a headline on a clock of its own.
class _Person {
  _Person([MotionExerciseDefinition exercise = seatedArmRaiseExercise])
    : cue = MotionLiveCue(exercise);

  final MotionLiveCue cue;
  int _now = 0;

  /// Stays in [phase] for [ms], seen in a frame every 50 ms.
  String stay(LiveExercisePhase phase, int ms) {
    for (int passed = 0; passed < ms; passed += 50) {
      _now += 50;
      cue.follow(LiveMotionState(phase: phase, fill: 0), _now);
    }
    return cue.text;
  }
}

const LiveExercisePhase _rest = LiveExercisePhase.rest;
const LiveExercisePhase _out = LiveExercisePhase.goingOut;
const LiveExercisePhase _top = LiveExercisePhase.atTop;
const LiveExercisePhase _back = LiveExercisePhase.comingBack;

void main() {
  group('the headline of a movement', () {
    test('says each half while it happens', () {
      final _Person person = _Person();
      expect(person.stay(_rest, 3000), 'Raise your arms');
      expect(person.stay(_out, 1500), 'Raise your arms');
      expect(person.stay(_top, 1000), 'Lower your arms');
      expect(person.cue.half, FigurePhase.comingBack);
      expect(person.stay(_back, 1500), 'Lower your arms');
      expect(person.stay(_rest, 1000), 'Raise your arms');
    });

    test('stays long enough to be read', () {
      final _Person person = _Person()..stay(_rest, 1000);
      expect(person.stay(_top, 100), 'Lower your arms');
      expect(person.stay(_rest, 600), 'Lower your arms');
      expect(person.stay(_rest, 300), 'Raise your arms');
    });

    test('does not change while nobody can tell where the person is', () {
      final _Person person = _Person()
        ..stay(_rest, 1000)
        ..stay(_top, 1000);
      expect(person.stay(LiveExercisePhase.unknown, 5000), 'Lower your arms');
    });

    test('names the other side after one side', () {
      final _Person person = _Person(standingHipFlexionExercise);
      expect(person.stay(_rest, 500), 'Lift one knee');
      person.cue.count(seconds: 5, side: 'right');
      expect(person.stay(_rest, 500), 'Lift the other knee');
      person.cue.count(seconds: 5, side: 'left');
      expect(person.cue.text, 'Lift the other knee');
    });

    test('holds still for someone who moves fast', () {
      final _Person person = _Person()..cue.count(seconds: 2.9);
      expect(person.stay(_rest, 500), 'Raise and lower your arms');
      expect(person.stay(_top, 1000), 'Raise and lower your arms');
      expect(person.cue.half, FigurePhase.goingOut);
      // A pace at the limit does not switch the words back and forth.
      person.cue.count(seconds: 3.4);
      expect(person.cue.text, 'Raise and lower your arms');
      person.cue.count(seconds: 3.6);
      expect(person.stay(_top, 1000), 'Lower your arms');
    });
  });

  group('a suggestion', () {
    test('is shown for five seconds of rest', () {
      final _Person person = _Person()..stay(_rest, 1000);
      final List<String> said = person.cue.take(
        const LiveExerciseCue(ExerciseCueKind.straighterElbows),
      );
      expect(said, <String>[
        'Keep your arms a little straighter, if comfortable.',
      ]);
      expect(person.cue.isSuggestion, isTrue);
      expect(person.stay(_rest, 4900), said.single);
      expect(person.stay(_rest, 200), 'Raise your arms');
      expect(person.cue.isSuggestion, isFalse);
    });

    test('ends when the next movement begins', () {
      final _Person person = _Person()..stay(_rest, 1000);
      person.cue.take(const LiveExerciseCue(ExerciseCueKind.slowerPace));
      person.stay(_rest, 1000);
      expect(person.stay(_out, 100), 'Raise your arms');
    });

    test('stays readable when that movement begins at once', () {
      final _Person person = _Person()..stay(_rest, 1000);
      person.cue.take(const LiveExerciseCue(ExerciseCueKind.slowerPace));
      expect(person.stay(_out, 600), startsWith('Move a little slower'));
      expect(person.stay(_out, 300), 'Raise your arms');
    });

    test('about the way back is shown on the way back only', () {
      final _Person person = _Person()
        ..stay(_rest, 1000)
        ..stay(_top, 8000);
      expect(
        person.cue.take(const LiveExerciseCue(ExerciseCueKind.returnToStart)),
        <String>["Lower your arms when you're ready."],
      );
      expect(person.stay(_back, 1000), "Lower your arms when you're ready.");
      expect(person.stay(_rest, 1000), 'Raise your arms');
    });

    test('is given once, unless it explains why nothing was counted', () {
      final MotionLiveCue cue = MotionLiveCue(seatedArmRaiseExercise);
      expect(
        cue.take(const LiveExerciseCue(ExerciseCueKind.amplitude)),
        hasLength(1),
      );
      expect(
        cue.take(const LiveExerciseCue(ExerciseCueKind.amplitude)),
        isEmpty,
      );
      for (int time = 0; time < 5; time += 1) {
        expect(
          cue.take(const LiveExerciseCue(ExerciseCueKind.differentMovement)),
          hasLength(1),
        );
      }
    });

    test(
      'for a small movement asks for more once and explains three times',
      () {
        final MotionLiveCue cue = MotionLiveCue(seatedArmRaiseExercise);
        const String more = 'Raise your arms a little higher, if comfortable.';
        expect(
          cue.take(const LiveExerciseCue(ExerciseCueKind.tooSmall)),
          <String>[SessionLines.tooSmall, more],
        );
        expect(cue.text, more);
        for (int time = 0; time < 2; time += 1) {
          expect(
            cue.take(const LiveExerciseCue(ExerciseCueKind.tooSmall)),
            <String>[SessionLines.tooSmall],
          );
          expect(cue.text, SessionLines.tooSmall);
        }
        cue.count(seconds: 5, side: 'both');
        expect(
          cue.take(const LiveExerciseCue(ExerciseCueKind.tooSmall)),
          isEmpty,
        );
        expect(cue.isSuggestion, isFalse);
        // The same request has another reason after a counted repetition.
        expect(
          cue.take(const LiveExerciseCue(ExerciseCueKind.amplitude)),
          isEmpty,
        );
      },
    );

    test('for a small movement does not repeat what was asked before', () {
      final MotionLiveCue cue = MotionLiveCue(seatedArmRaiseExercise)
        ..take(const LiveExerciseCue(ExerciseCueKind.amplitude));
      expect(
        cue.take(const LiveExerciseCue(ExerciseCueKind.tooSmall)),
        <String>[SessionLines.tooSmall],
      );
    });

    test('ends with a pause', () {
      final _Person person = _Person()
        ..stay(_rest, 1000)
        ..stay(_top, 1000);
      person.cue
        ..take(const LiveExerciseCue(ExerciseCueKind.returnToStart))
        ..interrupt();
      expect(person.cue.text, 'Raise your arms');
    });

    test('is followed by praise for what it was about', () {
      final MotionLiveCue cue = MotionLiveCue(seatedArmRaiseExercise);
      expect(
        cue.take(
          const LiveExerciseCue(
            ExerciseCueKind.positive,
            praise: ExercisePraise.smoother,
          ),
        ),
        <String>['That one was smoother.'],
      );
      expect(cue.isPraise, isTrue);
    });
  });

  group('the words', () {
    test('leave every request for more effort to the person', () {
      const Set<ExerciseCueKind> asksForNothingMore = <ExerciseCueKind>{
        ExerciseCueKind.returnToStart,
        ExerciseCueKind.readyToStart,
        ExerciseCueKind.smallerRange,
        // It names the exercise, for someone who did another one.
        ExerciseCueKind.differentMovement,
      };
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        for (final ExerciseCueKind kind in promptsOf(exercise)) {
          if (asksForNothingMore.contains(kind)) continue;
          expect(
            promptFor(kind, exercise),
            contains('if comfortable'),
            reason: '${exercise.exerciseId}: ${kind.code}',
          );
        }
      }
    });

    test('are short, plain, and safe', () {
      final Set<String> lines = <String>{
        for (final ExercisePraise praise in ExercisePraise.values)
          praiseFor(praise),
        for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
          for (final ExerciseCueKind kind in promptsOf(exercise))
            promptFor(kind, exercise),
      };
      for (final String line in lines) {
        expect(line.split(' ').length, lessThanOrEqualTo(12), reason: line);
        expect(line, isNot(matches('[—–;]')));
        expect(
          line.toLowerCase(),
          isNot(matches('tremor|balance on|let go|as far as|harder')),
        );
      }
    });

    test('never ask anyone to step backward', () {
      final RegExp backward = RegExp('step back|move back|back up|walk back');
      for (final String line in <String>[
        ...FramingLines.all,
        for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
          ...<String?>[exercise.setupHint, exercise.framing].nonNulls,
      ]) {
        expect(line.toLowerCase(), isNot(matches(backward)));
      }
    });

    test('have a line of its own for everything that turns in one place', () {
      final List<String> lines = <String>[
        for (final MotionExerciseDefinition exercise in motionExerciseCatalog)
          bothWays(exercise),
      ];
      expect(lines, isNot(contains('')));
      for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
        expect(bothWays(exercise), isNot(exercise.goingOut));
      }
    });
  });

  group('across the room', () {
    setUpAll(loadAppFont);

    /// The size of the letters of [text] as a headline on a page of [size].
    Future<double> letters(
      WidgetTester tester,
      String text,
      Size size, {
      MotionMessageTone tone = MotionMessageTone.instruction,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: MotionLiveLayout(
            picture: const SizedBox.expand(),
            headline: MotionHeadline(MotionMessage(text, tone: tone)),
            status: const SizedBox(),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester
          .widget<Text>(
            find.descendant(
              of: find.byType(MotionHeadline),
              matching: find.byType(Text),
            ),
          )
          .style!
          .fontSize!;
    }

    testWidgets('the words for a movement are large', (tester) async {
      for (final MotionExerciseDefinition exercise in measurableExercises) {
        for (final String text in <String>[
          exercise.goingOut,
          exercise.goingOutOther,
          exercise.comingBack,
          bothWays(exercise),
        ]) {
          expect(
            await letters(tester, text, const Size(402, 874)),
            greaterThanOrEqualTo(40),
            reason: text,
          );
          expect(
            await letters(tester, text, const Size(874, 402)),
            greaterThanOrEqualTo(38),
            reason: text,
          );
        }
      }
    });

    testWidgets('no sentence is small', (tester) async {
      final Map<String, MotionMessageTone> all = <String, MotionMessageTone>{
        for (final String line in FramingLines.all)
          line: MotionMessageTone.lost,
        SessionLines.endsUnlessMoving: MotionMessageTone.notice,
        for (final MotionExerciseDefinition exercise in measurableExercises)
          for (final ExerciseCueKind kind in promptsOf(exercise))
            promptFor(kind, exercise): MotionMessageTone.suggestion,
        SessionLines.tooSmall: MotionMessageTone.suggestion,
      };
      for (final MapEntry<String, MotionMessageTone>(key: text, value: tone)
          in all.entries) {
        for (final (Size size, double least) in const <(Size, double)>[
          (Size(402, 874), 32),
          (Size(874, 402), 32),
          (Size(320, 568), 20),
        ]) {
          expect(
            await letters(tester, text, size, tone: tone),
            greaterThanOrEqualTo(least),
            reason: '$size: $text',
          );
        }
      }
    });
  });

  testWidgets('a screen reader says a suggestion, unless the coach does', (
    tester,
  ) async {
    Future<bool> isAnnounced(MotionMessageTone tone, {bool? aloud}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: MotionSpokenAloud(
            isOn: aloud ?? false,
            child: MotionHeadline(MotionMessage('Sit tall.', tone: tone)),
          ),
        ),
      );
      return tester
          .getSemantics(find.bySemanticsLabel('Sit tall.'))
          .flagsCollection
          .isLiveRegion;
    }

    expect(await isAnnounced(MotionMessageTone.suggestion), isTrue);
    expect(await isAnnounced(MotionMessageTone.lost), isTrue);
    // These change with every half of a movement.
    expect(await isAnnounced(MotionMessageTone.instruction), isFalse);
    expect(
      await isAnnounced(MotionMessageTone.suggestion, aloud: true),
      isFalse,
    );
  });
}
