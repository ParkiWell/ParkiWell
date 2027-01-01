/// The charts of a health summary on a phone. See `pdf_charts.dart` for the same
/// ones on paper.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import 'summary_blocks.dart';

/// Fills [box] in the way that stands for [fill], as on paper.
void _drawFill(Canvas canvas, Rect box, SummaryFill fill, AppColors colors) {
  final ink = Paint()..color = colors.chartLine;
  if (fill == SummaryFill.solid) {
    canvas.drawRect(box, ink);
    return;
  }
  if (fill == SummaryFill.striped) {
    canvas
      ..save()
      ..clipRect(box);
    for (var x = box.left - box.height; x < box.right; x += 4.5) {
      canvas.drawLine(
        Offset(x, box.bottom),
        Offset(x + box.height, box.top),
        ink..strokeWidth = 1.6,
      );
    }
    canvas.restore();
  }
  canvas.drawRect(
    box.deflate(0.6),
    Paint()
      ..color = fill == SummaryFill.striped ? colors.chartLine : colors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2,
  );
}

/// The sign of a part of the bars.
class _FillSign extends StatelessWidget {
  const _FillSign(this.fill, {required this.size});

  final SummaryFill fill;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _BarPainter(
      values: const [1],
      fills: [fill],
      unit: size + _BarPainter.gap,
      colors: context.colors,
    ),
  );
}

/// What each part of the bars stands for, above them.
class BarKey extends StatelessWidget {
  const BarKey(this.bars, {super.key});

  final SummaryBars bars;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final size = MediaQuery.textScalerOf(context).scale(13).clamp(13.0, 24.0);
    // Each row says the names again for a screen reader.
    return ExcludeSemantics(
      child: Wrap(
        spacing: AppSpace.s4,
        runSpacing: AppSpace.s1,
        children: [
          for (final (:label, :fill) in bars.series)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _FillSign(fill, size: size),
                const SizedBox(width: AppSpace.s2),
                Flexible(child: WholeWordText(label, style: style)),
              ],
            ),
        ],
      ),
    );
  }
}

/// One row of [bars]: its label, its bar, and its numbers. Where they do not fit
/// beside each other, they stack, and each number has its name.
class BarRow extends StatelessWidget {
  const BarRow(this.bars, this.index, {super.key});

  final SummaryBars bars;
  final int index;

  static const double _height = 14;
  static const double _widestUnit = 24;

  /// Bars that are shorter than this are hard to compare.
  static const double _shortest = 64;

  @override
  Widget build(BuildContext context) {
    final (:label, :values) = bars.rows[index];
    final textTheme = Theme.of(context).textTheme;
    final numbers = [
      for (final (index, value) in values.indexed)
        '${bars.series[index].label}: $value',
    ];
    final large = usesLargeText(context);
    return Semantics(
      label: [label, ...numbers].join('. '),
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: large ? AppSpace.s2 : AppSpace.s1,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final style = textTheme.bodyMedium!.copyWith(
              color: context.colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
            double widest(Iterable<String> texts) => texts
                .map((text) => _widthOf(context, text, style))
                .reduce(math.max);
            final labelWidth = widest(bars.rows.map((row) => row.label));
            final numberWidth =
                widest(bars.rows.expand((row) => row.values.map((v) => '$v'))) +
                AppSpace.s3;
            final barWidth =
                box.maxWidth -
                labelWidth -
                AppSpace.s3 -
                numberWidth * values.length;
            if (large || barWidth < _shortest) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WholeWordText(label, style: textTheme.titleSmall),
                  const SizedBox(height: AppSpace.s1),
                  _bar(context, box.maxWidth),
                  const SizedBox(height: AppSpace.s1),
                  Wrap(
                    spacing: AppSpace.s4,
                    children: [
                      for (final number in numbers)
                        WholeWordText(number, style: textTheme.bodyMedium),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                SizedBox(
                  width: labelWidth + AppSpace.s3,
                  child: Text(label, style: style, softWrap: false),
                ),
                SizedBox(width: barWidth, child: _bar(context, barWidth)),
                for (final value in values)
                  SizedBox(
                    width: numberWidth,
                    child: Text(
                      '$value',
                      textAlign: TextAlign.end,
                      style: value == 0
                          ? style.copyWith(color: context.colors.textTertiary)
                          : style,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, double width) => CustomPaint(
    size: Size(width, _height),
    painter: _BarPainter(
      values: bars.rows[index].values,
      fills: [for (final item in bars.series) item.fill],
      unit: math.min(_widestUnit, width / bars.most),
      colors: context.colors,
    ),
  );
}

double _widthOf(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width.ceilToDouble();
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.values,
    required this.fills,
    required this.unit,
    required this.colors,
  });

  final List<int> values;
  final List<SummaryFill> fills;
  final double unit;
  final AppColors colors;

  static const double gap = 1.5;

  /// A single skipped dose still shows its stripes.
  static const double _narrowest = 4;

  @override
  void paint(Canvas canvas, Size size) {
    var x = 0.0;
    for (final (index, value) in values.indexed) {
      if (value == 0) continue;
      final width = math.max(_narrowest, value * unit - gap);
      _drawFill(
        canvas,
        Rect.fromLTWH(x, 0, width, size.height),
        fills[index],
        colors,
      );
      x += width + gap;
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.values != values || old.unit != unit || old.colors != colors;
}

/// One plot with its title. The records below it say the same in words, so its
/// marks need no touch.
class PlotView extends StatelessWidget {
  const PlotView(this.plot, this.frame, {super.key});

  final SummaryPlot plot;
  final SummaryPlots frame;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    // The labels share the drawing with the marks, so they stop growing early.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);
    return Semantics(
      container: true,
      image: true,
      label: plot.description,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WholeWordText(plot.title, style: textTheme.titleSmall),
          const SizedBox(height: AppSpace.s1),
          CustomPaint(
            size: Size.fromHeight(118 + scaler.scale(10) * 2.2),
            painter: _PlotPainter(
              plot: plot,
              frame: frame,
              colors: context.colors,
              style: DefaultTextStyle.of(context).style.merge(
                textTheme.labelSmall!.copyWith(
                  color: context.colors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              scaler: scaler,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlotPainter extends CustomPainter {
  _PlotPainter({
    required this.plot,
    required this.frame,
    required this.colors,
    required this.style,
    required this.scaler,
  });

  final SummaryPlot plot;
  final SummaryPlots frame;
  final AppColors colors;
  final TextStyle style;
  final TextScaler scaler;

  TextPainter _words(String text) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final labels = plot.levels.map(_words).toList();
    final left =
        labels.map((label) => label.width).reduce(math.max) + AppSpace.s2;
    final dateHeight = scaler.scale(10) * 2.2;
    final top = labels.first.height / 2;
    final axis = size.height - dateHeight;
    final bottom = axis - 11;
    final gap = (bottom - top) / (labels.length - 1);
    final slot = (size.width - left) / frame.days;
    double centerOf(int day) => left + slot * (day + 0.5);

    final line = Paint()
      ..color = colors.divider
      ..strokeWidth = 1;
    for (final (index, label) in labels.indexed) {
      final y = bottom - gap * index;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), line);
      label
        ..paint(
          canvas,
          Offset(left - AppSpace.s2 - label.width, y - label.height / 2),
        )
        ..dispose();
    }
    final edge = Paint()
      ..color = colors.border
      ..strokeWidth = 1;
    canvas.drawLine(Offset(left, axis), Offset(size.width, axis), edge);
    if (slot >= 5) {
      for (var day = 0; day < frame.days; day++) {
        final x = centerOf(day);
        canvas.drawLine(Offset(x, axis - 3), Offset(x, axis), edge);
      }
    }

    final words = {
      for (final (day: _, :label) in frame.dates) label: _words(label),
    };
    for (final (:center, :start, :label) in frame.placeDates(
      left: left,
      right: size.width,
      widthOf: (label) => words[label]!.width,
      gap: AppSpace.s2,
    )) {
      canvas.drawLine(Offset(center, axis), Offset(center, axis + 4), edge);
      words[label]!.paint(canvas, Offset(start, axis + 5));
    }
    for (final label in words.values) {
      label.dispose();
    }

    final radius = (slot * 0.42).clamp(2.6, 4.5);
    final ring = Paint()..color = colors.surface;
    final dot = Paint()..color = colors.chartLine;
    for (final (:day, :level, :index, :count) in plot.marks) {
      // Marks of the same day and level stand above each other.
      final apart = math.min(radius * 2 + 1, gap / count);
      final center = Offset(
        centerOf(day),
        bottom - (bottom - top) * level - (index - (count - 1) / 2) * apart,
      );
      canvas
        ..drawCircle(center, radius + 1.2, ring)
        ..drawCircle(center, radius, dot);
    }
  }

  @override
  bool shouldRepaint(_PlotPainter old) =>
      old.plot != plot ||
      old.colors != colors ||
      old.scaler != scaler ||
      old.style != style;
}
