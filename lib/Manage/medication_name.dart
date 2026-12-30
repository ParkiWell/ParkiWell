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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final text = Text(
        name,
        style: style,
        textScaler: wholeWordScaler(
          context,
          texts: [name],
          style: style,
          width: box.maxWidth,
        ),
      );
      return trailing == null
          ? text
          : AdaptiveRow(stackedGap: 0, trailing: trailing!, child: text);
    },
  );
}
