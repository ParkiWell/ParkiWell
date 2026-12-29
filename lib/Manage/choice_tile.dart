import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/liquid_glass.dart';

/// A large choice that fills with blue when selected.
class ChoiceTile extends StatelessWidget {
  final String label;

  /// A second line, such as the time that a preset stands for.
  final String? detail;

  /// Read in place of [label] when [label] is shortened.
  final String? semanticLabel;
  final bool selected;

  /// True for one choice out of a group. False for a tile that switches on
  /// and off by itself, and null for a plain action.
  final bool? exclusive;
  final IconData? icon;
  final VoidCallback onTap;

  const ChoiceTile({
    super.key,
    required this.label,
    required this.onTap,
    this.detail,
    this.semanticLabel,
    this.selected = false,
    this.exclusive = true,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final foreground = selected ? colors.textOnPrimary : colors.textPrimary;
    final radius = BorderRadius.circular(AppRadius.control);
    final centered = detail == null;

    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          // Past this size a one-word label breaks in the middle of the
          // word, because the tiles sit side by side.
          textScaler: centered ? _scaler(context) : null,
          style: textTheme.bodyLarge?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (detail != null)
          Text(
            detail!,
            style: textTheme.bodyMedium?.copyWith(
              color: selected ? foreground : colors.textSecondary,
            ),
          ),
      ],
    );

    return Semantics(
      button: true,
      label: [semanticLabel ?? label, ?detail].join(', '),
      checked: exclusive == null ? null : selected,
      inMutuallyExclusiveGroup: exclusive ?? false,
      onTap: onTap,
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selected ? colors.primary : colors.surface,
            borderRadius: radius,
            border: Border.all(
              color: selected ? colors.primary : colors.hairline,
            ),
            boxShadow: surfaceShadow(context),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: centered ? 56 : 72),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: centered ? 8 : 18,
                    vertical: 12,
                  ),
                  child: centered
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (icon != null) ...[
                              Icon(icon, size: 20, color: foreground),
                              const SizedBox(width: 8),
                            ],
                            Flexible(child: text),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(child: text),
                            const SizedBox(width: 8),
                            Icon(
                              icon ??
                                  (selected
                                      ? AppIcons.checkCircle
                                      : AppIcons.circle),
                              size: 24,
                              color: selected ? foreground : colors.border,
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

TextScaler _scaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.8);

/// Lays out [children] in equal columns and rows of equal height.
///
/// The number of columns drops from [columns] as text grows, so that each
/// cell stays at least [minCellWidth] wide at the normal text size.
class ChoiceGrid extends StatelessWidget {
  final int columns;
  final double minCellWidth;
  final List<Widget> children;

  const ChoiceGrid({
    super.key,
    required this.columns,
    required this.minCellWidth,
    required this.children,
  });

  static const double gap = 12;

  @override
  Widget build(BuildContext context) {
    final needed = _scaler(context).scale(minCellWidth);
    return LayoutBuilder(
      builder: (context, box) {
        final fit = ((box.maxWidth + gap) / (needed + gap)).floor();
        final count = math.max(1, math.min(columns, fit));
        return Column(
          children: [
            for (var start = 0; start < children.length; start += count) ...[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + count; i++) ...[
                      if (i > start) const SizedBox(width: gap),
                      Expanded(
                        child: i < children.length
                            ? children[i]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// An error under the control it is about, announced when it appears.
class FieldError extends StatelessWidget {
  final String message;

  const FieldError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(AppIcons.warning, size: 22, color: colors.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
