import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// True when text is large enough that content placed side by side no longer
/// fits, from about 1.4 times the default.
///
/// Screens that use it change their layout: a row becomes a column, a grid
/// becomes a list, and an action moves below the text it belongs to.
bool usesLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) >= 14;

/// The number of columns for a grid of short labels: [normal] at the default
/// size, fewer as text grows, and one at the largest sizes.
int adaptiveColumns(BuildContext context, {int normal = 3}) {
  final double scale = MediaQuery.textScalerOf(context).scale(10) / 10;
  if (scale < 1.3) return normal;
  if (scale < 1.9) return normal > 2 ? 2 : normal;
  return 1;
}

/// A main text with a value or an action beside it. The two stack when text is
/// large.
class AdaptiveRow extends StatelessWidget {
  const AdaptiveRow({
    super.key,
    required this.child,
    required this.trailing,
    this.gap = AppSpace.s3,
    this.stackedGap = AppSpace.s2,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.stretchTrailing = false,
  });

  final Widget child;
  final Widget trailing;
  final double gap;
  final double stackedGap;
  final CrossAxisAlignment crossAxisAlignment;

  /// Gives [trailing] the full width when stacked, as a button wants.
  final bool stretchTrailing;

  @override
  Widget build(BuildContext context) {
    if (usesLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          SizedBox(height: stackedGap),
          stretchTrailing
              ? SizedBox(width: double.infinity, child: trailing)
              : trailing,
        ],
      );
    }
    return Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Expanded(child: child),
        SizedBox(width: gap),
        trailing,
      ],
    );
  }
}

/// Short facts about one thing, such as "3–5 repetitions · Seated". At large
/// text sizes each fact takes its own line.
class MetadataLine extends StatelessWidget {
  const MetadataLine(this.facts, {super.key, this.style});

  final List<String> facts;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    facts.join(usesLargeText(context) ? '\n' : ' · '),
    // The dot would be read aloud as a word.
    semanticsLabel: facts.join(', '),
    style: style ?? Theme.of(context).textTheme.bodyMedium,
  );
}

/// Credit for a video or a picture. It stays small next to the content it
/// belongs to, and it wraps in full.
class SourceCredit extends StatelessWidget {
  const SourceCredit(this.source, {super.key, this.color});

  /// The name of the source, without a "Source:" prefix.
  final String source;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    'Source: $source',
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: color ?? context.colors.textTertiary,
    ),
  );
}
