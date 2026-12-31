import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';

/// What kind of sentence the headline of a session is.
enum MotionMessageTone {
  /// What to do now. It has no band, because it is always there.
  instruction,

  /// Something to try, on a white band.
  suggestion,

  /// Something that went better, on a teal band.
  praise,

  /// Something to know, on a quiet band.
  notice,

  /// The coach cannot see enough: a band with an amber border.
  lost,
}

/// The one sentence that a session shows large.
@immutable
class MotionMessage {
  const MotionMessage(
    this.text, {
    this.tone = MotionMessageTone.instruction,
    this.spoken,
  });

  final String text;
  final MotionMessageTone tone;

  /// What the voice says when it is more than [text].
  final String? spoken;

  String get sentence => spoken ?? text;
}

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

/// Shows [message] as large as its space allows. Every kind of sentence has the
/// same size and place, so only the words change for someone who exercises.
class MotionHeadline extends StatelessWidget {
  const MotionHeadline(this.message, {super.key, this.announces = true});

  final MotionMessage message;

  /// Whether a screen reader says a new sentence by itself. The words for the
  /// two halves of a movement change every few seconds, and the count between
  /// them is more useful.
  final bool announces;

  @override
  Widget build(BuildContext context) {
    final MotionMessageTone tone = message.tone;
    final (Color fill, Color ink) = switch (tone) {
      MotionMessageTone.instruction ||
      MotionMessageTone.lost => (motionNight, Colors.white),
      MotionMessageTone.suggestion => (Colors.white, motionNight),
      MotionMessageTone.praise => (motionFollow, motionNight),
      MotionMessageTone.notice => (motionRaised, Colors.white),
    };
    final bool isBare = tone == MotionMessageTone.instruction;
    final String text = message.text.endsWith('.')
        ? message.text.substring(0, message.text.length - 1)
        : message.text;
    return Semantics(
      container: true,
      liveRegion: announces && !isBare && !MotionSpokenAloud.of(context),
      label: message.sentence,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: isBare ? null : fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
            side: tone == MotionMessageTone.lost
                ? const BorderSide(color: motionLost, width: 4)
                : BorderSide.none,
          ),
        ),
        child: Padding(
          padding: isBare
              ? const EdgeInsets.symmetric(horizontal: 6)
              : const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: SizedBox(
            width: double.infinity,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) =>
                    MotionFittedText(
                      text,
                      // Two lines of large letters are easier to read from far
                      // away than one of smaller ones.
                      maximumSize: (box.maxHeight / 2.1).clamp(24, 96),
                      lineHeight: 1.04,
                      style: Theme.of(context).textTheme.headlineMedium!
                          .copyWith(color: ink, fontWeight: FontWeight.w800),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
