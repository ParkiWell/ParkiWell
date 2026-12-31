import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';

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
  const MeasureBars(this.bars, {super.key});

  final List<MeasureBar> bars;

  static const double _thickness = 16;

  @override
  Widget build(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    final bool large = usesLargeText(context);
    final double most = bars.fold(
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
            decoration: _barDecoration(context, isReference: bar.isReference),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int index, MeasureBar bar) in bars.indexed) ...<Widget>[
          if (index > 0) SizedBox(height: large ? AppSpace.s3 : AppSpace.s2),
          MergeSemantics(
            child: large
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
  }
}

BoxDecoration _barDecoration(
  BuildContext context, {
  required bool isReference,
}) {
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

/// One column of [MeasureColumns].
@immutable
class MeasureColumn {
  const MeasureColumn({
    required this.name,
    required this.spoken,
    this.detail,
    this.value,
  });

  /// Stands under the column, such as "1".
  final String name;

  /// Under [name], such as the side of a repetition.
  final String? detail;

  /// The whole column for a screen reader.
  final String spoken;

  /// Null when it was not measured. The column is then an empty place.
  final double? value;
}

/// Values beside each other over one dashed line for the demonstration.
///
/// A tap selects a column. The page then shows what belongs to it below the
/// chart, so nothing has to fit into the chart that a finger would cover.
class MeasureColumns extends StatelessWidget {
  const MeasureColumns({
    super.key,
    required this.columns,
    required this.reference,
    required this.onSelect,
    this.selected,
    this.unit = '°',
  });

  final List<MeasureColumn> columns;

  /// The value of the demonstration. Null leaves the line out.
  final double? reference;
  final int? selected;

  /// Null for a chart that opens nothing.
  final ValueChanged<int>? onSelect;
  final String unit;

  static const double _plot = 120;

  /// Widest a column grows, so that three of them do not look like blocks.
  static const double _widest = 44;

  /// Room for a number such as "104°" at the normal text size.
  static const double _narrowest = 38;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme theme = Theme.of(context).textTheme;
    // The numbers have the width of a column. A wider column would move more of a
    // long session out of view.
    final TextScaler small = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.8);
    final TextStyle? number = theme.labelMedium?.copyWith(
      color: colors.textPrimary,
      height: 1.2,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final double line = small.scale(number?.fontSize ?? 15) * 1.2;
    final double most = <double>[
      reference ?? 0,
      for (final MeasureColumn column in columns) column.value ?? 0,
    ].reduce(math.max);
    double heightOf(double value) => most <= 0 ? 0 : _plot * value / most;
    final bool hasDetails = columns.any((column) => column.detail != null);
    // The numbers stand below the columns, where the dashed line cannot cross
    // them.
    final double below = line * (hasDetails ? 3 : 2) + AppSpace.s1 * 2;
    // A long session scrolls sideways before its numbers get too small to read.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double needed = columns.length * small.scale(_narrowest);
        final Widget chart = SizedBox(
          width: math.max(needed, box.maxWidth),
          height: AppSpace.s2 * 2 + _plot + below,
          child: _chart(context, small, number, line, below, heightOf, most),
        );
        return needed <= box.maxWidth
            ? chart
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: chart,
              );
      },
    );
  }

  Widget _chart(
    BuildContext context,
    TextScaler small,
    TextStyle? number,
    double line,
    double below,
    double Function(double value) heightOf,
    double most,
  ) {
    final AppColors colors = context.colors;
    return Stack(
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final (int index, MeasureColumn column) in columns.indexed)
              Expanded(
                child: Semantics(
                  container: true,
                  button: onSelect != null ? true : null,
                  selected: onSelect != null ? index == selected : null,
                  label: column.spoken,
                  onTap: onSelect == null ? null : () => onSelect!(index),
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onSelect == null
                        ? null
                        : () {
                            HapticUtils.selectionClick();
                            onSelect!(index);
                          },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: index == selected ? colors.primaryTint : null,
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.s2,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            if (column.value case final double value)
                              Container(
                                height: math.max(4, heightOf(value)),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                constraints: const BoxConstraints(
                                  maxWidth: _widest,
                                ),
                                decoration: _barDecoration(
                                  context,
                                  isReference: false,
                                ),
                              ),
                            SizedBox(
                              height: below,
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpace.s1,
                                ),
                                child: Column(
                                  children: <Widget>[
                                    _words(
                                      column.value == null
                                          ? null
                                          : '${column.value!.round()}$unit',
                                      small,
                                      number?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                      line,
                                    ),
                                    for (final String text in <String>[
                                      column.name,
                                      ?column.detail,
                                    ])
                                      // Two names that fill their columns would
                                      // read as one.
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                        ),
                                        child: _words(
                                          text,
                                          small,
                                          number?.copyWith(
                                            color: colors.textSecondary,
                                          ),
                                          line,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (reference case final double reference when most > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: AppSpace.s2 + below + heightOf(reference) - 1,
            child: IgnorePointer(
              child: CustomPaint(
                size: const Size.fromHeight(2),
                painter: DashedLinePainter(colors.textSecondary),
              ),
            ),
          ),
      ],
    );
  }

  /// One line below a column. Without a number it shows that nothing was seen.
  static Widget _words(
    String? text,
    TextScaler scaler,
    TextStyle? style,
    double height,
  ) => SizedBox(
    height: height,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: text == null
          ? Icon(AppIcons.hide, size: height, color: style?.color)
          : Text(text, textScaler: scaler, maxLines: 1, style: style),
    ),
  );
}

/// A level line of dashes, for the value of the demonstration.
class DashedLinePainter extends CustomPainter {
  const DashedLinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final double y = size.height / 2;
    for (double x = 1; x < size.width; x += 9) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 4, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(DashedLinePainter old) => old.color != color;
}

/// The dashed line of a chart and what it stands for.
class DashedLineKey extends StatelessWidget {
  const DashedLineKey({super.key, required this.degrees});

  /// The range of the demonstration. Null when it is only known as the whole of
  /// a share.
  final int? degrees;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = Theme.of(context).textTheme.bodyMedium!;
    final double line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        (style.height ?? 1.2);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // In the middle of the first line.
        SizedBox(
          width: 24,
          height: line,
          child: Center(
            child: CustomPaint(
              size: const Size(24, 2),
              painter: DashedLinePainter(context.colors.textSecondary),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.s2),
        Flexible(
          child: Text(
            degrees == null ? 'Demonstration' : 'Demonstration: $degrees°',
            style: style,
          ),
        ),
      ],
    );
  }
}

/// The range of one session above its day, such as "Dec 20". The year follows
/// when it is another one.
MeasureColumn sessionColumn(DateTime completedAt, int degrees) {
  final DateTime at = completedAt.toLocal();
  final String day = '${logMonthNames[at.month - 1].substring(0, 3)} ${at.day}';
  final String? year = at.year == DateTime.now().year ? null : '${at.year}';
  return MeasureColumn(
    name: day,
    detail: year,
    value: degrees.toDouble(),
    spoken: '${<String>[day, ?year].join(', ')}: $degrees degrees',
  );
}
