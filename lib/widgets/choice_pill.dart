import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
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
      isPill: true,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: ChoiceSurface(
        isSelected: selected,
        isPill: true,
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
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: WholeWordText(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: foreground,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
