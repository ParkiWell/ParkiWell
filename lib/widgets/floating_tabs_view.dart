import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart';
import 'app_page.dart';
import 'liquid_glass.dart';
import 'settle_touches.dart';

/// Space between the top inset and the floating control.
const double _controlTop = 4;

/// Distance below the control over which scrolling content fades out. With large
/// text it is short, because the first action of a tab needs the height.
double _controlFadeOf(BuildContext context) => usesLargeText(context) ? 12 : 28;

/// Tells the scroll view of a tab how far the floating control reaches.
class _FloatingTabsScope extends InheritedWidget {
  /// Distance from the top of the tab at which content is fully visible.
  final double visibleTop;

  const _FloatingTabsScope({required this.visibleTop, required super.child});

  @override
  bool updateShouldNotify(_FloatingTabsScope oldWidget) =>
      oldWidget.visibleTop != visibleTop;
}

/// A tab screen with two or more views under one floating [SegmentedTabs].
///
/// [child] is the view for [index] and needs a key of its own, so a change
/// cross-fades. Its scroll view starts with [FloatingTabsInset].
class FloatingTabsView extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  /// Names the control for a screen reader.
  final String semanticLabel;
  final Widget child;

  const FloatingTabsView({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    required this.semanticLabel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _layout);

  Widget _layout(BuildContext context, BoxConstraints box) {
    final inset = MediaQuery.paddingOf(context);
    final fade = _controlFadeOf(context);
    final visibleTop =
        inset.top +
        _controlTop +
        SegmentedTabs.heightOf(
          context,
          labels: labels,
          width: box.maxWidth - inset.horizontal - AppSpace.gutter * 2,
          floating: true,
        ) +
        fade;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // The scroll view starts above the control, so a screen reader would read
    // the whole page before the control. The order is set for this group alone.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Stack(
        children: [
          // The scroll view comes first so that it is the first Scrollable of
          // the tab. The control floats above it, outside the fade.
          Positioned.fill(
            child: Semantics(
              container: true,
              sortKey: const OrdinalSortKey(1),
              child: EdgeFade(
                top: visibleTop,
                topLength: fade,
                child: _FloatingTabsScope(
                  visibleTop:
                      visibleTop - (usesLargeText(context) ? AppSpace.s2 : 0),
                  // The views have different controls in one place, so a second
                  // tap on the way here must not reach them.
                  child: SettleTouches(
                    trigger: index,
                    child: AnimatedSwitcher(
                      duration: reduceMotion ? Duration.zero : AppMotion.quick,
                      switchInCurve: AppMotion.curve,
                      switchOutCurve: Curves.easeInCubic,
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: inset.top + _controlTop,
            left: inset.left + AppSpace.gutter,
            right: inset.right + AppSpace.gutter,
            child: Semantics(
              container: true,
              sortKey: const OrdinalSortKey(0),
              label: semanticLabel,
              child: SegmentedTabs(
                labels: labels,
                index: index,
                floating: true,
                onChanged: (next) {
                  if (next == index) return;
                  HapticUtils.selectionClick();
                  onChanged(next);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Reserves the top inset, the floating control, and the fade below it at
/// the start of a scroll view.
///
/// The sliver stays pinned and paints nothing. The viewport counts it as a
/// scroll obstruction, so `Scrollable.ensureVisible` brings its target to
/// rest in the fully visible area. Plain top padding would leave the target
/// under the control, where the control takes its taps.
class FloatingTabsInset extends StatelessWidget {
  const FloatingTabsInset({super.key});

  /// Where the content of a view starts, from the top of the tab.
  static double heightOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_FloatingTabsScope>();
    return (scope?.visibleTop ?? 0) + AppSpace.tight;
  }

  @override
  Widget build(BuildContext context) =>
      PinnedHeaderSliver(child: SizedBox(height: heightOf(context)));
}
