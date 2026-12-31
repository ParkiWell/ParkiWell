import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'choice_tile.dart';

/// One answer in a list of answers. `ChoiceTile` is the form for a grid of short
/// words.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.detail,
    this.trailing,
    this.exclusive = true,
    this.semanticLabel,
    this.semanticHint,
  });

  final String label;

  /// A second line that explains [label].
  final String? detail;
  final bool selected;

  /// True where one answer is possible, with a round mark. False where several
  /// are, with a square mark.
  final bool exclusive;

  /// A short value at the end, such as the number of records it would show.
  /// [semanticLabel] has to name it.
  final Widget? trailing;

  /// Read in place of [label] and [detail].
  final String? semanticLabel;
  final String? semanticHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final foreground = ChoiceSurface.foregroundOf(
      context,
      isSelected: selected,
    );
    final detail = this.detail;
    return Semantics(
      container: true,
      button: true,
      checked: selected,
      inMutuallyExclusiveGroup: exclusive,
      label: semanticLabel ?? [label, ?detail].join(', '),
      hint: semanticHint,
      onTap: onTap,
      excludeSemantics: true,
      child: ChoiceSurface(
        isSelected: selected,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight:
                (detail == null ? AppSpace.control : AppSpace.row) -
                ChoiceSurface.edge * 2,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s3,
              vertical: AppSpace.s2,
            ),
            child: Row(
              children: [
                ChoiceMark(isSelected: selected, isExclusive: exclusive),
                const SizedBox(width: AppSpace.s3),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _words(
                        context,
                        textTheme.bodyLarge?.copyWith(color: foreground),
                      ),
                      if (detail != null)
                        WholeWordText(
                          detail,
                          style: textTheme.bodyMedium?.copyWith(
                            color: selected ? foreground : null,
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing case final trailing?) ...[
                  const SizedBox(width: AppSpace.s2),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, TextStyle? style) {
    final bold = style?.copyWith(fontWeight: FontWeight.w700);
    final shown = selected
        ? bold
        : style?.copyWith(fontWeight: FontWeight.w500);
    if (!usesLargeText(context)) return Text(label, style: shown);
    // Bold words are wider. The size that fits them holds before the row is
    // selected as well, so nothing moves under the finger.
    return LayoutBuilder(
      builder: (context, box) => Text(
        label,
        style: shown,
        textScaler: wholeWordScaler(
          context,
          texts: [label],
          style: bold,
          width: box.maxWidth,
        ),
      ),
    );
  }
}
