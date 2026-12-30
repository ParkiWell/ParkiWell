import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';

/// Screens with a camera or a video are dark whatever the theme, so the
/// picture is the brightest thing on them.
const Color motionNight = Color(0xFF070D1C);

/// A sheet over [motionNight].
const Color motionSheet = Color(0xFF111A2E);

/// A control or a quiet band on [motionNight].
const Color motionRaised = Color(0xFF1C2842);

/// Ground of a demonstration on a light page.
const Color motionStageBlue = Color(0xFF0D2A6B);

/// Marks what is being measured: the joints, the ring, and praise.
const Color motionFollow = Color(0xFF5CE1E6);

/// The frame of the picture while the coach cannot see enough of the person.
const Color motionLost = Color(0xFFFFB347);

/// An action on [motionNight] that loses something.
const Color motionDanger = Color(0xFFFF8A8A);

/// The main button on [motionNight].
const Color motionAction = Color(0xFF2763E6);

/// Widest a column of Motion Coach content grows on a tablet.
const double motionContentMaxWidth = 680;

/// The scroll view of a Motion Coach page inside [AppPage].
///
/// The viewport sits between the edge fade and the dock and does not clip,
/// so content still passes under both. Because the bars are outside the
/// viewport, Scrollable.ensureVisible and screen reader focus bring a row
/// to rest clear of them. Content stays within [motionContentMaxWidth].
class MotionScreenScroll extends StatelessWidget {
  const MotionScreenScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final EdgeInsets bars = MediaQuery.paddingOf(context);
    final EdgeInsets padding = pagePadding(context);
    // The clip is at the edge of the page body. Content that passed it would
    // show around the title, above the canvas color that covers the edge.
    return ClipRect(
      child: Padding(
        padding: EdgeInsets.only(top: bars.top, bottom: bars.bottom),
        child: SingleChildScrollView(
          clipBehavior: Clip.none,
          padding: padding.copyWith(
            top: padding.top - bars.top,
            bottom: padding.bottom - bars.bottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: motionContentMaxWidth,
              ),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fits the camera preview into the space above the session panel so that
/// almost all of it shows.
///
/// The whole camera picture is measured. A preview cropped to cover a
/// tall phone would hide a third of it, and a person would see their hands
/// leave the screen while they are still counted. The preview therefore
/// grows until it covers the space or until a tenth of it would be hidden.
/// A wide space keeps a dark margin, and the picture gets round corners.
class MotionPictureFrame extends StatelessWidget {
  const MotionPictureFrame({
    super.key,
    required this.aspectRatio,
    required this.child,
  });

  /// The sensor ratio the capture driver reports, long side over short
  /// side. The portrait preview is its inverse.
  final double aspectRatio;
  final Widget child;

  static const double _maximumCrop = 1.12;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) {
      final double widest = box.maxHeight * _maximumCrop / aspectRatio;
      if (aspectRatio <= 0 || widest >= box.maxWidth) return child;
      return Center(
        child: SizedBox(
          width: widest,
          height: box.maxHeight,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            child: child,
          ),
        ),
      );
    },
  );
}

/// The camera preview cropped to cover its box.
///
/// [child] gets a box with the proportions of the preview, so an overlay
/// stacked on the preview inside [child] shares its coordinates.
class MotionCameraBackdrop extends StatelessWidget {
  const MotionCameraBackdrop({
    super.key,
    required this.aspectRatio,
    required this.child,
  });

  /// See [MotionPictureFrame.aspectRatio].
  final double aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size box = constraints.biggest;
        if (box.isEmpty || aspectRatio <= 0) return const SizedBox.shrink();
        final double height = math.max(box.width * aspectRatio, box.height);
        final double width = height / aspectRatio;
        return ClipRect(
          child: OverflowBox(
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: child,
          ),
        );
      },
    );
  }
}

/// Size of the words a person reads from across the room.
///
/// It starts far above body text, so the text size setting adds at most a
/// fifth. Growing further would cut a six-word sentence short.
double motionHeadlineSize(BuildContext context) {
  final Size screen = MediaQuery.sizeOf(context);
  final double base = screen.shortestSide >= 600
      ? 46
      : screen.width < 360
      ? 30
      : 34;
  return MediaQuery.textScalerOf(context).scale(base).clamp(base, base * 1.2);
}

/// Sizes of a live session, which is seen from 2 to 3 meters away.
///
/// At that distance only a sign, one or two words, and a number can be read.
/// Whole sentences are for the voice and for someone near the phone.
@immutable
class MotionLiveSizes {
  const MotionLiveSizes._({
    required this.message,
    required this.row,
    required this.count,
  });

  factory MotionLiveSizes.of(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    if (screen.shortestSide >= 600 && screen.height >= 900) {
      return const MotionLiveSizes._(message: 156, row: 260, count: 210);
    }
    if (screen.height >= 740) {
      return const MotionLiveSizes._(message: 132, row: 190, count: 160);
    }
    if (screen.height >= 620) {
      return const MotionLiveSizes._(message: 108, row: 160, count: 160);
    }
    return const MotionLiveSizes._(message: 84, row: 124, count: 112);
  }

  /// Height of the message, and of the row with the count and the guide.
  final double message;
  final double row;

  /// Font size of the count.
  final double count;

  /// Font size of the words in a message, before they shrink to fit.
  static const double words = 68;
}

/// Shows [text] whole in the space it gets, at [maximumSize] or smaller.
///
/// The size includes the text size setting, so the setting is not applied a
/// second time.
class MotionFittedText extends StatelessWidget {
  const MotionFittedText(
    this.text, {
    super.key,
    required this.maximumSize,
    required this.style,
    this.textAlign,
    this.lineHeight = 1.12,
  });

  final String text;
  final double maximumSize;
  final TextStyle style;
  final TextAlign? textAlign;
  final double lineHeight;

  static const double _minimumSize = 18;

  @override
  Widget build(BuildContext context) {
    final TextStyle base = DefaultTextStyle.of(context).style.merge(style);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        TextStyle at(double size) => base.copyWith(
          fontSize: size,
          height: lineHeight,
          // Large letters look too far apart at the spacing of small ones.
          letterSpacing: size > 50
              ? -1.6
              : size > 24
              ? -0.4
              : 0,
        );
        TextStyle sized = at(maximumSize);
        final TextPainter painter = TextPainter(
          textDirection: Directionality.of(context),
        );
        double size = maximumSize;
        while (true) {
          painter
            ..text = TextSpan(text: text, style: sized)
            ..layout(maxWidth: constraints.maxWidth);
          final bool fits =
              painter.height <= constraints.maxHeight &&
              painter.minIntrinsicWidth <= constraints.maxWidth;
          if (fits || size <= _minimumSize) break;
          size -= 2;
          sized = at(size);
        }
        painter.dispose();
        return Text(
          text,
          style: sized,
          textAlign: textAlign,
          textScaler: TextScaler.noScaling,
        );
      },
    );
  }
}

/// A round button on [motionNight], large enough for an unsteady hand.
class MotionRoundButton extends StatelessWidget {
  const MotionRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color = motionRaised,
    this.dimension = size,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final double dimension;

  static const double size = 60;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    enabled: onPressed != null,
    label: label,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed == null
              ? null
              : () {
                  HapticUtils.lightImpact();
                  onPressed!();
                },
          child: SizedBox.square(
            dimension: dimension,
            child: Icon(icon, color: Colors.white, size: dimension * 0.44),
          ),
        ),
      ),
    ),
  );
}

/// One per-movement measurement in a results list.
class MotionEvidenceChip extends StatelessWidget {
  const MotionEvidenceChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: colors.textPrimary,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
