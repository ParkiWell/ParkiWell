import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_page.dart';
import 'liquid_glass.dart';
import 'page_scroll.dart';
import 'settle_touches.dart';

/// Tells the scroll view of a tab how much of it the title and the section tabs
/// cover.
class _HeaderScope extends InheritedWidget {
  const _HeaderScope({
    required this.title,
    required this.tabsBottom,
    required super.child,
  });

  /// Height of the title, which scrolls away.
  final double title;

  /// Lower edge of the section tabs once the title is away.
  final double tabsBottom;

  @override
  bool updateShouldNotify(_HeaderScope oldWidget) =>
      oldWidget.title != title || oldWidget.tabsBottom != tabsBottom;
}

/// A tab with a [title] and two or more views under one [SegmentedTabs].
///
/// The title scrolls away with the page. The section tabs follow it up and stay
/// under the status bar, on a cover that the page passes under.
///
/// [child] is the view for [index] and needs a key of its own, so a change
/// cross-fades. It is a [PageScroll] that starts with [FloatingTabsInset].
class FloatingTabsView extends StatefulWidget {
  final String title;
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  final Widget child;

  const FloatingTabsView({
    super.key,
    required this.title,
    required this.labels,
    required this.index,
    required this.onChanged,
    required this.child,
  });

  @override
  State<FloatingTabsView> createState() => _FloatingTabsViewState();
}

class _FloatingTabsViewState extends State<FloatingTabsView> {
  /// Space above and below the section tabs, inside the cover.
  static const double _around = AppSpace.s2;

  final _HeaderScroll _scroll = _HeaderScroll();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scroll.shell ??= PrimaryScrollController.maybeOf(context);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _change(int index) {
    if (index == widget.index) return;
    HapticUtils.selectionClick();
    widget.onChanged(index);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _layout);

  Widget _layout(BuildContext context, BoxConstraints box) {
    final inset = MediaQuery.paddingOf(context);
    final title = TabTitle.heightOf(context);
    final tabs = SegmentedTabs.heightOf(
      context,
      labels: widget.labels,
      width: box.maxWidth - inset.horizontal - AppSpace.gutter * 2,
      isPinned: true,
    );
    const around = EdgeInsets.symmetric(vertical: _around);
    final tabsBottom = inset.top + tabs + around.vertical;
    _scroll.titleHeight = title;

    final sides = EdgeInsets.fromLTRB(
      inset.left + AppSpace.gutter,
      0,
      inset.right + AppSpace.gutter,
      0,
    );
    final header = Stack(
      children: [
        // A drag that starts on the title moves the page below it.
        IgnorePointer(
          child: CanvasCover(
            child: Padding(
              padding: sides.copyWith(
                top: inset.top,
                bottom: tabs + around.vertical,
              ),
              child: Semantics(
                container: true,
                sortKey: const OrdinalSortKey(0),
                child: TabTitle(widget.title),
              ),
            ),
          ),
        ),
        Positioned(
          left: sides.left,
          right: sides.right,
          bottom: _around,
          child: Semantics(
            container: true,
            sortKey: const OrdinalSortKey(1),
            child: SegmentedTabs(
              labels: widget.labels,
              index: widget.index,
              isPinned: true,
              onChanged: _change,
            ),
          ),
        ),
      ],
    );

    // The scroll view starts above the header, so a screen reader would read the
    // whole page first. The order is set for this group alone.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Stack(
        children: [
          // The scroll view comes first so that it is the first Scrollable of
          // the tab.
          Positioned.fill(
            child: Semantics(
              container: true,
              sortKey: const OrdinalSortKey(2),
              child: NotificationListener<ScrollMetricsNotification>(
                // A page can get shorter without being scrolled.
                onNotification: (_) {
                  _scroll.follow();
                  return false;
                },
                child: PrimaryScrollController(
                  controller: _scroll,
                  automaticallyInheritForPlatforms: TargetPlatform.values
                      .toSet(),
                  child: ScrollsPast(
                    height: title,
                    child: _HeaderScope(
                      title: title,
                      tabsBottom: tabsBottom,
                      // The views have different controls in one place, so a
                      // second tap on the way here must not reach them.
                      child: SettleTouches(
                        trigger: widget.index,
                        child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AppMotion.quick,
                          switchInCurve: AppMotion.curve,
                          switchOutCurve: Curves.easeInCubic,
                          child: widget.child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            // Only the offset changes while the title scrolls away.
            child: ValueListenableBuilder(
              valueListenable: _scroll.titleOffset,
              child: header,
              builder: (context, offset, header) =>
                  Transform.translate(offset: Offset(0, offset), child: header),
            ),
          ),
        ],
      ),
    );
  }
}

/// The scroll controller of the views in one [FloatingTabsView].
class _HeaderScroll extends ScrollController {
  double titleHeight = 0;

  /// Vertical offset of the title and the section tabs. It is positive while the
  /// page is pulled down past its start.
  final ValueNotifier<double> titleOffset = ValueNotifier(0);

  /// The controller of the tab, which the tab bar and the status bar scroll.
  ScrollController? shell;

  /// Starts a view where the section tabs keep the place that they have now, so
  /// they do not move under the finger that tapped them.
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    final position = super.createScrollPosition(physics, context, oldPosition);
    if (oldPosition == null) {
      final away = -titleOffset.value;
      position.correctPixels(
        away < titleHeight ? away : math.max(position.pixels, titleHeight),
      );
    }
    return position;
  }

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    shell?.attach(position);
  }

  @override
  void detach(ScrollPosition position) {
    shell?.detach(position);
    super.detach(position);
  }

  @override
  void notifyListeners() {
    follow();
    super.notifyListeners();
  }

  /// Moves the header with the newest view. The one that it replaces can still
  /// be on screen for a moment.
  void follow() {
    if (!hasClients || !positions.last.hasPixels) return;
    titleOffset.value = -math.min(positions.last.pixels, titleHeight);
  }

  @override
  void dispose() {
    titleOffset.dispose();
    super.dispose();
  }
}

/// Reserves the place of the title and the section tabs at the start of a scroll
/// view in a [FloatingTabsView].
///
/// The part below the section tabs stays pinned. The viewport counts it as a
/// scroll obstruction, so `Scrollable.ensureVisible` brings its target to rest
/// below the tabs. Plain top padding would leave the target under them.
class FloatingTabsInset extends StatelessWidget {
  const FloatingTabsInset({super.key});

  /// Space between the section tabs and the page.
  static const double _gap = AppSpace.s2;

  static _HeaderScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HeaderScope>();

  /// Where the content of a view starts, from the top of the tab.
  static double heightOf(BuildContext context) => switch (_of(context)) {
    final scope? => scope.title + scope.tabsBottom + _gap,
    null => _gap,
  };

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: _Reserved(
      full: heightOf(context),
      covered: _of(context)?.tabsBottom ?? 0,
    ),
  );
}

class _Reserved extends SliverPersistentHeaderDelegate {
  const _Reserved({required this.full, required this.covered});

  final double full;

  /// Height that the section tabs cover while they are pinned.
  final double covered;

  @override
  double get maxExtent => full;

  @override
  double get minExtent => math.min(full, covered + FloatingTabsInset._gap);

  /// A row that has scrolled under the section tabs cannot be seen, so it takes
  /// no tap there.
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: covered,
          width: double.infinity,
          child: const AbsorbPointer(),
        ),
      );

  @override
  bool shouldRebuild(_Reserved oldDelegate) =>
      oldDelegate.full != full || oldDelegate.covered != covered;
}
