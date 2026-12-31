import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

/// What to do, in order. Each step has its number in a circle, so that a person
/// can look away and find the place again.
class NumberedSteps extends StatelessWidget {
  const NumberedSteps(this.steps, {super.key, this.closing});

  final List<String> steps;

  /// What the steps make together, such as one repetition. It has a picture in the
  /// column of the numbers.
  final Fact? closing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final size = scaledIconSize(context, 32);
    return _Lines([
      for (final (index, step) in steps.indexed)
        _Line(
          markSize: size,
          mark: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primaryTint,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                '${index + 1}',
                // The number stays inside its circle.
                textScaler: TextScaler.linear(size / 32),
                style: textTheme.titleSmall?.copyWith(
                  color: colors.onPrimaryTint,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
            ),
          ),
          text: step,
          semanticsLabel: 'Step ${index + 1}. $step',
        ),
      if (closing case (final icon, final text))
        _Line(
          markSize: size,
          mark: Icon(
            icon,
            size: scaledIconSize(context, 24),
            color: colors.primary,
          ),
          text: text,
        ),
    ]);
  }
}

/// Short points without an order, each with a picture of what it is about.
class IconLines extends StatelessWidget {
  const IconLines(this.lines, {super.key, this.color, this.textColor});

  final List<Fact> lines;

  /// The color of the icons.
  final Color? color;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final size = scaledIconSize(context, 24);
    return _Lines([
      for (final (icon, text) in lines)
        _Line(
          markSize: size,
          mark: Icon(icon, size: size, color: color ?? context.colors.primary),
          text: text,
          color: textColor,
        ),
    ]);
  }
}

class _Lines extends StatelessWidget {
  const _Lines(this.lines);

  final List<Widget> lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, line) in lines.indexed) ...[
        if (index > 0) const SizedBox(height: AppSpace.s3),
        line,
      ],
    ],
  );
}

/// A mark beside words. The mark is on the middle of a single line, and on the
/// first line of several.
class _Line extends StatelessWidget {
  const _Line({
    required this.markSize,
    required this.mark,
    required this.text,
    this.color,
    this.semanticsLabel,
  });

  final double markSize;
  final Widget mark;
  final String text;
  final Color? color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge!;
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    final above = (line - markSize) / 2;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: above > 0 ? above : 0),
          child: ExcludeSemantics(
            child: SizedBox.square(dimension: markSize, child: mark),
          ),
        ),
        const SizedBox(width: AppSpace.s3),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: above < 0 ? -above : 0),
            child: WholeWordText(
              text,
              style: style.copyWith(color: color),
              semanticsLabel: semanticsLabel,
            ),
          ),
        ),
      ],
    );
  }
}
