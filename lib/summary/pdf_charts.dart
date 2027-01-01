/// The charts of the PDF. Their shapes tell them apart without color, so they can
/// be printed or copied in gray.
library;

import 'dart:math' as math;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'pdf_style.dart';
import 'summary_blocks.dart';

/// Fills [box] in the way that stands for [fill].
void drawFill(PdfGraphics canvas, PdfRect box, SummaryFill fill) {
  if (box.width <= 0) return;
  if (fill == SummaryFill.solid) {
    canvas
      ..setFillColor(accent)
      ..drawBox(box)
      ..fillPath();
    return;
  }
  const line = 0.8;
  if (fill == SummaryFill.striped) {
    canvas
      ..saveContext()
      ..drawBox(box)
      ..clipPath()
      ..setStrokeColor(accent)
      ..setLineWidth(1.1);
    for (var x = box.left - box.height; x < box.right; x += 2.8) {
      canvas.drawLine(x, box.bottom, x + box.height, box.top);
    }
    canvas
      ..strokePath()
      ..restoreContext();
  }
  canvas
    ..setStrokeColor(fill == SummaryFill.striped ? accent : strongRule)
    ..setLineWidth(line)
    ..drawRect(
      box.left + line / 2,
      box.bottom + line / 2,
      math.max(0.1, box.width - line),
      box.height - line,
    )
    ..strokePath();
}

/// The parts of one bar beside each other.
class BarShape extends pw.Widget {
  BarShape({
    required this.values,
    required this.fills,
    required this.unit,
    required this.height,
  });

  final List<int> values;
  final List<SummaryFill> fills;

  /// The width of one dose or one session.
  final double unit;
  final double height;

  static const double _gap = 1.2;

  /// A single skipped dose still shows its stripes.
  static const double _narrowest = 3;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) => box = PdfRect(0, 0, constraints.maxWidth, height);

  @override
  void paint(pw.Context context) {
    super.paint(context);
    var x = box!.left;
    for (final (index, value) in values.indexed) {
      if (value == 0) continue;
      final width = math.max(_narrowest, value * unit - _gap);
      drawFill(
        context.canvas,
        PdfRect(x, box!.bottom, width, height),
        fills[index],
      );
      x += width + _gap;
    }
  }
}

/// The sign of a part of the bars, for their titles.
class FillSign extends pw.Widget {
  FillSign(this.fill);

  final SummaryFill fill;
  static const double size = 7.5;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) => box = const PdfRect(0, 0, size, size);

  @override
  void paint(pw.Context context) {
    super.paint(context);
    drawFill(context.canvas, box!, fill);
  }
}

const double _labelSize = denseSize;
const double _plotHeight = 56;
const double _abovePlot = 7;
const double _belowPlot = 7;
const double _dateHeight = 15;

double _widthOf(String text, PdfFont font) =>
    font.stringMetrics(text).advanceWidth * _labelSize;

/// The labels at the left of a plot, each beside its level.
class LevelLabels extends pw.Widget {
  LevelLabels(this.levels, {required this.font});

  final List<String> levels;
  final pw.Font font;
  static const double _gap = 8;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    final font = this.font.getFont(context);
    final widest = levels
        .map((label) => _widthOf(label, font))
        .reduce(math.max);
    box = PdfRect(
      0,
      0,
      widest + _gap,
      _abovePlot + _plotHeight + _belowPlot + _dateHeight,
    );
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final font = this.font.getFont(context);
    final bottom = box!.top - _abovePlot - _plotHeight;
    context.canvas.setFillColor(softInk);
    for (final (index, label) in levels.indexed) {
      context.canvas.drawString(
        font,
        _labelSize,
        label,
        box!.right - _gap - _widthOf(label, font),
        bottom + _plotHeight * index / (levels.length - 1) - _labelSize * 0.34,
      );
    }
  }
}

/// One plot of [SummaryPlots]: a mark for each entry, on its day and its level.
class PlotShape extends pw.Widget {
  PlotShape(this.plot, this.frame, {required this.font});

  final SummaryPlot plot;
  final SummaryPlots frame;
  final pw.Font font;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) => box = PdfRect(
    0,
    0,
    constraints.maxWidth,
    _abovePlot + _plotHeight + _belowPlot + _dateHeight,
  );

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final canvas = context.canvas;
    final font = this.font.getFont(context);
    final PdfRect(:left, :right, :top) = box!;
    final bottom = top - _abovePlot - _plotHeight;
    final axis = bottom - _belowPlot;
    final slot = (right - left) / frame.days;
    double centerOf(int day) => left + slot * (day + 0.5);

    // A line for each level, and a short one for each day under the plot.
    canvas
      ..setStrokeColor(rule)
      ..setLineWidth(0.5);
    final gap = _plotHeight / (plot.levels.length - 1);
    for (var i = 0; i < plot.levels.length; i++) {
      canvas.drawLine(left, bottom + gap * i, right, bottom + gap * i);
    }
    canvas
      ..strokePath()
      ..setStrokeColor(strongRule)
      ..drawLine(left, axis, right, axis);
    if (slot >= 3) {
      for (var day = 0; day < frame.days; day++) {
        canvas.drawLine(centerOf(day), axis, centerOf(day), axis + 1.8);
      }
    }

    final dates = frame.placeDates(
      left: left,
      right: right,
      widthOf: (label) => _widthOf(label, font),
      gap: 8,
    );
    for (final date in dates) {
      canvas.drawLine(date.center, axis, date.center, axis - 3);
    }
    canvas
      ..strokePath()
      ..setFillColor(softInk);
    for (final (center: _, :start, :label) in dates) {
      canvas.drawString(font, _labelSize, label, start, axis - 3 - _labelSize);
    }

    final radius = (slot * 0.42).clamp(1.8, 2.8);
    for (final (:day, :level, :index, :count) in plot.marks) {
      // Marks of the same day and level stand above each other.
      final apart = math.min(radius * 2 + 0.6, gap / count);
      final x = centerOf(day);
      final y =
          bottom + _plotHeight * level + (index - (count - 1) / 2) * apart;
      canvas
        ..setFillColor(PdfColors.white)
        ..drawEllipse(x, y, radius + 0.7, radius + 0.7)
        ..fillPath()
        ..setFillColor(accent)
        ..drawEllipse(x, y, radius, radius)
        ..fillPath();
    }
  }
}
