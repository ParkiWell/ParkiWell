import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

/// One option in a set of topics or orders.
///
/// The selected state shows a filled shape and a check, so it does not
/// depend on color alone.
class ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = selected ? colors.textOnPrimary : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? context.filledButtonColor : colors.surface,
        // A full capsule on one line. Two lines keep the same corners.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: selected
              ? BorderSide.none
              : BorderSide(color: colors.border, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(
                      AppIcons.check,
                      size: scaledIconSize(context, 16),
                      color: foreground,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: WholeWordText(
                      label,
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge?.copyWith(color: foreground),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
