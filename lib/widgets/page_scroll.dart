import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import 'app_page.dart' show pagePadding;

/// The scroll view of a page: the body of an `AppPage` and of a tab.
///
/// Content passes under the floating bar at the bottom and stays visible there.
/// Whatever asks to be shown comes to rest above the bar: a text field, an item
/// with keyboard focus, an item that a screen reader has moved to, and the target
/// of [Scrollable.ensureVisible]. A plain scroll view counts the covered part as
/// visible and leaves such an item behind the bar.
///
/// It also ends with the docked button of the page while the keyboard and large
/// text leave no room to pin that button. A page with a dock and a text field
/// therefore needs this scroll view.
class PageScroll extends StatelessWidget {
  /// Scrolls one [child] with [pagePadding] around it. The whole child is in the
  /// semantics tree, so a screen reader can jump between all its headings.
  PageScroll({
    super.key,
    required Widget child,
    this.padding,
    this.physics,
    this.keyboardDismissBehavior,
  }) : slivers = [WholePageSliver(child: child)],
       controller = null,
       _isWhole = true,
       _isPadded = true;

  /// Scrolls [slivers], such as a list that builds its items on demand. Each
  /// sliver sets its own padding with [pagePadding].
  const PageScroll.slivers({super.key, required this.slivers, this.physics})
    : padding = null,
      controller = null,
      keyboardDismissBehavior = null,
      _isWhole = false,
      _isPadded = false;

  /// Scrolls items that are built on demand, with [pagePadding] around them.
  PageScroll.builder({
    super.key,
    required int itemCount,
    required NullableIndexedWidgetBuilder itemBuilder,
    NullableIndexedWidgetBuilder? separatorBuilder,
    this.controller,
    this.physics,
    this.keyboardDismissBehavior,
  }) : slivers = [
         separatorBuilder == null
             ? SliverList.builder(
                 itemCount: itemCount,
                 itemBuilder: itemBuilder,
               )
             : SliverList.separated(
                 itemCount: itemCount,
                 itemBuilder: itemBuilder,
                 separatorBuilder: separatorBuilder,
               ),
       ],
       padding = null,
       _isWhole = false,
       _isPadded = true;

  final List<Widget> slivers;

  /// Space around the content.
  final EdgeInsets? padding;
  final ScrollController? controller;
  final ScrollPhysics? physics;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final bool _isWhole;
  final bool _isPadded;

  @override
  Widget build(BuildContext context) {
    final around = padding ?? (_isPadded ? pagePadding(context) : null);
    final dock = DockAtEnd._of(context);
    return _BarAwareScrollView(
      covered: MediaQuery.paddingOf(context).bottom,
      controller: controller,
      physics: physics,
      keyboardDismissBehavior: keyboardDismissBehavior,
      // Far more than the length of a page.
      scrollCacheExtent: _isWhole ? const ScrollCacheExtent.pixels(1e5) : null,
      slivers: [
        if (around == null)
          ...slivers
        else
          SliverPadding(
            padding: around,
            sliver: slivers.length == 1
                ? slivers.single
                : SliverMainAxisGroup(slivers: slivers),
          ),
        if (ScrollsPast._of(context) case final past?) _FillsScreen(past),
        if (dock != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.gutter,
              0,
              AppSpace.gutter,
              AppSpace.s6,
            ),
            sliver: SliverToBoxAdapter(child: dock),
          ),
      ],
    );
  }
}

/// The content of a page as one sliver. It is a picture of its own, so a scroll
/// moves it and does not draw its rows again in every frame.
class WholePageSliver extends SliverToBoxAdapter {
  WholePageSliver({super.key, required Widget child})
    : super(child: RepaintBoundary(child: child));
}

/// Lets the [PageScroll] below it scroll by [height] at least, however short its
/// content is, so that a title of this height can always scroll away.
class ScrollsPast extends InheritedWidget {
  const ScrollsPast({super.key, required this.height, required super.child});

  final double height;

  static double? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScrollsPast>()?.height;

  @override
  bool updateShouldNotify(ScrollsPast oldWidget) => oldWidget.height != height;
}

/// Empty space after a short page. It ends [past] below the screen.
class _FillsScreen extends LeafRenderObjectWidget {
  const _FillsScreen(this.past);

  final double past;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFillsScreen(past);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFillsScreen renderObject,
  ) => renderObject.past = past;
}

class _RenderFillsScreen extends RenderSliver {
  _RenderFillsScreen(this._past);

  double _past;
  set past(double value) {
    if (value == _past) return;
    _past = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final space = math.max(
      0.0,
      constraints.viewportMainAxisExtent +
          _past -
          constraints.precedingScrollExtent,
    );
    geometry = SliverGeometry(
      scrollExtent: space,
      paintExtent: calculatePaintOffset(constraints, from: 0, to: space),
      maxPaintExtent: space,
    );
  }
}

/// Hands the docked button of a page to its [PageScroll].
class DockAtEnd extends InheritedWidget {
  const DockAtEnd({super.key, required this.dock, required super.child});

  /// Null while the button is pinned.
  final Widget? dock;

  static Widget? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockAtEnd>()?.dock;

  @override
  bool updateShouldNotify(DockAtEnd oldWidget) => oldWidget.dock != dock;
}

class _BarAwareScrollView extends CustomScrollView {
  const _BarAwareScrollView({
    required this.covered,
    required super.slivers,
    super.controller,
    super.physics,
    super.keyboardDismissBehavior,
    super.scrollCacheExtent,
  });

  final double covered;

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => _BarAwareViewport(
    covered: covered,
    axisDirection: axisDirection,
    offset: offset,
    scrollCacheExtent: scrollCacheExtent,
    slivers: slivers,
  );
}

class _BarAwareViewport extends Viewport {
  _BarAwareViewport({
    required this.covered,
    required super.offset,
    super.axisDirection,
    super.scrollCacheExtent,
    super.slivers,
  });

  final double covered;

  @override
  RenderViewport createRenderObject(BuildContext context) =>
      _RenderBarAwareViewport(
        covered: covered,
        axisDirection: axisDirection,
        crossAxisDirection: Viewport.getDefaultCrossAxisDirection(
          context,
          axisDirection,
        ),
        offset: offset,
        scrollCacheExtent: scrollCacheExtent,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBarAwareViewport renderObject,
  ) {
    super.updateRenderObject(context, renderObject);
    renderObject.covered = covered;
  }
}

/// A viewport whose last [covered] pixels do not count as visible when an item is
/// brought into view.
///
/// Every way to reveal an item asks the viewport for the offset that places it at
/// the leading edge (alignment 0), at the trailing edge (1), or between them. A
/// viewport that ended at the bar would give the same offsets, and would not
/// paint the items of a lazy list that are entirely under the glass.
class _RenderBarAwareViewport extends RenderViewport {
  _RenderBarAwareViewport({
    required this.covered,
    required super.crossAxisDirection,
    required super.offset,
    super.axisDirection,
    super.scrollCacheExtent,
  });

  double covered;

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    final revealed = super.getOffsetToReveal(
      target,
      alignment,
      rect: rect,
      axis: axis,
    );
    final shift = covered * alignment;
    return RevealedOffset(
      offset: revealed.offset + shift,
      rect: revealed.rect.translate(0, -shift),
    );
  }
}

/// Scrolls the page until [part] is in view, after the next frame. The page stays
/// where it is when the whole part is visible already. A part that is taller than
/// the free room starts at its top.
void bringIntoView(BuildContext? Function() part) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = part();
      if (context == null || !context.mounted) return;
      final height = (context.findRenderObject()! as RenderBox).size.height;
      final isTall = height > MediaQuery.sizeOf(context).height * 0.6;
      for (final policy in [
        if (isTall)
          ScrollPositionAlignmentPolicy.explicit
        else ...[
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ],
      ]) {
        Scrollable.ensureVisible(
          context,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOut,
          alignmentPolicy: policy,
        );
      }
    });

/// Scrolls the page after the next frame when [part] is out of view, or so low
/// that a message at the bottom would cover it.
void bringClearOfMessage(BuildContext? Function() part) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = part();
      if (context == null || !context.mounted) return;
      final box = context.findRenderObject()! as RenderBox;
      final area = box.localToGlobal(Offset.zero) & box.size;
      if (area.top >= MediaQuery.paddingOf(context).top &&
          area.bottom < MediaQuery.sizeOf(context).height * 0.6) {
        return;
      }
      Scrollable.ensureVisible(
        context,
        alignment: 0.2,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
