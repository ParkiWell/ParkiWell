import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A form control with a label that stays above it.
///
/// A placeholder disappears once someone types, so it cannot name a field. The
/// label also names [child] for a screen reader.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.help,
  });

  /// Add "(optional)" when the person may leave it empty.
  final String label;
  final Widget child;

  /// A requirement or an explanation, between the label and the control.
  final String? help;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Text(label, style: textTheme.titleSmall)),
        if (help != null) ...[
          const SizedBox(height: 2),
          Text(
            help!,
            style: textTheme.bodySmall?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: AppSpace.s2),
        Semantics(label: label, child: child),
      ],
    );
  }
}
