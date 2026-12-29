import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../utils/haptic_utils.dart';
import 'motion_report_playback.dart';

const Color _teal = Color(0xFF5CE1E6);
const Color _amber = Color(0xFFFFC857);
const Color _plain = Color(0xFFB8C9EC);
const Color _ink = Color(0xFF070D1C);

/// The person's video as a line, with a mark for each repetition.
///
/// A tap plays the nearest repetition, so nobody has to hit a small mark.
/// The marks repaint when the repetition changes, and the playhead is a
/// layer of its own.
class MotionReportTimeline extends StatelessWidget {
  const MotionReportTimeline({super.key, required this.playback});

  final MotionReportPlayback playback;

  List<ReportRepetition> get _reps => playback.repetitions;

  void _tap(double share) {
    if (_reps.isEmpty) return;
    final double ms =
        share * playback.duration.inMilliseconds -
        playback.track.start.inMilliseconds;
    int nearest = 0;
    double distance = double.infinity;
    for (int index = 0; index < _reps.length; index += 1) {
      final ReportRepetition rep = _reps[index];
      final double away = ms < rep.startMs
          ? rep.startMs - ms
          : ms > rep.endMs
          ? ms - rep.endMs
          : 0;
      if (away < distance) {
        distance = away;
        nearest = index;
      }
    }
    HapticUtils.selectionClick();
    unawaited(playback.showRepetition(nearest));
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final TextStyle? legend = text.labelMedium?.copyWith(color: Colors.white);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          label:
              'Timeline, ${_reps.length} '
              '${_reps.length == 1 ? 'repetition' : 'repetitions'}',
          hint: 'Use the previous and next buttons to move between them',
          excludeSemantics: true,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) =>
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (TapUpDetails details) =>
                      _tap(details.localPosition.dx / box.maxWidth),
                  child: SizedBox(
                    height: 60,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        RepaintBoundary(
                          child: CustomPaint(
                            painter: _MarksPainter(
                              playback: playback,
                              label: text.labelMedium!,
                              // The numbers sit inside marks of a fixed size.
                              scaler: MediaQuery.textScalerOf(
                                context,
                              ).clamp(maxScaleFactor: 1.3),
                            ),
                          ),
                        ),
                        RepaintBoundary(
                          child: CustomPaint(
                            painter: _PlayheadPainter(playback: playback),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ),
        ),
        if (_reps.any((rep) => rep.isBest || rep.needsAttention)) ...<Widget>[
          const SizedBox(height: 8),
          Wrap(
            spacing: 20,
            runSpacing: 6,
            children: <Widget>[
              if (_reps.any((rep) => rep.isBest))
                _LegendEntry(
                  label: 'Highest-scoring rep',
                  best: true,
                  style: legend,
                ),
              if (_reps.any((rep) => rep.needsAttention))
                _LegendEntry(
                  label: 'Rep to review',
                  best: false,
                  style: legend,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({
    required this.label,
    required this.best,
    required this.style,
  });

  final String label;
  final bool best;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      CustomPaint(size: const Size(22, 26), painter: _SwatchPainter(best)),
      const SizedBox(width: 8),
      Flexible(child: Text(label, style: style)),
    ],
  );
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.best);

  final bool best;

  @override
  void paint(Canvas canvas, Size size) => _paintMark(
    canvas,
    Rect.fromLTWH(0, 8, size.width, 16),
    best: best,
    attention: !best,
    current: false,
  );

  @override
  bool shouldRepaint(_SwatchPainter oldDelegate) => oldDelegate.best != best;
}

/// The highest-scoring repetition carries a pointer above it, and the one to
/// review is hollow, so neither depends on color.
void _paintMark(
  Canvas canvas,
  Rect rect, {
  required bool best,
  required bool attention,
  required bool current,
}) {
  final RRect shape = RRect.fromRectAndRadius(
    rect,
    Radius.circular(math.min(8, rect.width / 2)),
  );
  if (attention) {
    canvas
      ..drawRRect(shape, Paint()..color = _amber.withValues(alpha: 0.16))
      ..drawRRect(
        shape.deflate(1.25),
        Paint()
          ..color = _amber
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
  } else {
    canvas.drawRRect(
      shape,
      Paint()..color = best ? _teal : (current ? Colors.white : _plain),
    );
  }
  if (best) {
    final Offset tip = Offset(rect.center.dx, rect.top - 2);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 5, tip.dy - 6)
        ..lineTo(tip.dx + 5, tip.dy - 6)
        ..close(),
      Paint()..color = _teal,
    );
  }
}

class _MarksPainter extends CustomPainter {
  _MarksPainter({
    required this.playback,
    required this.label,
    required this.scaler,
  }) : super(repaint: playback.current);

  final MotionReportPlayback playback;
  final TextStyle label;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final double length = playback.duration.inMilliseconds.toDouble();
    if (length <= 0) return;
    final double middle = size.height / 2 + 3;
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        middle - 2,
        size.width,
        middle + 2,
        const Radius.circular(2),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.18),
    );
    final int origin = playback.track.start.inMilliseconds;
    final List<ReportRepetition> reps = playback.repetitions;
    for (int index = 0; index < reps.length; index += 1) {
      final ReportRepetition rep = reps[index];
      final double left = size.width * (origin + rep.startMs) / length;
      final double right = size.width * (origin + rep.endMs) / length;
      final bool current = playback.current.value == index;
      final double half = current ? 19 : 15;
      final Rect rect = Rect.fromLTRB(
        left + 1,
        middle - half,
        math.max(left + 7, right - 1),
        middle + half,
      );
      _paintMark(
        canvas,
        rect,
        best: rep.isBest,
        attention: rep.needsAttention,
        current: current,
      );
      final TextPainter number = TextPainter(
        text: TextSpan(
          text: '${rep.index}',
          style: label.copyWith(color: rep.needsAttention ? _amber : _ink),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      if (number.width + 6 <= rect.width) {
        number.paint(
          canvas,
          rect.center - Offset(number.width / 2, number.height / 2),
        );
      }
      number.dispose();
    }
  }

  @override
  bool shouldRepaint(_MarksPainter oldDelegate) =>
      oldDelegate.playback != playback || oldDelegate.label != label;
}

class _PlayheadPainter extends CustomPainter {
  _PlayheadPainter({required this.playback})
    : super(repaint: playback.position);

  final MotionReportPlayback playback;

  @override
  void paint(Canvas canvas, Size size) {
    final int length = playback.duration.inMilliseconds;
    if (length <= 0) return;
    final double x =
        size.width *
        (playback.position.value.inMilliseconds / length).clamp(0.0, 1.0);
    final RRect line = RRect.fromLTRBR(
      x - 1.5,
      4,
      x + 1.5,
      size.height,
      const Radius.circular(1.5),
    );
    canvas
      ..drawRRect(line.inflate(1.5), Paint()..color = _ink)
      ..drawRRect(line, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PlayheadPainter oldDelegate) =>
      oldDelegate.playback != playback;
}
