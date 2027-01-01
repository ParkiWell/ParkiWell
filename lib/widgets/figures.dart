import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';

/// Numbers that lead a page or a card, each with what it counts beside it.
class KeyFigures extends StatelessWidget {
  const KeyFigures(this.figures, {super.key});

  final List<(int, String)> figures;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Wrap(
      spacing: AppSpace.s6,
      runSpacing: AppSpace.s1,
      children: <Widget>[
        for (final (int number, String unit) in figures)
          Text.rich(
            TextSpan(
              text: '$number',
              style: text.headlineMedium?.copyWith(
                color: context.colors.primary,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
              children: <InlineSpan>[
                TextSpan(text: ' $unit', style: text.bodyLarge),
              ],
            ),
          ),
      ],
    );
  }
}

/// A label with its value at the end of the line, read as one. The value goes
/// below the label where both do not fit in one line.
class LabeledValue extends StatelessWidget {
  const LabeledValue({
    super.key,
    required this.label,
    required this.value,
    this.semanticValue,
    this.labelStyle,
  });

  final String label;
  final String value;
  final TextStyle? labelStyle;

  /// Read in place of [value], such as "76 out of 100" for "76/100".
  final String? semanticValue;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: AppSpace.s3,
        children: <Widget>[
          Text(label, style: labelStyle ?? text.bodyLarge),
          Text(
            value,
            semanticsLabel: semanticValue,
            style: text.titleMedium?.copyWith(
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Labels with their values below each other.
class LabeledValues extends StatelessWidget {
  const LabeledValues(this.values, {super.key});

  final List<(String label, String value)> values;

  @override
  Widget build(BuildContext context) {
    // With large text a value stands below its label, and the space between two
    // pairs keeps them apart.
    final double gap = usesLargeText(context) ? AppSpace.s2 : AppSpace.s1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int index, (String label, String value))
            in values.indexed) ...<Widget>[
          if (index > 0) SizedBox(height: gap),
          LabeledValue(label: label, value: value),
        ],
      ],
    );
  }
}

/// One bar of [MeasureBars].
@immutable
class MeasureBar {
  const MeasureBar({
    required this.label,
    required this.value,
    required this.text,
    this.isReference = false,
  });

  final String label;
  final double value;

  /// The value with its unit, such as "45°".
  final String text;

  /// True for the demonstration. Its bar has an outline and no fill, so the two
  /// differ without color.
  final bool isReference;
}

/// Two or three values on one scale, below each other, with the number at the end
/// of each bar.
///
/// The scale starts at zero, so the lengths compare as the numbers do.
class MeasureBars extends StatelessWidget {
  const MeasureBars(this.bars, {super.key, this.scale});

  final List<MeasureBar> bars;

  /// The value of a full bar. Without it, the largest value fills its bar.
  final double? scale;

  static const double _thickness = 16;

  /// Least width of a full bar beside its label.
  static const double _shortestTrack = 96;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final bool large = usesLargeText(context);
    final double most =
        scale ??
        bars.fold(
          0,
          (double most, MeasureBar bar) => math.max(most, bar.value),
        );
    final TextStyle? number = theme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    double widthOf(String text, TextStyle? style) =>
        TextPainter.computeMaxIntrinsicWidth(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        ).ceilToDouble();
    final double labels = bars.fold(
      0,
      (double w, bar) => math.max(w, widthOf(bar.label, theme.bodyLarge)),
    );
    final double numbers = bars.fold(
      0,
      (double w, bar) => math.max(w, widthOf(bar.text, number)),
    );
    Widget track(MeasureBar bar) => SizedBox(
      height: _thickness,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: most <= 0
              ? 0
              : (bar.value / most).clamp(0.0, 1.0).toDouble(),
          child: DecoratedBox(
            decoration: barDecoration(context, isReference: bar.isReference),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    Widget chart({required bool stacks}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int index, MeasureBar bar) in bars.indexed) ...<Widget>[
          if (index > 0) SizedBox(height: stacks ? AppSpace.s3 : AppSpace.s2),
          MergeSemantics(
            child: stacks
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(bar.label, style: theme.bodyLarge),
                          ),
                          const SizedBox(width: AppSpace.s2),
                          Text(bar.text, style: number),
                        ],
                      ),
                      const SizedBox(height: AppSpace.s1),
                      track(bar),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      SizedBox(
                        width: labels,
                        child: Text(bar.label, style: theme.bodyLarge),
                      ),
                      const SizedBox(width: AppSpace.s3),
                      Expanded(child: track(bar)),
                      const SizedBox(width: AppSpace.s3),
                      SizedBox(
                        width: numbers,
                        child: Text(
                          bar.text,
                          textAlign: TextAlign.end,
                          style: number,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ],
    );
    if (large) return chart(stacks: true);
    // Long labels leave no room for a bar beside them.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) => chart(
        stacks:
            labels + numbers + AppSpace.s3 * 2 + _shortestTrack > box.maxWidth,
      ),
    );
  }
}

/// The fill of a value, or the outline of a reference, in a chart of bars.
BoxDecoration barDecoration(BuildContext context, {required bool isReference}) {
  final AppColors colors = context.colors;
  final BorderRadius corners = BorderRadius.circular(5);
  return isReference
      ? BoxDecoration(
          borderRadius: corners,
          color: colors.surfaceVariant,
          border: Border.all(color: colors.border, width: AppEdge.strong),
        )
      : BoxDecoration(borderRadius: corners, color: colors.chartLine);
}
