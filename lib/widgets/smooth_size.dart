import 'package:flutter/material.dart';

/// Changes height smoothly when [child] changes size.
///
/// With Reduce Motion on, the new size applies at once. [AnimatedSize] is left
/// out of the tree then, because it fails during layout with a zero duration.
class SmoothSize extends StatelessWidget {
  const SmoothSize({
    super.key,
    this.duration = const Duration(milliseconds: 260),
    required this.child,
  });

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context) || duration == Duration.zero) {
      return child;
    }
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}
