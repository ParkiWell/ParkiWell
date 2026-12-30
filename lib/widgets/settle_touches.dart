import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// How long something that has just appeared ignores touches.
const Duration kTouchSettle = Duration(milliseconds: 600);

/// Ignores touches on [child] for [duration], so the second tap of a tremor
/// cannot answer what the first tap opened.
///
/// Only touches are held back. A screen reader, a switch, and a keyboard act on
/// a control that has focus, so their actions work at once. A held touch does
/// not reach what is behind [child] either.
class SettleTouches extends StatefulWidget {
  /// Pauses when [child] first appears, and again each time [trigger] changes.
  const SettleTouches({
    super.key,
    required this.child,
    this.trigger,
    this.duration = kTouchSettle,
  }) : _afterReturn = false;

  /// Pauses while a page above this one is leaving, and for [duration] from the
  /// moment it starts to leave if that is longer. Two pages can have a button in
  /// one place, and a second tap would go through the leaving page to the button
  /// below.
  const SettleTouches.afterReturn({super.key, required this.child})
    : trigger = null,
      duration = kTouchSettle,
      _afterReturn = true;

  final Widget child;
  final Object? trigger;
  final Duration duration;
  final bool _afterReturn;

  @override
  State<SettleTouches> createState() => _SettleTouchesState();
}

class _SettleTouchesState extends State<SettleTouches>
    with SingleTickerProviderStateMixin {
  /// Counts from the first frame that shows the child. A timer would count from
  /// the call that opened it, and a slow first frame would use up the pause.
  late final AnimationController _pause;
  Animation<double>? _pageAbove;

  /// Whether the page above is on its way out. A finger that drags it back does
  /// not count, because the person can still let it return.
  bool _isLeaving = false;

  bool get _holdsTouches =>
      _pause.isAnimating || !(_pageAbove?.isDismissed ?? true);

  @override
  void initState() {
    super.initState();
    _pause = AnimationController(
      vsync: this,
      duration: widget.duration,
      animationBehavior: AnimationBehavior.preserve,
    );
    if (!widget._afterReturn) _pause.forward();
  }

  @override
  void didUpdateWidget(SettleTouches oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pause.duration = widget.duration;
    if (oldWidget.trigger != widget.trigger) _pause.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget._afterReturn) return;
    final pageAbove = ModalRoute.of(context)?.secondaryAnimation;
    if (identical(pageAbove, _pageAbove)) return;
    _pageAbove?.removeStatusListener(_onPageAbove);
    _pageAbove = pageAbove?..addStatusListener(_onPageAbove);
  }

  void _onPageAbove(AnimationStatus status) {
    final wasLeaving = _isLeaving;
    _isLeaving = status == AnimationStatus.reverse;
    // A page can also go at once, or under the finger that dragged it out.
    final isGone = status.isDismissed && !wasLeaving;
    if (_isLeaving || isGone) _pause.forward(from: 0);
  }

  @override
  void dispose() {
    _pageAbove?.removeStatusListener(_onPageAbove);
    _pause.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _TouchGate(isClosed: () => _holdsTouches, child: widget.child);
}

class _TouchGate extends SingleChildRenderObjectWidget {
  const _TouchGate({required this.isClosed, required super.child});

  final bool Function() isClosed;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTouchGate(isClosed);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderTouchGate renderObject,
  ) => renderObject.isClosed = isClosed;
}

/// Fails the hit test of its child and changes nothing else. An
/// [AbsorbPointer] would also block the actions of a screen reader.
class _RenderTouchGate extends RenderProxyBox {
  _RenderTouchGate(this.isClosed);

  bool Function() isClosed;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      isClosed()
      ? size.contains(position)
      : super.hitTest(result, position: position);
}
