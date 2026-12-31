import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';

/// Height of [SegmentedTabs] at ordinary text sizes. See
/// [SegmentedTabs.heightOf].
const double kSegmentedTabsHeight = 48;

/// Two to four views in one row, with a bar under the one that is shown.
///
/// The row is flat and has no track. The bar, the weight, and the color of the
/// label mark the choice, and the whole share of the width takes the tap.
///
/// Its labels wrap and the row grows with the text size. When a word no longer
/// fits its share of the width, the labels stand below each other and the bar
/// moves to their side.
class SegmentedTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  /// True for tabs that stay on screen while the page scrolls. They stack later,
  /// because a second row would cover more of the page.
  final bool isPinned;

  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.isPinned = false,
  });

  static const double _barThickness = 4;

  /// Height of the row for [labels] at [width].
  static double heightOf(
    BuildContext context, {
    required List<String> labels,
    required double width,
    bool isPinned = false,
  }) => _TabsLayout.of(context, labels, width, isPinned: isPinned).height;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _tabs(
      context,
      _TabsLayout.of(context, labels, box.maxWidth, isPinned: isPinned),
      box.maxWidth,
    ),
  );

  Widget _tabs(BuildContext context, _TabsLayout layout, double width) {
    final colors = context.colors;
    final share = width / labels.length;
    return SizedBox(
      height: layout.height,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Divider(height: 1, thickness: 1, color: colors.divider),
          ),
          Positioned.fill(
            child: Flex(
              direction: layout.stacked ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, label) in labels.indexed)
                  Expanded(
                    child: _Tab(
                      label: label,
                      isSelected: i == index,
                      isStacked: layout.stacked,
                      scaler: layout.scaler,
                      onTap: () => onChanged(i),
                    ),
                  ),
              ],
            ),
          ),
          AnimatedPositioned(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.quick,
            curve: AppMotion.curve,
            left: layout.stacked ? 0 : share * index,
            top: layout.stacked
                ? layout.rowHeight * index + AppSpace.s2
                : layout.height - _barThickness,
            width: layout.stacked ? _barThickness : share,
            height: layout.stacked
                ? layout.rowHeight - AppSpace.s2 * 2
                : _barThickness,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(_barThickness / 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.isSelected,
    required this.isStacked,
    required this.scaler,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final bool isStacked;
  final TextScaler scaler;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const corners = BorderRadius.all(Radius.circular(AppRadius.chip));
    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: corners,
            onTap: onTap,
            child: Builder(
              builder: (context) {
                final isFocused =
                    Focus.of(context).hasFocus &&
                    FocusManager.instance.highlightMode ==
                        FocusHighlightMode.traditional;
                return Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(
                    horizontal: _TabsLayout.labelPadding,
                  ),
                  foregroundDecoration: isFocused
                      ? BoxDecoration(
                          borderRadius: corners,
                          border: Border.all(
                            color: colors.textPrimary,
                            width: AppEdge.focus,
                          ),
                        )
                      : null,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    textScaler: scaler,
                    style: _TabsLayout.labelStyle(context)?.copyWith(
                      color: isSelected
                          ? colors.textPrimary
                          : colors.textSecondary,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// How [SegmentedTabs] arranges its labels at one width and text size.
class _TabsLayout {
  final TextScaler scaler;
  final bool stacked;
  final double rowHeight;
  final double height;

  const _TabsLayout({
    required this.scaler,
    required this.stacked,
    required this.rowHeight,
    required this.height,
  });

  static const double labelPadding = 8;

  /// Growth that the labels keep when they shrink a little to stay side by
  /// side. A word that would need less than this stacks the labels.
  static const double _smallestGrowth = 1.6;

  /// The same for tabs that stay on screen. Two rows of them would push the main
  /// action of the page out of the first view of a small phone.
  static const double _smallestPinnedGrowth = 1.2;

  static TextStyle? labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelLarge;

  factory _TabsLayout.of(
    BuildContext context,
    List<String> labels,
    double width, {
    required bool isPinned,
  }) {
    final style = DefaultTextStyle.of(context).style.merge(labelStyle(context));
    // The labels stop at twice their size, as the label of a button does.
    final wanted = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2);
    TextScaler fit(double room) => wholeWordScaler(
      context,
      texts: labels,
      style: style,
      width: room - labelPadding * 2,
      scaler: wanted,
    );

    var room = width / labels.length;
    var scaler = fit(room);
    final size = style.fontSize ?? 17;
    final stacked =
        scaler.scale(size) <
        math.min(
              wanted.scale(size),
              size * (isPinned ? _smallestPinnedGrowth : _smallestGrowth),
            ) -
            0.01;
    if (stacked) {
      room = width;
      scaler = fit(room);
    }

    double tallest = 0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textAlign: TextAlign.center,
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout(maxWidth: math.max(0, room - labelPadding * 2));
      tallest = math.max(tallest, painter.height);
      painter.dispose();
    }
    final rowHeight = math.max(kSegmentedTabsHeight, tallest + AppSpace.s4);
    return _TabsLayout(
      scaler: scaler,
      stacked: stacked,
      rowHeight: rowHeight,
      height: rowHeight * (stacked ? labels.length : 1),
    );
  }
}
