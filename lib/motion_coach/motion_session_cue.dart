import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import 'motion_coach_layout.dart';

/// How a message reads from across a room, before its words do.
enum MotionMessageTone {
  /// Something went well: a teal band with a check.
  praise,

  /// Something to change: a white band with a sign for what to change.
  adjust,

  /// Neither: an outlined band.
  notice,

  /// The coach cannot see enough: an outlined band with a crossed-out eye.
  lost,
}

/// One short message on the session panel.
@immutable
class MotionMessage {
  const MotionMessage({
    required this.tone,
    required this.text,
    this.icon,
    this.detail,
    this.spoken,
  });

  /// The on-screen form of an engine cue.
  ///
  /// The engine writes full sentences for speech. A person 2 meters away
  /// can take in about seven words, so a longer sentence has a short form
  /// here, chosen by the cue's kind. The full sentence is still spoken.
  factory MotionMessage.fromCue(LiveExerciseCue cue) => MotionMessage(
    tone: switch (cue) {
      LiveExerciseCue(isCorrective: true) => MotionMessageTone.adjust,
      LiveExerciseCue(kind: ExerciseCueKind.readyToStart) =>
        MotionMessageTone.notice,
      // The engine sends this one when a movement did not earn praise.
      LiveExerciseCue(text: neutralEncouragement) => MotionMessageTone.notice,
      _ => MotionMessageTone.praise,
    },
    text: shortCueText(cue),
    icon: _iconFor(cue),
    detail: switch (cue.kind) {
      ExerciseCueKind.differentMovement => 'That repetition wasn’t counted.',
      ExerciseCueKind.amplitude => 'Only if comfortable.',
      _ => null,
    },
    spoken: cue.text,
  );

  final MotionMessageTone tone;
  final String text;
  final IconData? icon;

  /// A quieter second line for someone near the phone.
  final String? detail;

  /// What speech and screen readers say when it differs from [text].
  final String? spoken;
}

/// The sign beside a cue. Praise always has a check, and only praise has one.
IconData? _iconFor(LiveExerciseCue cue) => switch (cue.kind) {
  ExerciseCueKind.positive =>
    cue.text == neutralEncouragement ? null : AppIcons.check,
  ExerciseCueKind.readyToStart => null,
  ExerciseCueKind.amplitude => AppIcons.add,
  ExerciseCueKind.smallerRange => AppIcons.remove,
  ExerciseCueKind.tempo || ExerciseCueKind.slowerPace => AppIcons.clock,
  ExerciseCueKind.returnToStart => AppIcons.down,
  ExerciseCueKind.alternation ||
  ExerciseCueKind.differentMovement => AppIcons.refresh,
  _ => AppIcons.movement,
};

/// The engine's encouragement for a movement that did not earn praise.
const String neutralEncouragement = 'Keep going at your own pace.';

const int maximumCueWords = 7;

/// At most [maximumCueWords] words for [cue], with the engine's own sentence
/// kept whenever it is shorter than that.
String shortCueText(LiveExerciseCue cue) {
  if (cue.kind != ExerciseCueKind.amplitude &&
      _wordCount(cue.text) < maximumCueWords) {
    return cue.text;
  }
  return switch (cue.kind) {
    // The instruction stays, and the comfort reminder is on its own line.
    ExerciseCueKind.amplitude => cue.text.replaceFirst(', if comfortable.', ''),
    ExerciseCueKind.tempo => 'Keep a steady, comfortable pace',
    ExerciseCueKind.slowerPace => 'Try a slower pace',
    ExerciseCueKind.smoothness => 'Try one smooth, easy movement',
    ExerciseCueKind.symmetry => 'Match both sides, if comfortable',
    ExerciseCueKind.alternation => 'Now try the other side',
    ExerciseCueKind.returnToStart => 'Return to the starting position',
    ExerciseCueKind.bothSides => 'Move both sides together',
    ExerciseCueKind.sideLean => 'Stay tall as you move',
    ExerciseCueKind.straighterElbows => 'Straighten your arms, if comfortable',
    ExerciseCueKind.straighterKnee =>
      'Straighten the lifted leg, if comfortable',
    ExerciseCueKind.smallerRange => 'Keep the movement small and easy',
    ExerciseCueKind.differentMovement => _withoutLets(cue.text),
    ExerciseCueKind.readyToStart => 'Start gently when you’re ready',
    ExerciseCueKind.positive => 'Nice movement.',
  };
}

int _wordCount(String text) => text.trim().split(RegExp(r'\s+')).length;

/// "Let’s lift one leg to the side." becomes "Lift one leg to the side."
String _withoutLets(String text) {
  const String opening = 'Let’s ';
  if (!text.startsWith(opening)) return text;
  final String rest = text.substring(opening.length);
  return '${rest[0].toUpperCase()}${rest.substring(1)}';
}

/// Shows one [MotionMessage] in a band across the panel.
class MotionMessageBand extends StatelessWidget {
  const MotionMessageBand({super.key, required this.message});

  final MotionMessage message;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final (Color fill, Color ink) = switch (message.tone) {
      MotionMessageTone.praise => (motionFollow, motionNight),
      MotionMessageTone.adjust => (Colors.white, motionNight),
      MotionMessageTone.notice => (motionRaised, Colors.white),
      MotionMessageTone.lost => (motionNight, Colors.white),
    };
    final IconData? glyph = message.icon;
    final double size = motionHeadlineSize(context);
    final String? detail = message.detail;
    return Semantics(
      liveRegion: true,
      container: true,
      label: <String>[message.spoken ?? message.text, ?detail].join(' '),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: message.tone == MotionMessageTone.lost
                ? const BorderSide(color: Colors.white, width: 3)
                : BorderSide.none,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            children: <Widget>[
              if (glyph != null) ...<Widget>[
                _Sign(
                  glyph: glyph,
                  fill: ink,
                  ink: fill,
                  size: size * 1.4,
                  isRound: message.tone == MotionMessageTone.praise,
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Flexible(
                      child: MotionFittedText(
                        message.text,
                        maximumSize: size,
                        style: theme.headlineMedium!.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        // The band has a fixed height, so that nothing moves
                        // when a message comes or goes.
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.2),
                        style: theme.titleSmall!.copyWith(
                          color: ink.withValues(alpha: 0.86),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sign of a message on a solid shape. Praise is round and everything
/// else is square, so the two differ for someone who cannot tell the colors
/// apart.
class _Sign extends StatelessWidget {
  const _Sign({
    required this.glyph,
    required this.fill,
    required this.ink,
    required this.size,
    required this.isRound,
  });

  final IconData glyph;
  final Color fill;
  final Color ink;
  final double size;
  final bool isRound;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(isRound ? size : size * 0.28),
    ),
    child: SizedBox.square(
      dimension: size,
      child: Icon(
        glyph,
        color: ink,
        size: size * 0.6,
        // The font has one thin weight. The shadows make a stroke as heavy
        // as the words next to it.
        shadows: <Shadow>[
          for (final double shift in const <double>[-0.8, 0.8])
            Shadow(color: ink, offset: Offset(shift, 0)),
        ],
      ),
    ),
  );
}
