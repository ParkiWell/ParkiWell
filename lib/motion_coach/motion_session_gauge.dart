import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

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
/// the top when the movement reaches the full range. A white bead runs along
/// the ring where the guide would be. The ring sits at the edge of the screen,
/// so it is readable from across a room and never covers the body. It is dashed
/// while nothing is measured, and also changes color when the person has to do
/// something about it.
///
/// The painter listens to [gauge] itself. A new camera frame repaints this
/// one layer and rebuilds nothing.
class MotionGaugeRing extends StatelessWidget {
  const MotionGaugeRing({
    super.key,
    required this.gauge,
    this.showGuide = true,
    this.showGoal = true,
    this.isLost = false,
  });

  final ValueListenable<MotionGauge> gauge;

  /// Off while the ring counts down, where there is no guide to follow.
  final bool showGuide;

  /// The check at the top.
  final bool showGoal;

  /// Marks the picture while the coach cannot see enough of the person.
  final bool isLost;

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
            isLost: isLost,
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
    required this.isLost,
  }) : super(repaint: gauge);

  final ValueListenable<MotionGauge> gauge;
  final double top;
  final bool showGuide;
  final bool showGoal;
  final bool isLost;

  static const double _width = 16;
  static const Size _mark = Size(78, 34);

  Size? _measuredFor;
  late Path _ring;
  late Path _dashes;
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
    _dashes = Path();
    // A whole number of dashes leaves no short one where the ring closes.
    final int count = (_metric.length / 44).round();
    final double step = _metric.length / count;
    for (int index = 0; index < count; index += 1) {
      _dashes.addPath(
        _metric.extractPath(index * step, (index + 0.5) * step),
        Offset.zero,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _measure(size);
    final MotionGauge now = gauge.value;
    final double length = _metric.length;
    // The dark edge keeps the ring readable against a bright room.
    final bool measures = now.isTracking && !isLost;
    final Path base = measures ? _ring : _dashes;
    final double thickness = isLost ? 12 : 5;
    canvas
      ..drawPath(
        base,
        _line
          ..strokeWidth = thickness + 6
          ..color = motionNight.withValues(alpha: 0.5),
      )
      ..drawPath(
        base,
        _line
          ..strokeWidth = thickness
          ..color = isLost ? motionLost : Colors.white.withValues(alpha: 0.62),
      );
    if (isLost) return;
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
            ..color = motionFollow.withValues(alpha: measures ? 1 : 0.45),
        );
    }
    if (measures && showGuide) {
      final double half = length / 2;
      // The bead waits beside the check mark, which would cover part of it.
      final double furthest = showGoal ? half - _mark.width / 2 - 20 : half;
      final Offset? guide = _metric
          .getTangentForOffset(math.min(now.guide * half, furthest))
          ?.position;
      if (guide != null) {
        canvas
          ..drawCircle(guide, 18, _fill..color = motionNight)
          ..drawCircle(guide, 14, _fill..color = Colors.white);
      }
    }
    if (showGoal) {
      _paintMark(canvas, Offset(size.width / 2, top), now.reached);
    }
  }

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
      oldDelegate.showGoal != showGoal ||
      oldDelegate.isLost != isLost;
}
