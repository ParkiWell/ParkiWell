import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'motion_body_painter.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';

/// Looping animated figure that demonstrates an exercise.
///
/// The engine ships a deterministic reference motion for every exercise, so
/// the app can show what to do without depending on a licensed video for
/// each one. This is a guide only — it is never compared against and never
/// scored.
class MotionDemonstrationView extends StatefulWidget {
  const MotionDemonstrationView({
    super.key,
    required this.loop,
    this.onDark = false,
    this.playing = true,
  });

  final MotionDemonstrationLoop loop;

  /// True over the dark blue of a hero or a camera panel.
  final bool onDark;
  final bool playing;

  @override
  State<MotionDemonstrationView> createState() =>
      _MotionDemonstrationViewState();
}

class _MotionDemonstrationViewState extends State<MotionDemonstrationView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.loop.duration,
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // With reduce-motion on, hold a single reference pose instead of
    // looping; the written instructions carry the movement description.
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncPlayback();
  }

  void _syncPlayback() {
    final bool shouldPlay = widget.playing && !_reduceMotion;
    if (shouldPlay && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldPlay && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(MotionDemonstrationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A routine swaps in a different exercise's loop mid-flight; without
    // this, the controller would keep the first loop's duration and every
    // later demonstration would play at the wrong speed.
    if (widget.loop.exerciseId != oldWidget.loop.exerciseId ||
        widget.loop.duration != oldWidget.loop.duration) {
      _controller
        ..stop()
        ..duration = widget.loop.duration
        ..value = 0;
    }
    _syncPlayback();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _DemonstrationPainter(
          loop: widget.loop,
          animation: _controller,
          bounds: _boundsOf(widget.loop),
          exercise: motionExerciseById(widget.loop.exerciseId),
          tones: GuideFigureTones.of(context, onDark: widget.onDark),
        ),
      ),
    );
  }
}

/// The colors of the guide figure on one kind of background.
@immutable
class GuideFigureTones {
  const GuideFigureTones({
    required this.body,
    required this.highlight,
    required this.stool,
  });

  factory GuideFigureTones.of(BuildContext context, {bool onDark = false}) {
    if (onDark) {
      return const GuideFigureTones(
        body: Color(0xFF8FB2F5),
        highlight: Colors.white,
        stool: Color(0xFF284B9B),
      );
    }
    final primary = context.colors.primary;
    final dark = context.isDarkMode;
    return GuideFigureTones(
      body: dark ? const Color(0xFF4C6AA6) : const Color(0xFFA9C4F8),
      highlight: primary,
      stool: dark ? const Color(0xFF26385F) : const Color(0xFFD5E2FB),
    );
  }

  final Color body;
  final Color highlight;
  final Color stool;

  @override
  bool operator ==(Object other) =>
      other is GuideFigureTones &&
      other.body == body &&
      other.highlight == highlight &&
      other.stool == stool;

  @override
  int get hashCode => Object.hash(body, highlight, stool);
}

final Map<String, Rect> _boundsCache = <String, Rect>{};

/// Bounds across the whole loop, so the figure never rescales mid-motion.
Rect _boundsOf(MotionDemonstrationLoop loop) {
  final Rect? cached = _boundsCache[loop.exerciseId];
  if (cached != null) return cached;
  double minX = double.infinity;
  double maxX = double.negativeInfinity;
  double minY = double.infinity;
  double maxY = double.negativeInfinity;
  for (int index = 0; index < loop.pointsXy.length; index += 2) {
    final double x = loop.pointsXy[index];
    final double y = loop.pointsXy[index + 1];
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }
  final Rect bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
  _boundsCache[loop.exerciseId] = bounds;
  return bounds;
}

class _DemonstrationPainter extends CustomPainter {
  _DemonstrationPainter({
    required this.loop,
    required this.animation,
    required this.bounds,
    required this.exercise,
    required this.tones,
  }) : super(repaint: animation);

  final MotionDemonstrationLoop loop;
  final Animation<double> animation;
  final Rect bounds;
  final MotionExerciseDefinition exercise;
  final GuideFigureTones tones;

  @override
  void paint(Canvas canvas, Size size) {
    if (bounds.width <= 0 || bounds.height <= 0) return;
    // The outline reaches past the joints, most of all at the head.
    final double margin = size.shortestSide * 0.09;
    final double scale = ((size.width - margin * 2) / bounds.width).clamp(
      0.0,
      (size.height - margin * 2.4) / bounds.height,
    );
    final Offset origin =
        Offset(size.width / 2, size.height / 2 + margin * 0.35) -
        bounds.center * scale;

    // Neighboring frames are blended so slow movements stay smooth.
    final double position = animation.value * loop.frameCount;
    final int first = position.floor() % loop.frameCount;
    final int second = (first + 1) % loop.frameCount;
    final double mix = position - position.floor();
    final List<double> points = loop.pointsXy;
    Offset read(int frame, int landmark) {
      final int at = frame * 66 + landmark * 2;
      return Offset(points[at], points[at + 1]);
    }

    paintGuideFigure(
      canvas,
      <Offset>[
        for (int i = 0; i < 33; i++)
          origin + Offset.lerp(read(first, i), read(second, i), mix)! * scale,
      ],
      body: tones.body,
      highlight: tones.highlight,
      stool: tones.stool,
      active: exercise.activeLandmarks,
      seated: exercise.posture == MotionExercisePosture.seated,
    );
  }

  @override
  bool shouldRepaint(_DemonstrationPainter oldDelegate) =>
      oldDelegate.loop != loop || oldDelegate.tones != tones;
}
