import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'settle_touches.dart';

/// Opens a bottom sheet, and returns the value that it closes with.
///
/// Every sheet of the app opens here. The sheet ignores touches while it
/// settles, on its content and on the page behind it (see [SettleTouches]). It
/// appears without a slide under Reduce Motion, stays below the status bar, and
/// is at most [AppSpace.sheetMaxWidth] wide.
///
/// Use `SheetFrame` for its content. A sheet that lays out itself sets
/// [showDragHandle]. A sheet with a text field wraps its content in a
/// `LeaveGuard`, which keeps typed text from a stray tap.
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
  Color? backgroundColor,
}) {
  final navigator = Navigator.of(context);
  return navigator.push(
    _AppSheetRoute<T>(
      builder: (context) => Theme(
        data: _sheetTheme(context),
        child: Builder(builder: builder),
      ),
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: showDragHandle,
      backgroundColor: backgroundColor,
      clipBehavior: Clip.antiAlias,
      sheetAnimationStyle: _animationStyle(context),
    ),
  );
}

/// Opens a dialog, and returns the value that it closes with.
///
/// Every dialog of the app opens here, with the same pause for touches and the
/// same respect for Reduce Motion as [showAppSheet]. For a question with
/// answers, use `showChoiceDialog`.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool useSafeArea = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push(
    _AppDialogRoute<T>(
      context: context,
      builder: (context) => Theme(
        data: _sheetTheme(context),
        child: Builder(builder: builder),
      ),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierDismissible: isDismissible,
      useSafeArea: useSafeArea,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      animationStyle: _animationStyle(context),
    ),
  );
}

AnimationStyle? _animationStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null;

/// A field on the lighter ground of a dark sheet takes the tone of a card, or
/// its fill would match the ground.
ThemeData _sheetTheme(BuildContext context) {
  final theme = Theme.of(context);
  return theme.copyWith(
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      fillColor: context.colors.surface,
    ),
  );
}

/// The name of a dialog that builds its own surface, for a screen reader.
///
/// On iOS a screen reader goes to the title at once, so a name would be read
/// before it as well.
String modalName(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS
    ? ''
    : MaterialLocalizations.of(context).dialogLabel;

/// Leaves the space around a sheet or a dialog out of the reading order. Each
/// of them has a button that closes it, so the space would be one more element
/// that says nothing.
mixin _SilentBarrier<T> on ModalRoute<T> {
  @override
  bool get semanticsDismissible => false;
}

class _AppSheetRoute<T> extends ModalBottomSheetRoute<T>
    with _SilentBarrier<T> {
  _AppSheetRoute({
    required super.builder,
    required super.isScrollControlled,
    super.capturedThemes,
    super.useSafeArea,
    super.showDragHandle,
    super.backgroundColor,
    super.clipBehavior,
    super.sheetAnimationStyle,
  });

  // The page of the route covers the screen, so a touch it holds back does not
  // reach the barrier.
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => SettleTouches(
    child: super.buildPage(context, animation, secondaryAnimation),
  );
}

class _AppDialogRoute<T> extends DialogRoute<T> with _SilentBarrier<T> {
  _AppDialogRoute({
    required super.context,
    required super.builder,
    super.themes,
    super.barrierDismissible,
    super.useSafeArea,
    super.traversalEdgeBehavior,
    super.animationStyle,
  });

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => SettleTouches(
    child: SizedBox.expand(
      child: super.buildPage(context, animation, secondaryAnimation),
    ),
  );
}
