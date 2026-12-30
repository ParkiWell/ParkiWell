import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart' show scaledIconSize;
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
          style: textTheme.titleSmall?.copyWith(color: foreground),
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
                child: _Checked(
                  isShown: centered && selected,
                  color: foreground,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: centered ? 6 : AppSpace.s4,
                      vertical: AppSpace.s3,
                    ),
                    child: centered
                        ? Center(child: text)
                        : Row(
                            children: [
                              Expanded(child: text),
                              const SizedBox(width: 8),
                              Icon(
                                icon ??
                                    (selected
                                        ? AppIcons.checkCircle
                                        : AppIcons.circle),
                                size: scaledIconSize(context, 24),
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
      ),
    );
  }
}

/// Puts a small check in the corner of a selected tile, so the selection shows
/// without color and the label keeps its place.
class _Checked extends StatelessWidget {
  final bool isShown;
  final Color color;
  final Widget child;

  const _Checked({
    required this.isShown,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (isShown)
        PositionedDirectional(
          top: 6,
          end: 8,
          child: Icon(AppIcons.check, size: 14, color: color),
        ),
    ],
  );
}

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
    // Measured at a text size, because larger sizes grow by a smaller share.
    final needed =
        MediaQuery.textScalerOf(context).scale(10) / 10 * minCellWidth;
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
      padding: const EdgeInsets.only(top: AppSpace.s2),
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              AppIcons.warning,
              size: scaledIconSize(context, 22),
              color: colors.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
