import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Progress toward one weekly goal, drawn as a ribbon with one length for
/// each session. A new session fills its length with color.
///
/// The ribbon only repeats the count, so the host gives the count as text.
class GoalRibbon extends StatelessWidget {
  final int done;
  final int goal;
  final Color color;

  /// Second color of the sheen along the ribbon.
  final Color light;

  /// Shifts the wave, so two ribbons do not run in step.
  final double phase;

  const GoalRibbon({
    super.key,
    required this.done,
    required this.goal,
    required this.color,
    required this.light,
    this.phase = 0,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: math.min(done, goal).toDouble()),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (context, filled, _) => CustomPaint(
          size: const Size(double.infinity, 24),
          painter: _RibbonPainter(
            filled: filled,
            goal: goal,
            phase: phase,
            color: color,
            light: light,
            track: colors.surfaceVariant.blend(colors.primary, 0.1),
          ),
        ),
      ),
    );
  }
}

class _RibbonPainter extends CustomPainter {
  final double filled;
  final int goal;
  final double phase;
  final Color color;
  final Color light;
  final Color track;

  const _RibbonPainter({
    required this.filled,
    required this.goal,
    required this.phase,
    required this.color,
    required this.light,
    required this.track,
  });

  static const double _thickness = 12;
  static const double _gap = 5;

  /// Above this the lengths are too short to count, so the ribbon is whole.
  static const int _maxLengths = 16;

  @override
  void paint(Canvas canvas, Size size) {
    if (goal <= 0 || size.width <= 0) return;
    final amplitude = (size.height - _thickness) / 2;
    final middle = size.height / 2;
    final path = Path();
    for (var x = 0.0; x <= size.width; x += 3) {
      final angle = x / size.width * math.pi * 3 + phase;
      final y = middle + math.sin(angle) * amplitude;
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final metric = path.computeMetrics().first;
    final lengths = goal > _maxLengths ? 1 : goal;
    final slot = (metric.length + _gap) / lengths;
    // A round cap adds half the thickness at each end of a stroke.
    const cap = _thickness / 2;

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _thickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _thickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = LinearGradient(
        colors: [color, light, color, light, color],
      ).createShader(Offset.zero & size);

    final filledLengths = filled * lengths / goal;
    for (var i = 0; i < lengths; i++) {
      final start = i * slot + cap;
      final end = math.max(start + 0.1, (i + 1) * slot - _gap - cap);
      canvas.drawPath(metric.extractPath(start, end), stroke..color = track);
      final share = (filledLengths - i).clamp(0.0, 1.0);
      if (share == 0) continue;
      canvas.drawPath(
        metric.extractPath(start, start + (end - start) * share + 0.1),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(_RibbonPainter oldDelegate) =>
      oldDelegate.filled != filled ||
      oldDelegate.goal != goal ||
      oldDelegate.color != color ||
      oldDelegate.track != track;
}
