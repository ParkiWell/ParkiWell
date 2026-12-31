import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show scaledIconSize;

/// The surface of every choice: a tile, a row in a list, or a pill.
///
/// A selected pill is filled with blue, like the selected part of
/// `SegmentedTabs`. A larger choice gets a blue tint and a strong blue edge, and
/// its content adds a check. Both also have a bold label.
class ChoiceSurface extends StatelessWidget {
  const ChoiceSurface({
    super.key,
    required this.isSelected,
    required this.onTap,
    required this.child,
    this.radius = AppRadius.control,
    this.isPill = false,
  });

  final bool isSelected;
  final VoidCallback onTap;
  final double radius;

  /// True for one short word in one line. It has round ends, whatever [radius]
  /// is.
  final bool isPill;
  final Widget child;

  /// Width that the edge takes on each side, selected or not. A choice therefore
  /// keeps its size and the place of its words.
  static const double edge = AppEdge.selected;

  /// The color of the words on a choice.
  static Color foregroundOf(
    BuildContext context, {
    required bool isSelected,
    bool isPill = false,
  }) => !isSelected
      ? context.colors.textPrimary
      : isPill
      ? context.colors.textOnPrimary
      : context.colors.onPrimaryTint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Text of two lines keeps these corners, where a full pill would cut into it.
    final corners = BorderRadius.circular(
      isPill ? AppSpace.target / 2 : radius,
    );
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppMotion.quick,
      curve: AppMotion.curve,
      padding: EdgeInsets.all(isSelected ? 0 : edge - AppEdge.control),
      decoration: BoxDecoration(
        color: !isSelected
            ? colors.surface
            : isPill
            ? colors.primary
            : Color.alphaBlend(colors.primaryTint, colors.surface),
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

  /// Room beside a word in a pill with large text.
  static const double _pillPadding = 6;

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

  /// Room on each side of a centered label, or around the words of a tile with
  /// [detail]. A large word reaches the corners, where a selected tile that is
  /// not a pill has its check. The room is there before the tile is selected, so
  /// the label keeps its size.
  (double, double) _sides(BuildContext context, {required bool isLarge}) {
    final centered = detail == null;
    final isPill = centered && icon == null;
    final corner = !isLarge || exclusive == null || isPill
        ? 0.0
        : _Checked.extentOf(context);
    if (!centered) return (AppSpace.s4, math.max(AppSpace.s4, corner));
    final side = math.max(_pillPadding, corner);
    return (side, side);
  }

  /// With large text, [width] is the room for the words of the tile.
  Widget _build(BuildContext context, double? width) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final centered = detail == null;
    final isPill = centered && icon == null;
    final foreground = ChoiceSurface.foregroundOf(
      context,
      isSelected: selected,
      isPill: isPill,
    );
    final showsMark = !centered;
    final (start, end) = _sides(context, isLarge: width != null);
    const edgeRoom = AppSpace.s3 - ChoiceSurface.edge;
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
          isPill: isPill,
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
              isShown: selected && !showsMark && !isPill,
              color: foreground,
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  start,
                  edgeRoom,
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

  static double sizeOf(BuildContext context) => scaledIconSize(context, 26);

  @override
  Widget build(BuildContext context) => Icon(
    switch ((isExclusive, isSelected)) {
      (true, true) => AppIcons.checkCircle,
      (true, false) => AppIcons.circle,
      (false, true) => AppIcons.boxChecked,
      (false, false) => AppIcons.box,
    },
    size: sizeOf(context),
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
/// cell stays at least [minCellWidth] wide at the normal text size. Short words
/// keep two columns, for which large text can shrink to [_smallestGrowth] times
/// its ordinary size. A list of one column would push
/// everything below it out of the first view.
class ChoiceGrid extends StatelessWidget {
  final int columns;
  final double minCellWidth;
  final List<Widget> children;

  /// Gives the last child the rest of its row, or a row of its own when less than
  /// two cells are left. An action such as "Add your own" then stays on one line
  /// and looks different from the choices.
  final bool widensLast;

  const ChoiceGrid({
    super.key,
    required this.columns,
    required this.minCellWidth,
    required this.children,
    this.widensLast = false,
  });

  static const double gap = 12;

  static const double _smallestGrowth = 1.6;

  /// The text size for two columns, or null when the words need the whole width.
  TextScaler? _pairedScaler(BuildContext context, double width) {
    final tiles = widensLast && children.isNotEmpty
        ? children.sublist(0, children.length - 1)
        : children;
    final isLarge = usesLargeText(context);
    if (tiles.length < 2 ||
        !tiles.every(
          (tile) => tile is ChoiceTile && (!isLarge || tile.detail == null),
        )) {
      return null;
    }
    final labels = <String>[
      for (final tile in tiles.cast<ChoiceTile>()) ...[
        // Joined, so that a label of two words has to fit in one line.
        tile.label.replaceAll(' ', '\u00A0'),
        ?tile.detail?.replaceAll(RegExp(r'\s'), '\u00A0'),
      ],
    ];
    final sides = [
      for (final tile in tiles.cast<ChoiceTile>())
        if (tile._sides(context, isLarge: isLarge) case (
          final start,
          final end,
        ))
          start +
              end +
              (isLarge || tile.detail == null
                  ? 0
                  : AppSpace.s2 + ChoiceMark.sizeOf(context)),
    ].reduce(math.max);
    final style = Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    final scaler = wholeWordScaler(
      context,
      texts: labels,
      style: style,
      width: (width - gap) / 2 - sides - ChoiceSurface.edge * 2,
    );
    final size = style?.fontSize ?? 16;
    // Only large text shrinks a little for this.
    final smallest = math.min(
      MediaQuery.textScalerOf(context).scale(size),
      size * _smallestGrowth,
    );
    return scaler.scale(size) >= smallest - 0.01 ? scaler : null;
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
