import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

/// The surface of every choice: a tile, a row in a list, or a pill.
///
/// A selected choice has a blue tint and a strong blue edge, and its content adds
/// a check and a bold label. It never takes the solid fill of a button, which
/// means that a tap does something.
class ChoiceSurface extends StatelessWidget {
  const ChoiceSurface({
    super.key,
    required this.isSelected,
    required this.onTap,
    required this.child,
    this.radius = AppRadius.control,
  });

  final bool isSelected;
  final VoidCallback onTap;
  final double radius;
  final Widget child;

  /// Width that the edge takes on each side, selected or not. A choice therefore
  /// keeps its size and the place of its words.
  static const double edge = AppEdge.selected;

  /// The color of the words on a choice.
  static Color foregroundOf(BuildContext context, {required bool isSelected}) =>
      isSelected ? context.colors.onPrimaryTint : context.colors.textPrimary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(radius);
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.quick,
      curve: AppMotion.curve,
      padding: EdgeInsets.all(isSelected ? 0 : edge - AppEdge.control),
      decoration: BoxDecoration(
        color: isSelected
            ? Color.alphaBlend(colors.primaryTint, colors.surface)
            : colors.surface,
        borderRadius: corners,
        border: Border.all(
          color: isSelected ? colors.primary : colors.border,
          width: isSelected ? edge : AppEdge.control,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(borderRadius: corners, onTap: onTap, child: child),
      ),
    );
  }
}

/// A choice in a grid of short words, such as a symptom, a time, or a weekday.
/// `ChoiceRow` is the form for a list of answers.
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

  /// A picture above [label], left out with large text.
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
    final foreground = ChoiceSurface.foregroundOf(
      context,
      isSelected: selected,
    );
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
    const edgeRoom = AppSpace.s3 - ChoiceSurface.edge;
    // A label such as "Sun, Dec 27" is as wide as its tile, so it begins below
    // the check. All labels of a row do, to stand on one line.
    final top = centered && width == null && icon == null
        ? _Checked.clearOf(context)
        : edgeRoom;
    final bold = textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);

    TextScaler? wholeWords(String text, TextStyle? style) => width == null
        ? null
        : wholeWordScaler(
            context,
            texts: [text],
            style: style,
            width: width - start - end - ChoiceSurface.edge * 2,
            scaler: _CellWidth.scalerOf(context),
          );
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        if (icon != null && width == null) ...[
          Icon(icon, size: scaledIconSize(context, 26), color: colors.primary),
          const SizedBox(height: AppSpace.s2),
        ],
        Text(
          label,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          textScaler: wholeWords(label, bold),
          style: (selected ? bold : textTheme.titleSmall)?.copyWith(
            color: foreground,
          ),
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
        child: ChoiceSurface(
          isSelected: selected,
          onTap: onTap,
          // A short word in one line makes a pill.
          radius: centered && icon == null
              ? AppSpace.target / 2
              : AppRadius.control,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  (icon != null
                      ? 96
                      : centered
                      ? AppSpace.target
                      : 72) -
                  ChoiceSurface.edge * 2,
            ),
            child: _Checked(
              isShown: selected && !showsMark,
              color: foreground,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  start,
                  top,
                  end,
                  edgeRoom,
                ),
                child: centered
                    ? Center(child: text)
                    : Row(
                        children: [
                          Expanded(child: text),
                          if (showsMark) ...[
                            const SizedBox(width: AppSpace.s2),
                            ChoiceMark(
                              isSelected: selected,
                              isExclusive: exclusive ?? true,
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows whether a choice is selected. It is round where one answer is possible
/// and square where several are.
class ChoiceMark extends StatelessWidget {
  const ChoiceMark({
    super.key,
    required this.isSelected,
    this.isExclusive = true,
  });

  final bool isSelected;
  final bool isExclusive;

  @override
  Widget build(BuildContext context) => Icon(
    switch ((isExclusive, isSelected)) {
      (true, true) => AppIcons.checkCircle,
      (true, false) => AppIcons.circle,
      (false, true) => AppIcons.boxChecked,
      (false, false) => AppIcons.box,
    },
    size: scaledIconSize(context, 26),
    color: isSelected ? context.colors.primary : context.colors.border,
  );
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

  static const double _top = 4;
  static const double _inset = 8;
  static double _sizeOf(BuildContext context) => scaledIconSize(context, 14);

  /// How far the check reaches into the tile from its end.
  static double extentOf(BuildContext context) => _inset + _sizeOf(context) + 2;

  /// Where a line of words begins whose letters stay clear of the check. Above its
  /// letters, a line has at least 4 pixels of room.
  static double clearOf(BuildContext context) => _top + _sizeOf(context) - 4;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (isShown)
        PositionedDirectional(
          top: _top,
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

  /// The text size that all tiles share, so that a long word does not stand out
  /// among short ones. Null where each tile finds its own.
  final TextScaler? scaler;

  const _CellWidth({required this.width, required super.child, this.scaler});

  static double? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CellWidth>()?.width;

  static TextScaler? scalerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CellWidth>()?.scaler;

  @override
  bool updateShouldNotify(_CellWidth oldWidget) =>
      oldWidget.width != width || oldWidget.scaler != scaler;
}

/// Lays out [children] in equal columns and rows of equal height.
///
/// The number of columns drops from [columns] as text grows, so that each
/// cell stays at least [minCellWidth] wide at the normal text size.
class ChoiceGrid extends StatelessWidget {
  final int columns;
  final double minCellWidth;
  final List<Widget> children;

  /// Gives the last child the rest of its row, or a row of its own when less than
  /// two cells are left. An action such as "Add your own" then stays on one line
  /// and looks different from the choices.
  final bool widensLast;

  /// The words of all [children], for a grid of plain actions. With large text
  /// the grid then keeps two columns as long as these words stay at least
  /// [_smallestGrowth] times their ordinary size. A list of one column would push
  /// everything below it out of the first view.
  final List<String>? pairedLabels;

  const ChoiceGrid({
    super.key,
    required this.columns,
    required this.minCellWidth,
    required this.children,
    this.widensLast = false,
    this.pairedLabels,
  });

  static const double gap = 12;

  static const double _smallestGrowth = 1.6;

  /// The text size for two columns of [pairedLabels], or null when they need
  /// the whole width.
  TextScaler? _pairedScaler(BuildContext context, double width) {
    final labels = pairedLabels;
    if (labels == null) return null;
    final style = Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    final scaler = wholeWordScaler(
      context,
      texts: labels,
      style: style,
      width: (width - gap) / 2 - AppSpace.s2 * 2,
    );
    final size = style?.fontSize ?? 16;
    return scaler.scale(size) >= size * _smallestGrowth ? scaler : null;
  }

  /// How many of [columns] fit into [width] with the text size of the person.
  static int columnsIn(
    BuildContext context,
    double width, {
    required int columns,
    required double minCellWidth,
  }) {
    // Measured at a text size, because larger sizes grow by a smaller share.
    final needed =
        MediaQuery.textScalerOf(context).scale(10) / 10 * minCellWidth;
    final fit = ((width + gap) / (needed + gap)).floor();
    return math.max(1, math.min(columns, fit));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        var count = columnsIn(
          context,
          box.maxWidth,
          columns: columns,
          minCellWidth: minCellWidth,
        );
        final paired = count > 1 ? null : _pairedScaler(context, box.maxWidth);
        if (paired != null) count = 2;
        final width = (box.maxWidth - gap * (count - 1)) / count;
        final widens = widensLast && count > 1 && children.isNotEmpty;
        final cells = widens ? children.length - 1 : children.length;
        final left = (count - cells % count) % count;
        final sharesRow = widens && left > 1;
        final wide = !widens
            ? null
            : _CellWidth(
                width: sharesRow
                    ? width * left + gap * (left - 1)
                    : box.maxWidth,
                child: children.last,
              );
        final rows = Column(
          children: [
            for (var start = 0; start < cells; start += count) ...[
              if (start > 0) const SizedBox(height: gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + count; i++)
                      if (i < cells) ...[
                        if (i > start) const SizedBox(width: gap),
                        SizedBox(width: width, child: children[i]),
                      ],
                    if (sharesRow && start + count > cells) ...[
                      const SizedBox(width: gap),
                      Expanded(child: wide!),
                    ],
                  ],
                ),
              ),
            ],
            if (wide != null && !sharesRow) ...[
              if (cells > 0) const SizedBox(height: gap),
              SizedBox(width: double.infinity, child: wide),
            ],
          ],
        );
        return _CellWidth(width: width, scaler: paired, child: rows);
      },
    );
  }
}
