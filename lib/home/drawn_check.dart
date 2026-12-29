import 'package:flutter/material.dart';

/// A check mark that draws itself inside a filled circle.
///
/// It draws once when it first appears with [animate], and stands finished
/// otherwise. Reduce Motion always shows it finished.
class DrawnCheck extends StatefulWidget {
  final double size;
  final Color fill;
  final Color mark;
  final bool animate;

  const DrawnCheck({
    super.key,
    required this.size,
    required this.fill,
    required this.mark,
    this.animate = false,
  });

  @override
  State<DrawnCheck> createState() => _DrawnCheckState();
}

class _DrawnCheckState extends State<DrawnCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 440),
    value: widget.animate ? 0 : 1,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_started && widget.animate) {
      _controller.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(widget.size),
      painter: _CheckPainter(_controller, widget.fill, widget.mark),
    ),
  );
}

class _CheckPainter extends CustomPainter {
  final Animation<double> progress;
  final Color fill;
  final Color mark;

  _CheckPainter(this.progress, this.fill, this.mark) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final side = size.shortestSide;
    // The circle lands in the first half, then the stroke crosses it.
    final grown = Curves.easeOutBack.transform((t * 2).clamp(0.0, 1.0));
    canvas.drawCircle(
      size.center(Offset.zero),
      side / 2 * grown,
      Paint()..color = fill,
    );

    final stroke = Curves.easeOutCubic.transform(
      ((t - 0.35) / 0.65).clamp(0.0, 1.0),
    );
    if (stroke == 0) return;
    final path = Path()
      ..moveTo(side * 0.29, side * 0.52)
      ..lineTo(side * 0.44, side * 0.66)
      ..lineTo(side * 0.71, side * 0.36);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * stroke),
      Paint()
        ..color = mark
        ..style = PaintingStyle.stroke
        ..strokeWidth = side * 0.095
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.mark != mark;
}
