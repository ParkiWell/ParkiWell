import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// The page transitions of each platform, which fade in place under Reduce
/// Motion.
const PageTransitionsTheme appPageTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: _CalmPageTransitions(
      PredictiveBackPageTransitionsBuilder(),
    ),
    TargetPlatform.iOS: _CalmPageTransitions(CupertinoPageTransitionsBuilder()),
    TargetPlatform.macOS: _CalmPageTransitions(
      CupertinoPageTransitionsBuilder(),
    ),
    TargetPlatform.windows: _CalmPageTransitions(ZoomPageTransitionsBuilder()),
    TargetPlatform.linux: _CalmPageTransitions(ZoomPageTransitionsBuilder()),
  },
);

class _CalmPageTransitions extends PageTransitionsBuilder {
  const _CalmPageTransitions(this.platform);

  final PageTransitionsBuilder platform;

  @override
  Duration get transitionDuration => platform.transitionDuration;

  @override
  Duration get reverseTransitionDuration => platform.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    final moves = platform.delegatedTransition;
    if (moves == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) =>
        MediaQuery.disableAnimationsOf(context)
        ? child
        : moves(
            context,
            animation,
            secondaryAnimation,
            allowSnapshotting,
            child,
          );
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // A page that a finger drags back follows the finger.
    final still =
        MediaQuery.disableAnimationsOf(context) && !route.popGestureInProgress;
    final page = platform.buildTransitions<T>(
      route,
      context,
      still ? kAlwaysCompleteAnimation : animation,
      still ? kAlwaysDismissedAnimation : secondaryAnimation,
      child,
    );
    return FadeTransition(
      opacity: still
          ? animation.drive(_QuickFade(animation))
          : kAlwaysCompleteAnimation,
      child: page,
    );
  }
}

/// A fade over the first third of a transition, whichever way it runs. The rest
/// of the time that the platform allows for a slide stays still.
class _QuickFade extends Animatable<double> {
  const _QuickFade(this.animation);

  final Animation<double> animation;

  @override
  double transform(double t) {
    final leaves = animation.status == AnimationStatus.reverse;
    return (leaves ? 1 - (1 - t) * 3 : t * 3).clamp(0, 1).toDouble();
  }
}
