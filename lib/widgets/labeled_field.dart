import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A form control with a label that stays above it.
///
/// A placeholder disappears once someone types, so it cannot name a field. The
/// label also names [child] for a screen reader. With [isGroup] the label is a
/// heading, so someone can jump past a group of choices.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.help,
    this.isGroup = false,
  });

  /// Add "(optional)" when the person may leave it empty.
  final String label;
  final Widget child;

  /// A requirement or an explanation, between the label and the control.
  final String? help;

  /// True when [child] holds several controls, such as a set of choices.
  final bool isGroup;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final name = Text(label, style: textTheme.titleSmall);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isGroup)
          Semantics(header: true, child: name)
        else
          ExcludeSemantics(child: name),
        if (help != null) ...[
          const SizedBox(height: AppSpace.hair),
          Text(
            help!,
            style: textTheme.bodySmall?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: AppSpace.s2),
        if (isGroup) child else Semantics(label: label, child: child),
      ],
    );
  }
}
