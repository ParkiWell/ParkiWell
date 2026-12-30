import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;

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
    // Words are far narrower than a tile at ordinary sizes.
    if (!usesLargeText(context)) return _build(context, null);
    final cell = _CellWidth.of(context);
    if (cell != null) return _build(context, cell);
    return LayoutBuilder(
      builder: (context, box) => _build(context, box.maxWidth),
    );
  }

  /// With large text, [width] is the room for the words of the tile.
  Widget _build(BuildContext context, double? width) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final foreground = selected ? colors.textOnPrimary : colors.textPrimary;
    final radius = BorderRadius.circular(AppRadius.control);
    final centered = detail == null;
    // Large text needs the width of the mark, so it moves to the corner.
    final showsMark = !centered && width == null;
    // A large word reaches the corners. The room is there before the tile is
    // selected, so the label keeps its size.
    final corner = width == null || exclusive == null
        ? 0.0
        : _Checked.extentOf(context);
    final start = centered ? math.max(6.0, corner) : AppSpace.s4;
    final end = centered ? start : math.max(AppSpace.s4, corner);

    TextScaler? wholeWords(String text, TextStyle? style) => width == null
        ? null
        : wholeWordScaler(
            context,
            texts: [text],
            style: style,
            width: width - start - end - AppEdge.control * 2,
          );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          textScaler: wholeWords(label, textTheme.titleSmall),
          style: textTheme.titleSmall?.copyWith(color: foreground),
        ),
        if (detail != null)
          Text(
            detail!,
            textScaler: wholeWords(detail!, textTheme.bodyMedium),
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
          duration: still ? Duration.zero : AppMotion.quick,
          curve: AppMotion.curve,
          decoration: BoxDecoration(
            color: selected ? colors.primary : colors.surface,
            borderRadius: radius,
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: AppEdge.control,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: centered ? AppSpace.control : 72,
                ),
                child: _Checked(
                  isShown: selected && !showsMark,
                  color: foreground,
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      start,
                      AppSpace.s3,
                      end,
                      AppSpace.s3,
                    ),
                    child: centered
                        ? Center(child: text)
                        : Row(
                            children: [
                              Expanded(child: text),
                              if (showsMark) ...[
                                const SizedBox(width: AppSpace.s2),
                                Icon(
                                  icon ??
                                      (selected
                                          ? AppIcons.checkCircle
                                          : AppIcons.circle),
                                  size: scaledIconSize(context, 24),
                                  color: selected ? foreground : colors.border,
                                ),
                              ],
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

  static const double _inset = 8;
  static double _sizeOf(BuildContext context) => scaledIconSize(context, 14);

  /// How far the check reaches into the tile from its end.
  static double extentOf(BuildContext context) => _inset + _sizeOf(context) + 2;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (isShown)
        PositionedDirectional(
          top: 6,
          end: _inset,
          child: Icon(AppIcons.check, size: _sizeOf(context), color: color),
        ),
    ],
  );
}

/// Tells the tiles of a [ChoiceGrid] how wide they are. The grid measures its rows
/// before it lays them out, and a [LayoutBuilder] inside cannot answer that.
class _CellWidth extends InheritedWidget {
  final double width;

  const _CellWidth({required this.width, required super.child});

  static double? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CellWidth>()?.width;

  @override
  bool updateShouldNotify(_CellWidth oldWidget) => oldWidget.width != width;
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
        final rows = Column(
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
        return _CellWidth(
          width: (box.maxWidth - gap * (count - 1)) / count,
          child: rows,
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
