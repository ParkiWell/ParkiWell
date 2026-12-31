import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';

/// Height of [SegmentedTabs] at ordinary text sizes. See
/// [SegmentedTabs.heightOf].
const double kSegmentedTabsHeight = 48;

/// Two to four views or answers in one pill, with a filled pill on the one that
/// is chosen.
///
/// The track is a flat blue tint without an edge or a shadow. The fill, the
/// color, and the weight of the label mark the choice, and the whole share of
/// the width takes the tap.
///
/// Its labels wrap and the pill grows with the text size. When a word no longer
/// fits its share of the width, the labels stand below each other.
class SegmentedTabs extends StatelessWidget {
  final List<String> labels;

  /// Read in place of a label, where one is short for something else.
  final List<String?>? spoken;

  /// The chosen one, or -1 while nothing is chosen.
  final int index;
  final ValueChanged<int> onChanged;

  /// True for tabs that stay on screen while the page scrolls. They stack later,
  /// because a second row would cover more of the page.
  final bool isPinned;

  /// True for the answers to a question in a form. A screen reader then says
  /// which one is checked. False for the views of a page.
  final bool isAnswer;

  const SegmentedTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.spoken,
    this.isPinned = false,
    this.isAnswer = false,
  });

  /// Space between the edge of the track and the filled pill.
  static const double _inset = 4;

  /// Whether each of [labels] takes one line at [width].
  static bool fitsOneLine(
    BuildContext context, {
    required List<String> labels,
    required double width,
  }) {
    final room = width / labels.length - _TabsLayout.labelPadding * 2;
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(_TabsLayout.labelStyle(context));
    return labels.every(
      (label) =>
          TextPainter.computeMaxIntrinsicWidth(
            text: TextSpan(text: label, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          ) <=
          room,
    );
  }

  /// Height of the pill for [labels] at [width].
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
    // A stacked pill would be round at its ends and square in between.
    final radius = layout.stacked ? AppRadius.card : AppRadius.pill;
    return Container(
      height: layout.height,
      decoration: BoxDecoration(
        color: colors.primaryTint,
        borderRadius: BorderRadius.circular(radius),
      ),
      foregroundDecoration: MediaQuery.highContrastOf(context)
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: colors.border, width: AppEdge.strong),
            )
          : null,
      child: Stack(
        children: [
          if (index >= 0)
            AnimatedPositioned(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : AppMotion.quick,
              curve: AppMotion.curve,
              left: layout.stacked ? 0 : share * index,
              top: layout.stacked ? layout.rowHeight * index : 0,
              width: layout.stacked ? width : share,
              height: layout.rowHeight,
              child: Padding(
                padding: const EdgeInsets.all(_inset),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(
                      layout.stacked ? radius - _inset : radius,
                    ),
                  ),
                ),
              ),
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
                      spoken: spoken?[i],
                      isSelected: i == index,
                      isAnswer: isAnswer,
                      radius: radius,
                      scaler: layout.scaler,
                      onTap: () => onChanged(i),
                    ),
                  ),
              ],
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
    required this.spoken,
    required this.isSelected,
    required this.isAnswer,
    required this.radius,
    required this.scaler,
    required this.onTap,
  });

  final String label;
  final String? spoken;
  final bool isSelected;
  final bool isAnswer;
  final double radius;
  final TextScaler scaler;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(radius);
    return Semantics(
      container: true,
      button: true,
      selected: isAnswer ? null : isSelected,
      checked: isAnswer ? isSelected : null,
      inMutuallyExclusiveGroup: isAnswer ? true : null,
      label: spoken ?? label,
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
                          ? colors.textOnPrimary
                          : colors.textPrimary,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w600,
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

  static const double labelPadding = 10;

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
