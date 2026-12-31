import 'dart:math' as math;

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
    this.words,
    this.icon,
    this.detail,
    this.spoken,
  });

  /// The on-screen form of an engine cue.
  ///
  /// The engine writes full sentences for speech. From 2 to 3 meters away,
  /// one or two words can be read, and someone near the phone reads a short
  /// form of the sentence. The full sentence is still spoken.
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
    words: cueWords(cue),
    icon: _iconFor(cue),
    detail: switch (cue.kind) {
      ExerciseCueKind.differentMovement => "That repetition wasn't counted.",
      ExerciseCueKind.amplitude ||
      ExerciseCueKind.tooSmall ||
      ExerciseCueKind.symmetry ||
      ExerciseCueKind.straighterElbows ||
      ExerciseCueKind.straighterKnee => onlyIfComfortable,
      _ => null,
    },
    spoken: cue.text,
  );

  final MotionMessageTone tone;

  /// The message for someone near the phone.
  final String text;

  /// The same in one or two words for someone 2 to 3 meters away. Without
  /// them, [text] takes the whole space.
  final String? words;
  final IconData? icon;

  /// A quieter second line for someone near the phone. It can hold the condition
  /// of a suggestion, so it is shown whenever there is one word above it.
  final String? detail;

  /// What speech and screen readers say when it differs from [text].
  final String? spoken;

  String get sentence => spoken ?? text;

  /// What a screen reader says: [sentence] and then [detail], with the condition
  /// of a suggestion only once.
  String get label {
    final String? detail = this.detail;
    if (detail == null ||
        (detail == onlyIfComfortable && sentence.contains('if comfortable'))) {
      return sentence;
    }
    // Without a period, both would be read as one sentence.
    return '$sentence${sentence.endsWith('.') ? '' : '.'} $detail';
  }
}

/// The sign beside a cue. Praise always has a check, and only praise has one.
IconData? _iconFor(LiveExerciseCue cue) => switch (cue.kind) {
  ExerciseCueKind.positive =>
    cue.text == neutralEncouragement ? null : AppIcons.check,
  ExerciseCueKind.readyToStart => null,
  ExerciseCueKind.amplitude || ExerciseCueKind.tooSmall => AppIcons.add,
  ExerciseCueKind.smallerRange => AppIcons.remove,
  ExerciseCueKind.slowerPace => AppIcons.clock,
  ExerciseCueKind.returnToStart => AppIcons.down,
  ExerciseCueKind.alternation ||
  ExerciseCueKind.differentMovement => AppIcons.refresh,
  _ => AppIcons.movement,
};

/// The condition of a suggestion, on a line of its own.
const String onlyIfComfortable = 'Only if comfortable.';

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
    ExerciseCueKind.tooSmall => 'Move a little farther',
    ExerciseCueKind.slowerPace => 'Try a slower pace',
    ExerciseCueKind.smoothness => 'Try one smooth, easy movement',
    ExerciseCueKind.symmetry => 'Move both sides evenly',
    ExerciseCueKind.alternation => 'Now try the other side',
    ExerciseCueKind.returnToStart => 'Return to the starting position',
    ExerciseCueKind.bothSides => 'Move both sides together',
    ExerciseCueKind.sideLean => 'Stay tall as you move',
    ExerciseCueKind.straighterElbows => 'Keep your arms a little straighter',
    ExerciseCueKind.straighterKnee => 'Keep the lifted leg a little straighter',
    ExerciseCueKind.smallerRange => 'Keep the movement small and easy',
    ExerciseCueKind.differentMovement => cue.text,
    ExerciseCueKind.readyToStart => "Start gently when you're ready",
    ExerciseCueKind.positive => cue.text.replaceFirst(
      'Your largest',
      'Largest',
    ),
  };
}

/// One or two words for [cue] that can be read from 2 to 3 meters away.
String cueWords(LiveExerciseCue cue) => switch (cue.kind) {
  ExerciseCueKind.amplitude => _largerWords(cue.text),
  ExerciseCueKind.tooSmall => 'Farther',
  ExerciseCueKind.slowerPace => 'Slower',
  ExerciseCueKind.smoothness => 'Smooth',
  ExerciseCueKind.symmetry => 'Evenly',
  ExerciseCueKind.alternation => 'Other side',
  ExerciseCueKind.returnToStart => 'Return',
  ExerciseCueKind.bothSides => 'Both sides',
  ExerciseCueKind.sideLean => 'Stay tall',
  ExerciseCueKind.straighterElbows ||
  ExerciseCueKind.straighterKnee => 'Straight',
  ExerciseCueKind.smallerRange => 'Smaller',
  ExerciseCueKind.differentMovement => 'Not counted',
  ExerciseCueKind.readyToStart => 'Begin',
  ExerciseCueKind.positive => _praiseWords[cue.text] ?? 'Counted',
};

/// How to make a movement larger, in the word that its sentence uses.
String _largerWords(String text) {
  for (final String word in const <String>['higher', 'farther', 'taller']) {
    if (text.contains(word)) return word[0].toUpperCase() + word.substring(1);
  }
  return 'More';
}

/// What the ring and its marker mean. The first session says each of them
/// after a repetition, when the person has just seen it move.
const List<MotionMessage> motionPictureTips = <MotionMessage>[
  MotionMessage(
    tone: MotionMessageTone.notice,
    text: 'The ring shows how far you move',
    spoken:
        "The ring shows how far you move. The check mark is the guide's full "
        'range.',
  ),
  MotionMessage(
    tone: MotionMessageTone.notice,
    text: "The white marker shows the guide's pace",
    spoken: "The white marker shows the guide's pace.",
  ),
];

/// Said after the fewest repetitions that a report needs.
const MotionMessage motionMayStop = MotionMessage(
  tone: MotionMessageTone.notice,
  text: 'Stop here, or continue',
  spoken: 'You can stop here, or continue.',
);

/// Shown shortly before the time of an exercise is over.
const MotionMessage motionEndsSoon = MotionMessage(
  tone: MotionMessageTone.notice,
  icon: AppIcons.clock,
  words: 'Ending',
  text: 'This exercise will end soon',
);

const Map<String, String> _praiseWords = <String, String>{
  neutralEncouragement: 'Keep going',
  'Your range of motion increased.': 'More range',
  'Your pace was slower this time.': 'Slower pace',
  'That repetition was smoother.': 'Smoother',
  'Your upper body stayed upright.': 'Upright',
  'Your arms were straighter this time.': 'Straight',
  'Your largest range of motion this session.': 'Largest',
  "You reached the guide's full range.": 'Full range',
};

int _wordCount(String text) => text.trim().split(RegExp(r'\s+')).length;

/// Tells the messages under it that the coach says them aloud.
///
/// A screen reader then leaves them alone, because two voices at once cannot
/// be followed. Everything can still be read by touch.
class MotionSpokenAloud extends InheritedWidget {
  const MotionSpokenAloud({
    super.key,
    required this.isOn,
    required super.child,
  });

  final bool isOn;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MotionSpokenAloud>()?.isOn ??
      false;

  @override
  bool updateShouldNotify(MotionSpokenAloud oldWidget) =>
      oldWidget.isOn != isOn;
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
    final String? words = message.words;
    final double size = motionHeadlineSize(context);
    final String? detail = message.detail;
    return Semantics(
      liveRegion: !MotionSpokenAloud.of(context),
      container: true,
      label: message.label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: message.tone == MotionMessageTone.lost
                ? const BorderSide(color: motionLost, width: 4)
                : BorderSide.none,
          ),
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) => Padding(
            padding: words == null
                ? const EdgeInsets.symmetric(horizontal: 18, vertical: 10)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              children: <Widget>[
                if (glyph != null) ...<Widget>[
                  _Sign(
                    glyph: glyph,
                    fill: ink,
                    ink: fill,
                    size: words == null
                        ? size * 1.4
                        : math.min(box.maxHeight - 24, 100),
                    isRound: message.tone == MotionMessageTone.praise,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Flexible(
                        child: MotionFittedText(
                          words ?? message.text,
                          maximumSize: words == null
                              ? size
                              : MotionLiveSizes.words,
                          lineHeight: words == null ? 1.12 : 0.92,
                          style: theme.headlineMedium!.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      // More than one word fills the band alone.
                      if (words != null &&
                          !words.contains(' ') &&
                          box.maxHeight > (detail == null ? 100 : 120))
                        _buildNear(context, message.text, ink),
                      if (detail != null && !(words?.contains(' ') ?? false))
                        _buildNear(context, detail, ink),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A line for someone near the phone. The band has a fixed height, so that
  /// nothing moves when a message comes or goes.
  Widget _buildNear(BuildContext context, String text, Color ink) => Text(
    text,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
    style: Theme.of(context).textTheme.titleSmall!.copyWith(
      color: ink.withValues(alpha: 0.86),
      height: 1.15,
    ),
  );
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
