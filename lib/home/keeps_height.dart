import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Never gets shorter while [isOn].
///
/// A recorded dose needs less room than the question about it. If its card
/// shrank at once, everything below would move under the finger that has just
/// answered. The free room stays until the person leaves the page. The minimum
/// height reaches the child, so a surface fills it.
class KeepsHeight extends SingleChildRenderObjectWidget {
  const KeepsHeight({super.key, required this.isOn, required super.child});

  final bool isOn;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderKeepsHeight(isOn: isOn);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderKeepsHeight renderObject,
  ) => renderObject.isOn = isOn;
}

class _RenderKeepsHeight extends RenderProxyBox {
  _RenderKeepsHeight({required bool isOn}) : _isOn = isOn;

  bool _isOn;
  set isOn(bool value) {
    if (value == _isOn) return;
    _isOn = value;
    markNeedsLayout();
  }

  /// The greatest height since [_isOn], or the last one without it.
  double _kept = 0;

  BoxConstraints _forChild(BoxConstraints constraints) => _isOn
      ? constraints.copyWith(
          minHeight: constraints.constrainHeight(
            math.max(_kept, constraints.minHeight),
          ),
        )
      : constraints;

  @override
  void performLayout() {
    child!.layout(_forChild(constraints), parentUsesSize: true);
    size = child!.size;
    _kept = size.height;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child!.getDryLayout(_forChild(constraints));

  @override
  double computeMinIntrinsicHeight(double width) => _isOn
      ? math.max(_kept, super.computeMinIntrinsicHeight(width))
      : super.computeMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _isOn
      ? math.max(_kept, super.computeMaxIntrinsicHeight(width))
      : super.computeMaxIntrinsicHeight(width);
}

/// At least as tall as [next], up to [limit], so that the page below stays in
/// place when [next] follows [child]. Only [child] is shown.
class LeavesRoomFor extends MultiChildRenderObjectWidget {
  LeavesRoomFor({
    super.key,
    required Widget next,
    required this.limit,
    required Widget child,
  }) : super(
         children: [
           Visibility(
             visible: false,
             maintainSize: true,
             maintainAnimation: true,
             maintainState: true,
             child: next,
           ),
           child,
         ],
       );

  final double limit;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLeavesRoom(limit);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderLeavesRoom renderObject,
  ) => renderObject.limit = limit;
}

class _RoomParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderLeavesRoom extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RoomParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RoomParentData> {
  _RenderLeavesRoom(this._limit);

  double _limit;
  set limit(double value) {
    if (value == _limit) return;
    _limit = value;
    markNeedsLayout();
  }

  RenderBox get _next => firstChild!;
  RenderBox get _shown => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RoomParentData) {
      child.parentData = _RoomParentData();
    }
  }

  /// The minimum height reaches the shown child, which places its last line at
  /// the end of the room.
  Size _layOut(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) measure,
  ) {
    final next = measure(_next, constraints.copyWith(minHeight: 0)).height;
    return measure(
      _shown,
      constraints.copyWith(
        minHeight: constraints.constrainHeight(math.min(next, _limit)),
      ),
    );
  }

  @override
  void performLayout() {
    size = _layOut(constraints, (child, constraints) {
      child.layout(constraints, parentUsesSize: true);
      return child.size;
    });
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _layOut(
    constraints,
    (child, constraints) => child.getDryLayout(constraints),
  );

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown.hitTest(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(_shown, offset);
}
