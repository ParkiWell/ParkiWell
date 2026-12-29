import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_theme.dart' show kAppFontFamily;
import 'motion_coach_layout.dart';

/// How far the current movement has gone, next to where the guide would be.
@immutable
class MotionGauge {
  const MotionGauge({
    required this.progress,
    required this.guide,
    required this.reached,
    required this.isTracking,
  });

  /// [reached] stays true for the rest of a movement that got to the full
  /// range, so the mark is still lit while the person returns.
  factory MotionGauge.fromMotion(LiveMotionState motion, MotionGauge previous) {
    final bool moving = motion.phase != LiveExercisePhase.idle;
    return MotionGauge(
      progress: motion.progress.clamp(0.0, 1.0),
      guide: motion.referenceProgress.clamp(0.0, 1.0),
      reached: moving && (previous.reached || motion.progress >= 1),
      isTracking: motion.isTracking,
    );
  }

  static const MotionGauge idle = MotionGauge(
    progress: 0,
    guide: 0,
    reached: false,
    isTracking: true,
  );

  /// From 0 at rest to 1 at the full reference range.
  final double progress;

  /// Height of the reference at this moment, on the same scale.
  final double guide;
  final bool reached;
  final bool isTracking;
}

/// A ring around the whole picture that closes as the person moves.
///
/// It fills upward from the bottom on both sides and meets at the mark at
/// the top when the movement reaches the full range. The end of the fill is
/// labeled "You". A white bead labeled "Guide" runs along the ring where the
/// guide would be. The ring sits at the edge of the screen, so it is readable
/// from across a room and never covers the body.
///
/// The painter listens to [gauge] itself. A new camera frame repaints this
/// one layer and rebuilds nothing.
class MotionGaugeRing extends StatelessWidget {
  const MotionGaugeRing({
    super.key,
    required this.gauge,
    this.showGuide = true,
    this.showGoal = true,
  });

  final ValueListenable<MotionGauge> gauge;

  /// Off while the ring counts down, where there is no guide to follow.
  final bool showGuide;

  /// The check at the top and the label on the person's own progress.
  final bool showGoal;

  /// Space the ring needs from the edge of the picture to its middle.
  static const double inset = 19;

  /// Middle of the ring below the top of the picture. The mark at the top
  /// has to clear a camera cutout.
  static double topInset(BuildContext context) =>
      math.max(MediaQuery.paddingOf(context).top, 8) + 16;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RingPainter(
            gauge: gauge,
            top: topInset(context),
            showGuide: showGuide,
            showGoal: showGoal,
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.gauge,
    required this.top,
    required this.showGuide,
    required this.showGoal,
  }) : super(repaint: gauge);

  final ValueListenable<MotionGauge> gauge;
  final double top;
  final bool showGuide;
  final bool showGoal;

  static const double _width = 16;
  static const Size _mark = Size(78, 34);

  Size? _measuredFor;
  late Path _ring;
  late PathMetric _metric;

  final Paint _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Paint _fill = Paint();

  /// One closed path that starts in the middle of the bottom edge and runs
  /// up the right side, so its first half is the right half of the ring.
  void _measure(Size size) {
    if (_measuredFor == size) return;
    _measuredFor = size;
    const double inset = MotionGaugeRing.inset;
    final Rect box = Rect.fromLTRB(
      inset,
      top,
      size.width - inset,
      size.height - inset,
    );
    final double r = math.min(44, box.height / 2);
    final Radius corner = Radius.circular(r);
    _ring = Path()
      ..moveTo(box.center.dx, box.bottom)
      ..lineTo(box.right - r, box.bottom)
      ..arcToPoint(
        Offset(box.right, box.bottom - r),
        radius: corner,
        clockwise: false,
      )
      ..lineTo(box.right, box.top + r)
      ..arcToPoint(
        Offset(box.right - r, box.top),
        radius: corner,
        clockwise: false,
      )
      ..lineTo(box.left + r, box.top)
      ..arcToPoint(
        Offset(box.left, box.top + r),
        radius: corner,
        clockwise: false,
      )
      ..lineTo(box.left, box.bottom - r)
      ..arcToPoint(
        Offset(box.left + r, box.bottom),
        radius: corner,
        clockwise: false,
      )
      ..close();
    _metric = _ring.computeMetrics().first;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _measure(size);
    final MotionGauge now = gauge.value;
    final double length = _metric.length;
    // The dark edge keeps the ring readable against a bright room.
    canvas
      ..drawPath(
        _ring,
        _line
          ..strokeWidth = 11
          ..color = motionNight.withValues(alpha: 0.5),
      )
      ..drawPath(
        _ring,
        _line
          ..strokeWidth = 5
          ..color = Colors.white.withValues(alpha: 0.62),
      );
    if (now.progress > 0.01) {
      final double reach = now.progress * length / 2;
      final Path filled = _metric.extractPath(length - reach, length)
        ..extendWithPath(_metric.extractPath(0, reach), Offset.zero);
      final double width = now.reached ? _width + 4 : _width;
      canvas
        ..drawPath(
          filled,
          _line
            ..strokeWidth = width + 5
            ..color = motionNight.withValues(alpha: 0.5),
        )
        ..drawPath(
          filled,
          _line
            ..strokeWidth = width
            ..color = motionFollow.withValues(alpha: now.isTracking ? 1 : 0.45),
        );
    }
    if (now.isTracking) {
      final double half = length / 2;
      // The bead waits beside the check mark, which would cover part of it.
      final double furthest = showGoal ? half - _mark.width / 2 - 20 : half;
      final Offset? guide = _metric
          .getTangentForOffset(math.min(now.guide * half, furthest))
          ?.position;
      final Offset? you = _metric
          .getTangentForOffset(length - now.progress * half)
          ?.position;
      if (showGuide && guide != null) {
        canvas
          ..drawCircle(guide, 14, _fill..color = motionNight)
          ..drawCircle(guide, 10.5, _fill..color = Colors.white);
        _paintTag(canvas, size, guide, _guideTag, Colors.white, side: 1);
      }
      if (showGoal && you != null && now.progress > 0.02) {
        _paintTag(canvas, size, you, _youTag, motionFollow, side: -1);
      }
    }
    if (showGoal) {
      _paintMark(canvas, Offset(size.width / 2, top), now.reached);
    }
  }

  /// A name inside the ring next to [at], on the right for a [side] of 1 and
  /// on the left for -1. It stops where the controls at the top begin.
  void _paintTag(
    Canvas canvas,
    Size size,
    Offset at,
    TextPainter text,
    Color color, {
    required int side,
  }) {
    const double height = 30;
    final double width = text.width + 24;
    final double middle = size.width / 2;
    final double edge = middle - MotionGaugeRing.inset - 14 - width / 2;
    final double lowest = size.height - MotionGaugeRing.inset - 34;
    // The guide tile of the top bar takes this much of the picture.
    final double tile = ((size.height - top - 63) * 0.26).clamp(96.0, 190.0);
    final double highest = math.min(top + tile + 50, lowest);
    // Along the top edge the tag waits at the side, clear of the head.
    final double across = at.dy < highest
        ? edge
        : ((at.dx - middle) * side)
              .clamp(width / 2 + 5, math.max(edge, width / 2 + 5))
              .toDouble();
    final Offset center = Offset(
      middle + across * side,
      at.dy.clamp(highest, lowest),
    );
    final RRect pill = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: width, height: height),
      const Radius.circular(height / 2),
    );
    canvas
      ..drawRRect(pill.inflate(3), _fill..color = motionNight)
      ..drawRRect(pill, _fill..color = color);
    text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
  }

  static final TextPainter _guideTag = _tag('Guide');
  static final TextPainter _youTag = _tag('You');

  static TextPainter _tag(String text) => TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: text,
      style: const TextStyle(
        fontFamily: kAppFontFamily,
        fontSize: 17,
        height: 1.1,
        fontWeight: FontWeight.w800,
        color: motionNight,
      ),
    ),
  )..layout();

  /// The full range: a check that waits, then lights up when it is reached.
  void _paintMark(Canvas canvas, Offset center, bool reached) {
    final double unit = reached ? 1.16 : 1;
    final RRect pill = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: _mark.width * unit,
        height: _mark.height * unit,
      ),
      const Radius.circular(999),
    );
    canvas
      ..drawRRect(pill.inflate(3), _fill..color = motionNight)
      ..drawRRect(pill, _fill..color = reached ? motionFollow : motionNight)
      ..drawRRect(
        pill,
        _line
          ..strokeWidth = 3
          ..color = reached ? motionFollow : Colors.white,
      )
      ..drawPath(
        Path()
          ..moveTo(center.dx - 9 * unit, center.dy)
          ..lineTo(center.dx - 2 * unit, center.dy + 6.5 * unit)
          ..lineTo(center.dx + 10 * unit, center.dy - 6.5 * unit),
        _line
          ..strokeWidth = 4 * unit
          ..color = reached ? motionNight : Colors.white,
      );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.gauge != gauge ||
      oldDelegate.top != top ||
      oldDelegate.showGuide != showGuide ||
      oldDelegate.showGoal != showGoal;
}
