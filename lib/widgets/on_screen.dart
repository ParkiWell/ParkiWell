import 'package:flutter/widgets.dart';

/// Tells a widget whether the scroll view around it shows it, so that a moving
/// picture stops once nobody can see it.
mixin OnScreen<T extends StatefulWidget> on State<T> {
  ScrollPosition? _scroll;
  bool _isOnScreen = true;

  /// True without a scroll view around the widget.
  bool get isOnScreen => _isOnScreen;

  /// Called when [isOnScreen] has changed.
  void onScreenChanged();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ScrollPosition? scroll = Scrollable.maybeOf(context)?.position;
    if (scroll == _scroll) return;
    _scroll?.removeListener(_check);
    _scroll = scroll?..addListener(_check);
    // A widget can start below the edge of the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _check();
    });
  }

  void _check() {
    final RenderObject? box = context.findRenderObject();
    final RenderObject? viewport = _scroll?.context.storageContext
        .findRenderObject();
    if (box is! RenderBox || viewport is! RenderBox || !box.hasSize) return;
    final double top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final bool isOnScreen =
        top < viewport.size.height && top + box.size.height > 0;
    if (isOnScreen == _isOnScreen) return;
    _isOnScreen = isOnScreen;
    onScreenChanged();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_check);
    super.dispose();
  }
}
