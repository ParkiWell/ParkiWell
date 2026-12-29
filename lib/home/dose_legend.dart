import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Names the marks of a dose chart. The charts describe their days to a
/// screen reader in words, so the legend is only for sight.
class DoseLegend extends StatelessWidget {
  final List<(Widget mark, String label)> items;

  const DoseLegend(this.items, {super.key});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: context.colors.textSecondary);
    return ExcludeSemantics(
      child: Wrap(
        spacing: AppSpace.s4,
        runSpacing: AppSpace.s2,
        children: [
          for (final (mark, label) in items)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                mark,
                const SizedBox(width: AppSpace.s2),
                Flexible(child: Text(label, style: style)),
              ],
            ),
        ],
      ),
    );
  }
}
