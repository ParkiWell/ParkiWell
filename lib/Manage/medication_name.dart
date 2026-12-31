import 'package:flutter/material.dart';

import '../widgets/adaptive_layout.dart';

/// The name of a medication, which never breaks inside a word.
///
/// Some names are one long word, and on a small phone they reach the edge of a
/// row at ordinary text sizes too. This measures the name at every size, so it
/// cannot stand in a parent that asks for its height first, such as an
/// `IntrinsicHeight`.
class MedicationName extends StatelessWidget {
  final String name;
  final TextStyle? style;

  /// Stands at the end of the line, or below the name when both do not fit.
  final Widget? trailing;

  const MedicationName(this.name, {super.key, this.style, this.trailing});

  /// How much smaller large text may get to keep the name on one line. A name
  /// such as "Carbidopa-Levodopa" otherwise takes two in every row of a list.
  static const double _smallestShare = 0.8;

  TextScaler _scalerFor(BuildContext context, double width) {
    if (usesLargeText(context)) {
      final wanted = MediaQuery.textScalerOf(context);
      final oneLine = wholeWordScaler(
        context,
        // One word, so the whole name has to fit the line.
        texts: [name.replaceAll(RegExp(r'[\s\-/]'), '\u00A0')],
        style: style,
        width: width,
      );
      if (oneLine.scale(10) >= wanted.scale(10) * _smallestShare) {
        return oneLine;
      }
    }
    return wholeWordScaler(context, texts: [name], style: style, width: width);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final text = Text(
        name,
        style: style,
        textScaler: _scalerFor(context, box.maxWidth),
      );
      return trailing == null
          ? text
          : AdaptiveRow(stackedGap: 0, trailing: trailing!, child: text);
    },
  );
}
