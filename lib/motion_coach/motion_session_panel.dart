import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../theme/app_icons.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart' show oneLineScaler;
import 'motion_coach_layout.dart';
import 'motion_session_message.dart';
import 'motion_session_words.dart';

/// The picture of a session and the words that belong to it.
///
/// An upright window has the picture above the words, and a wide one has it
/// beside them, so the person stays large in both. Everything keeps its place
/// from the first moment of an exercise to the last.
class MotionLiveLayout extends StatelessWidget {
  const MotionLiveLayout({
    super.key,
    required this.picture,
    required this.headline,
    required this.status,
    this.figure,
  });

  final Widget picture;

  /// The one sentence to act on.
  final Widget headline;

  /// The count, or what to know before there is one.
  final Widget status;

  /// The drawn person beside [status]. Large text takes its place, because the
  /// words and the count must not shrink for a picture.
  final Widget? figure;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) {
      final bool isWide = box.maxWidth > box.maxHeight;
      // A screen reader reads the instruction and the count before the controls
      // that lie over the picture.
      final Widget panel = Semantics(
        sortKey: const OrdinalSortKey(0),
        explicitChildNodes: true,
        child: _Panel(
          sizes: MotionLiveSizes.of(box.biggest),
          headline: headline,
          status: status,
          figure: usesLargeText(context) ? null : figure,
        ),
      );
      final Widget picture = Semantics(
        sortKey: const OrdinalSortKey(1),
        explicitChildNodes: true,
        child: this.picture,
      );
      if (!isWide) {
        return Column(
          children: <Widget>[
            Expanded(child: picture),
            panel,
          ],
        );
      }
      return Row(
        children: <Widget>[
          SizedBox(
            width: math.min(box.maxWidth * 0.5, box.maxHeight * 0.84),
            child: picture,
          ),
          Expanded(child: Center(child: panel)),
        ],
      );
    },
  );
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.sizes,
    required this.headline,
    required this.status,
    required this.figure,
  });

  final MotionLiveSizes sizes;
  final Widget headline;
  final Widget status;
  final Widget? figure;

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final Widget? figure = this.figure;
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
              12 + media.viewPadding.right,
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
                  child: Row(
                    children: <Widget>[
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: status,
                        ),
                      ),
                      if (figure != null) ...<Widget>[
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: ExcludeSemantics(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: motionRaised,
                                borderRadius: BorderRadius.circular(26),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(26),
                                child: SizedBox.expand(child: figure),
                              ),
                            ),
                          ),
                        ),
                      ],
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

  /// Room that [end] gets at least.
  static const double _end = 84;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Padding(
        padding: const EdgeInsets.all(inset),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            // A long label shrinks before it comes near the other control.
            builder: (BuildContext context, BoxConstraints box) => Row(
              children: <Widget>[
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(height, box.maxWidth - _gap - _end),
                  ),
                  child: FittedBox(fit: BoxFit.scaleDown, child: start),
                ),
                const SizedBox(width: _gap),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FittedBox(fit: BoxFit.scaleDown, child: end),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The count, readable from across the room: "2 of 5" as large as the space
/// allows, and what it counts below.
class MotionBigNumber extends StatelessWidget {
  const MotionBigNumber({
    super.key,
    required this.value,
    required this.target,
    this.note,
  });

  final int value;
  final int target;

  /// One more line for someone near the phone.
  final String? note;

  /// Below this height, there is room for one line under the number.
  static const double _low = 150;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: !MotionSpokenAloud.of(context),
    container: true,
    label: <String>[countOf(value, target), ?note].join('. '),
    excludeSemantics: true,
    child: LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final TextStyle words = Theme.of(context).textTheme.headlineLarge!
            .copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              height: 1.1,
            );
        final bool isLow = box.maxHeight < _low;
        final String? note = this.note;
        // These words are large to begin with. They do not grow with the text
        // size, because they would take the height from the number.
        Widget line(String text, double size) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            textScaler: TextScaler.noScaling,
            style: words.copyWith(fontSize: size),
          ),
        );
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Flexible(
              child: FittedBox(
                alignment: AlignmentDirectional.bottomStart,
                child: _Digits(value: value, target: target),
              ),
            ),
            SizedBox(height: isLow ? 6 : 10),
            if (note == null || !isLow)
              line(
                counted(target, 'repetition').substring('$target '.length),
                isLow ? 24 : 32,
              ),
            if (note != null) line(note, 20),
          ],
        );
      },
    ),
  );
}

/// "2 of 5", which its parent scales to the space it has.
class _Digits extends StatelessWidget {
  const _Digits({required this.value, required this.target});

  final int value;
  final int target;

  @override
  Widget build(BuildContext context) {
    final TextStyle digits = Theme.of(context).textTheme.displayLarge!.copyWith(
      color: Colors.white,
      fontSize: 200,
      // Digits fill about seven tenths of their line.
      height: 0.76,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: -4,
      fontWeight: FontWeight.w900,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        AnimatedSwitcher(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 260,
          ),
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
            style: digits,
          ),
        ),
        const SizedBox(width: 12),
        Text(
          'of $target',
          textScaler: TextScaler.noScaling,
          style: digits.copyWith(
            fontSize: 70,
            letterSpacing: -1,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// Something to know near the phone: a short title, a sentence, and up to two
/// buttons.
class MotionStatus extends StatelessWidget {
  const MotionStatus({
    super.key,
    required this.title,
    this.body,
    this.isDone = false,
    this.needsBody = false,
    this.actions = const <Widget>[],
  });

  final String title;
  final String? body;

  /// Puts a check mark before [title].
  final bool isDone;

  /// Whether [body] matters more than a [title] with a check mark, where only
  /// one of them fits.
  final bool needsBody;
  final List<Widget> actions;

  /// Below this height, the sentence needs the room of the title.
  static const double _low = 150;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) {
      final TextTheme theme = Theme.of(context).textTheme;
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (isDone && !needsBody || body == null || box.maxHeight >= _low)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (isDone) ...<Widget>[
                  const Icon(
                    AppIcons.checkCircle,
                    size: 28,
                    color: motionFollow,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.titleLarge!.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
          if (body case final String body) ...<Widget>[
            const SizedBox(height: 6),
            Flexible(
              flex: 2,
              child: MotionFittedText(
                body,
                maximumSize: MediaQuery.textScalerOf(context).scale(19),
                style: theme.titleMedium!.copyWith(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          for (final Widget action in actions) ...<Widget>[
            const SizedBox(height: 10),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: action,
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// The capsule button of a session.
class MotionCapsuleButton extends StatelessWidget {
  const MotionCapsuleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isPrimary = true,
    this.prefersOneLine = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isPrimary;

  /// Keeps the label on one line at large text, see [oneLineScaler]. It is for
  /// a button that has the whole width.
  final bool prefersOneLine;

  /// Narrower sides where two controls share a narrow picture, and where a large
  /// label needs the width.
  static double _side(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 390 || usesLargeText(context)
      ? 18
      : 26;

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
    child: prefersOneLine && usesLargeText(context)
        ? LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) => Text(
              label,
              textAlign: TextAlign.center,
              textScaler: oneLineScaler(
                context,
                text: label,
                style: Theme.of(context).textTheme.titleLarge!,
                width: box.maxWidth,
              ),
            ),
          )
        : Text(label, textAlign: TextAlign.center),
  );
}

/// The largest control during a session, because it is the one a person may
/// need at once.
class MotionPauseButton extends StatelessWidget {
  const MotionPauseButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MotionRoundButton(
    icon: AppIcons.pause,
    label: 'Pause session',
    color: motionAction,
    dimension: MotionPictureControls.height,
    onPressed: onPressed,
  );
}
