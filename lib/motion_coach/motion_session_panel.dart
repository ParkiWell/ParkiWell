import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';
import 'motion_session_cue.dart' show MotionSpokenAloud;

/// The panel under the picture. It keeps one height and one arrangement in
/// every part of a session: a message, then a large number or a name with the
/// guide beside it. Each thing is therefore always in the same place.
class MotionSessionPanel extends StatelessWidget {
  const MotionSessionPanel({
    super.key,
    required this.headline,
    required this.status,
    this.side,
    this.sideShare,
  });

  final Widget headline;
  final Widget status;

  /// Stands at the end of the row, beside [status].
  final Widget? side;

  /// How much of the row [side] takes, in percent. Null leaves it at its own
  /// width.
  final int? sideShare;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final MotionLiveSizes sizes = MotionLiveSizes.of(context);
    return MediaQuery(
      // The panel has a fixed height, so that everything stays in one place.
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: 1.4),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: motionContentMaxWidth),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              8,
              12,
              math.max(media.viewPadding.bottom, 10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(height: sizes.message, child: headline),
                const SizedBox(height: 8),
                SizedBox(
                  height: sizes.row,
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints box) => Row(
                      children: <Widget>[
                        const SizedBox(width: 6),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: status,
                          ),
                        ),
                        if (side case final Widget side) ...<Widget>[
                          const SizedBox(width: 12),
                          if (sideShare case final int share)
                            SizedBox(
                              width: (box.maxWidth - 18) * share / 100,
                              child: side,
                            )
                          else
                            // A long label shrinks before it pushes the number
                            // out of a narrow phone.
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: box.maxWidth * 0.55,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: side,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The two controls over the lower corners of the picture, where a body that
/// stands or sits in the middle leaves room.
///
/// They are far apart, so an unsteady hand does not hit the wrong one.
class MotionPictureControls extends StatelessWidget {
  const MotionPictureControls({super.key, this.start, this.end});

  final Widget? start;
  final Widget? end;

  /// Height of the row and its distance from the bottom of the picture.
  static const double height = 76;
  static const double inset = 34;

  static const double _gap = 24;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Padding(
        padding: const EdgeInsets.all(inset),
        child: SizedBox(
          height: height,
          child: Row(
            children: <Widget>[
              ?start,
              const SizedBox(width: _gap),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  // A long label shrinks before it comes near the other
                  // control.
                  child: FittedBox(fit: BoxFit.scaleDown, child: end),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A headline with no band, for the quiet moments between messages.
class MotionPlainHeadline extends StatelessWidget {
  const MotionPlainHeadline({
    super.key,
    required this.text,
    this.maximumSize = MotionLiveSizes.words,
    this.isSpoken = false,
  });

  final String text;
  final double maximumSize;

  /// Whether the coach says something with the same meaning.
  final bool isSpoken;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: !(isSpoken && MotionSpokenAloud.of(context)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: MotionFittedText(
          text,
          maximumSize: maximumSize,
          lineHeight: maximumSize > 50 ? 0.96 : 1.12,
          style: Theme.of(context).textTheme.headlineMedium!.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ),
  );
}

/// A number that is readable from across the room, over its target as dots or
/// over its unit.
class MotionBigNumber extends StatelessWidget {
  const MotionBigNumber({
    super.key,
    required this.value,
    required this.label,
    this.target,
    this.unit,
  }) : assert(target != null || unit != null);

  final int value;

  /// How many there are to do, as one dot each.
  final int? target;
  final String? unit;

  /// What a screen reader says for the number and what is under it.
  final String label;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final bool still = MediaQuery.disableAnimationsOf(context);
    final double size = MotionLiveSizes.of(context).count;
    return Semantics(
      liveRegion: !MotionSpokenAloud.of(context),
      container: true,
      label: label,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AnimatedSwitcher(
              duration: Duration(milliseconds: still ? 0 : 260),
              switchInCurve: Curves.easeOutBack,
              transitionBuilder: (Widget child, Animation<double> animation) =>
                  ScaleTransition(
                    scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
              child: Text(
                '$value',
                key: ValueKey<int>(value),
                textScaler: TextScaler.noScaling,
                style: theme.displayLarge!.copyWith(
                  color: Colors.white,
                  fontSize: size,
                  // Digits fill about seven tenths of their line.
                  height: 0.8,
                  leadingDistribution: TextLeadingDistribution.even,
                  letterSpacing: -4,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            SizedBox(height: size * 0.05),
            if (target case final int target)
              _TargetDots(done: value, target: target)
            else
              Text(
                unit!,
                textScaler: TextScaler.noScaling,
                style: theme.headlineSmall!.copyWith(
                  color: Colors.white.withValues(alpha: 0.86),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One dot for each repetition to do, filled for each one done.
class _TargetDots extends StatelessWidget {
  const _TargetDots({required this.done, required this.target});

  final int done;
  final int target;

  static const double _dot = 22;
  static const double _gap = 9;

  @override
  Widget build(BuildContext context) => SizedBox(
    // More than five dots take a second line, so they stay large.
    width: (_dot + _gap) * (target > 5 ? (target + 1) ~/ 2 : target),
    child: Wrap(
      spacing: _gap,
      runSpacing: _gap - 3,
      children: <Widget>[
        for (int index = 0; index < target; index += 1)
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: index < done ? motionFollow : null,
              border: Border.all(
                color: index < done ? motionFollow : Colors.white,
                width: 3,
              ),
            ),
            child: const SizedBox.square(dimension: _dot),
          ),
      ],
    ),
  );
}

/// The capsule button of a session.
class MotionCapsuleButton extends StatelessWidget {
  const MotionCapsuleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isPrimary = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isPrimary;

  /// Narrower sides where two controls share a narrow picture.
  static double _side(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 390 ? 18 : 26;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: isPrimary ? motionAction : motionRaised,
      foregroundColor: Colors.white,
      disabledBackgroundColor: motionRaised,
      disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
      minimumSize: const Size(0, MotionRoundButton.size),
      padding: EdgeInsets.symmetric(horizontal: _side(context), vertical: 12),
      shape: const StadiumBorder(),
      textStyle: Theme.of(context).textTheme.titleLarge,
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}
