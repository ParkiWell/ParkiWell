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
