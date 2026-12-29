import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_page.dart';
import 'liquid_glass.dart';

/// Space between the top inset and the floating control.
const double _controlTop = 4;

/// Distance below the control over which scrolling content fades out.
const double _controlFade = 28;

/// Distance from the top of the tab at which content is fully visible.
double _visibleTop(BuildContext context) =>
    MediaQuery.paddingOf(context).top +
    _controlTop +
    kSegmentedTabsHeight +
    _controlFade;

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
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Stack(
      children: [
        // The scroll view comes first so that it is the first Scrollable of
        // the tab. The control floats above it, outside the fade.
        Positioned.fill(
          child: EdgeFade(
            top: _visibleTop(context),
            topLength: _controlFade,
            child: AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: child,
            ),
          ),
        ),
        Positioned(
          top: inset.top + _controlTop,
          left: inset.left + AppSpace.gutter,
          right: inset.right + AppSpace.gutter,
          child: Semantics(
            container: true,
            label: semanticLabel,
            child: SegmentedTabs(
              labels: labels,
              index: index,
              onChanged: (next) {
                if (next == index) return;
                HapticUtils.selectionClick();
                onChanged(next);
              },
            ),
          ),
        ),
      ],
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

  @override
  Widget build(BuildContext context) {
    return PinnedHeaderSliver(
      child: SizedBox(height: _visibleTop(context) + AppSpace.tight),
    );
  }
}
