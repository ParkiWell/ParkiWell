import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;
import 'choice_tile.dart';

/// One option in a row of short topics or filters.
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
    final foreground = ChoiceSurface.foregroundOf(
      context,
      isSelected: selected,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: ChoiceSurface(
        isSelected: selected,
        radius: AppRadius.chip,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpace.target - ChoiceSurface.edge * 2,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.s4,
              vertical: AppSpace.s2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  Icon(
                    AppIcons.check,
                    size: scaledIconSize(context, 16),
                    color: foreground,
                  ),
                  const SizedBox(width: AppSpace.s2),
                ],
                Flexible(
                  child: WholeWordText(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: foreground,
                      fontWeight: selected ? null : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
