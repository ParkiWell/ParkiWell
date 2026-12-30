import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'modern_button.dart';

/// A place that has no content yet: what is empty, what will appear, and the
/// one action that fills it.
///
/// It sits straight on the page, without a card or an illustration, so it does
/// not look more important than real content.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
    this.icon,
    this.isPrimary = true,
  });

  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? icon;

  /// False when the screen has another main action.
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: WholeWordText(title, style: textTheme.titleLarge),
        ),
        const SizedBox(height: AppSpace.s2),
        Text(body, style: textTheme.bodyMedium),
        if (actionLabel != null) ...[
          const SizedBox(height: AppSpace.s4),
          ModernButton(
            text: actionLabel!,
            icon: icon,
            isOutlined: !isPrimary,
            onPressed: onAction ?? () {},
          ),
        ],
      ],
    );
  }
}
