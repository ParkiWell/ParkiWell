import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';

/// The panel under the picture. It keeps one height and one arrangement in
/// every part of a session: a message, then a large number or a name, then
/// the controls. Each thing is therefore always in the same place.
class MotionSessionPanel extends StatelessWidget {
  const MotionSessionPanel({
    super.key,
    required this.headline,
    required this.status,
    this.controls = const <Widget>[],
  });

  final Widget headline;
  final Widget status;
  final List<Widget> controls;

  static double _countSize(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    if (screen.shortestSide >= 600) return 148;
    return screen.height < 700 ? 94 : 118;
  }

  static double _headlineHeight(BuildContext context) =>
      motionHeadlineSize(context) * 2.24 + 24;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final double headlineHeight = _headlineHeight(context);
    return MediaQuery(
      // The panel has a fixed height, so that the count and the buttons stay
      // in one place. Its words start at a size for 2 meters away.
      data: media.copyWith(
        textScaler: media.textScaler.clamp(maxScaleFactor: 1.4),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: motionContentMaxWidth),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              math.max(media.viewPadding.bottom, 10),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(height: headlineHeight, child: headline),
                const SizedBox(height: 6),
                SizedBox(
                  height: _countSize(context),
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
                        // The buttons shrink before they push the number
                        // out of a narrow phone.
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(0, box.maxWidth - 78),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                for (final Widget control
                                    in controls) ...<Widget>[
                                  const SizedBox(width: 12),
                                  control,
                                ],
                              ],
                            ),
                          ),
                        ),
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

/// A headline with no band, for the quiet moments between messages.
class MotionPlainHeadline extends StatelessWidget {
  const MotionPlainHeadline({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: MotionFittedText(
          text,
          maximumSize: motionHeadlineSize(context),
          style: Theme.of(context).textTheme.headlineMedium!.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ),
  );
}

/// A number that is readable from across the room, with its unit.
class MotionBigNumber extends StatelessWidget {
  const MotionBigNumber({
    super.key,
    required this.value,
    required this.unit,
    required this.label,
    this.total,
  });

  final int value;

  /// Stands over [unit], such as "of 5" over "reps".
  final String? total;
  final String unit;

  /// What a screen reader says for the number and its unit.
  final String label;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final bool still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      liveRegion: true,
      label: label,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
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
                  fontSize: MotionSessionPanel._countSize(context),
                  height: 1,
                  letterSpacing: -4,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              // The last line stands on the baseline of the number.
              verticalDirection: VerticalDirection.up,
              children: <Widget>[
                for (final String line in <String>[unit, ?total])
                  Text(
                    line,
                    textScaler: TextScaler.noScaling,
                    style: theme.headlineSmall!.copyWith(
                      color: Colors.white.withValues(alpha: 0.86),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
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

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: isPrimary ? motionAction : motionRaised,
      foregroundColor: Colors.white,
      disabledBackgroundColor: motionRaised,
      disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
      minimumSize: const Size(0, MotionRoundButton.size),
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
      shape: const StadiumBorder(),
      textStyle: Theme.of(context).textTheme.titleLarge,
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}
