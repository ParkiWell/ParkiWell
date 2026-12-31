import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';

/// A ring around the whole picture that fills as the person moves.
///
/// It fills upward from the bottom on both sides. It closes when the movement
/// reaches the person's own comfortable range, so it proves that the coach sees
/// the movement and sets no goal. The ring sits at the edge of the picture,
/// where it is readable from across a room and never covers the body. It is
/// dashed and amber while the coach cannot see enough of the person.
///
/// The painter listens to [fill] itself. A new camera frame repaints this
/// one layer and rebuilds nothing.
class MotionRing extends StatelessWidget {
  const MotionRing({super.key, required this.fill, this.isLost = false});

  /// From 0 at rest to 1, or null while there is no movement to show.
  final ValueListenable<double>? fill;
  final bool isLost;

  /// Space the ring needs from the edge of the picture to its middle.
  static const double inset = 19;

  /// Middle of the ring below the top of the picture. It has to clear a camera
  /// cutout.
  static double topInset(BuildContext context) =>
      math.max(MediaQuery.paddingOf(context).top, 8) + 8;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RingPainter(
            fill: fill,
            top: topInset(context),
            isLost: isLost,
          ),
        ),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.fill, required this.top, required this.isLost})
    : super(repaint: fill);

  final ValueListenable<double>? fill;
  final double top;
  final bool isLost;

  static const double _width = 18;

  Size? _measuredFor;
  late Path _ring;
  late Path _dashes;
  late PathMetric _metric;

  final Paint _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// One closed path that starts in the middle of the bottom edge and runs
  /// up the right side, so its first half is the right half of the ring.
  void _measure(Size size) {
    if (_measuredFor == size) return;
    _measuredFor = size;
    const double inset = MotionRing.inset;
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
    // The dark edge keeps the ring readable against a bright room.
    void draw(Path path, double width, Color color) => canvas
      ..drawPath(
        path,
        _line
          ..strokeWidth = width + 6
          ..color = motionNight.withValues(alpha: 0.5),
      )
      ..drawPath(
        path,
        _line
          ..strokeWidth = width
          ..color = color,
      );
    if (isLost) {
      draw(_dashes, 12, motionLost);
      return;
    }
    draw(_ring, 5, Colors.white.withValues(alpha: 0.62));
    final double share = (fill?.value ?? 0).clamp(0.0, 1.0);
    if (share <= 0.01) return;
    final double length = _metric.length;
    final double reach = share * length / 2;
    draw(
      _metric.extractPath(length - reach, length)
        ..extendWithPath(_metric.extractPath(0, reach), Offset.zero),
      _width,
      motionFollow,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.top != top ||
      oldDelegate.isLost != isLost;
}
