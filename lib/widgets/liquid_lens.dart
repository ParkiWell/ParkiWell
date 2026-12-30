import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'app_shaders.dart';

/// Optical properties of a piece of glass, in logical pixels.
@immutable
class LensStyle {
  /// Width of the curved edge.
  final double bevel;

  /// How far the outermost edge displaces the backdrop.
  final double refraction;

  /// Radius of the frosting.
  final double blur;
  final Color tint;
  final double saturation;

  /// Strength of the light along the rim.
  final double rim;

  /// How far the tint thickens over a backdrop that would hide a label.
  final double adapt;
  final bool dark;

  const LensStyle({
    required this.tint,
    required this.dark,
    this.bevel = 18,
    this.refraction = 30,
    this.blur = 8,
    this.saturation = 1.6,
    this.rim = 0.9,
    this.adapt = 0.74,
  });

  /// The material of the tab bar. The rim still bends what is behind it, and
  /// the tint is heavy enough for a small label over any content.
  factory LensStyle.bar({required bool dark}) => LensStyle(
    dark: dark,
    tint: dark ? const Color(0xC7142038) : const Color(0xB8FFFFFF),
    saturation: dark ? 1.35 : 1.6,
    rim: dark ? 0.55 : 0.95,
    adapt: dark ? 0.9 : 0.74,
  );

  @override
  bool operator ==(Object other) =>
      other is LensStyle &&
      other.bevel == bevel &&
      other.refraction == refraction &&
      other.blur == blur &&
      other.tint == tint &&
      other.saturation == saturation &&
      other.rim == rim &&
      other.adapt == adapt &&
      other.dark == dark;

  @override
  int get hashCode =>
      Object.hash(bevel, refraction, blur, tint, saturation, rim, adapt, dark);
}

/// A bead of glass that rests in a [LiquidLens] and can lift off it.
@immutable
class LensDrop {
  /// Bounds in the coordinates of the lens. They may reach past its edge by
  /// up to [LiquidLens.overflow].
  final Rect rect;

  /// 0 rests in the slab and 1 is fully lifted.
  final double lift;
  final Color tint;

  const LensDrop({required this.rect, required this.lift, required this.tint});
}

/// Refracts whatever is painted behind it, then paints [child] on top.
///
/// The whole effect, including the [drop], is one shader pass that is
/// clipped to the glass, so its cost follows the size of the glass and not
/// of the screen. Check [isSupported] first: without Impeller the caller
/// draws a blurred fallback.
class LiquidLens extends StatefulWidget {
  final double radius;
  final LensStyle style;
  final Widget? child;

  /// Reads the droplet on each repaint. [dropMotion] triggers the repaint,
  /// so a moving droplet never rebuilds or lays out a widget.
  final LensDrop Function()? drop;
  final Listenable? dropMotion;

  /// How far a droplet may reach past the glass.
  static const double overflow = 16;

  const LiquidLens({
    super.key,
    required this.radius,
    required this.style,
    this.drop,
    this.dropMotion,
    this.child,
  });

  static bool get isSupported => AppShaders.glass != null;

  @override
  State<LiquidLens> createState() => _LiquidLensState();
}

class _LiquidLensState extends State<LiquidLens> {
  late final ui.FragmentShader _shader = AppShaders.glass!.fragmentShader();
  Listenable? _motion;

  @override
  void didUpdateWidget(LiquidLens oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dropMotion != widget.dropMotion) _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  void _listen() {
    // A page transition moves the lens without repainting it, and the
    // shader needs its position on screen. The render object therefore
    // repaints with the transition.
    final route = ModalRoute.of(context);
    _motion = Listenable.merge([
      route?.animation,
      route?.secondaryAnimation,
      widget.dropMotion,
    ]);
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LensRenderWidget(
    shader: _shader,
    radius: widget.radius,
    style: widget.style,
    pixelRatio: MediaQuery.devicePixelRatioOf(context),
    drop: widget.drop,
    motion: _motion,
    child: widget.child,
  );
}

class _LensRenderWidget extends SingleChildRenderObjectWidget {
  final ui.FragmentShader shader;
  final double radius;
  final LensStyle style;
  final double pixelRatio;
  final LensDrop Function()? drop;
  final Listenable? motion;

  const _LensRenderWidget({
    required this.shader,
    required this.radius,
    required this.style,
    required this.pixelRatio,
    required this.drop,
    required this.motion,
    super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLens(
    shader: shader,
    radius: radius,
    style: style,
    pixelRatio: pixelRatio,
    drop: drop,
    motion: motion,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderLens renderObject) {
    renderObject
      ..radius = radius
      ..style = style
      ..pixelRatio = pixelRatio
      ..drop = drop
      ..motion = motion;
  }
}

class _RenderLens extends RenderProxyBox {
  _RenderLens({
    required ui.FragmentShader shader,
    required double radius,
    required LensStyle style,
    required double pixelRatio,
    required this.drop,
    required Listenable? motion,
  }) : _shader = shader,
       _radius = radius,
       _style = style,
       _pixelRatio = pixelRatio,
       _motion = motion;

  final ui.FragmentShader _shader;

  double _radius;
  set radius(double value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  LensStyle _style;
  set style(LensStyle value) {
    if (value == _style) return;
    _style = value;
    markNeedsPaint();
  }

  double _pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  LensDrop Function()? drop;

  Listenable? _motion;
  set motion(Listenable? value) {
    if (identical(value, _motion)) return;
    if (attached) _motion?.removeListener(markNeedsPaint);
    _motion = value;
    if (attached) _motion?.addListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _motion?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final bounds = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    // The backdrop texture is in physical pixels. A parent scale changes
    // the lens on screen, so its optics scale with it.
    final scale = _pixelRatio * bounds.width / size.width;
    final drop = this.drop?.call();
    final dropCenter = drop == null
        ? Offset.zero
        : bounds.topLeft +
              drop.rect.center.scale(
                bounds.width / size.width,
                bounds.height / size.height,
              );
    final values = <double>[
      bounds.left * _pixelRatio,
      bounds.top * _pixelRatio,
      bounds.width * _pixelRatio,
      bounds.height * _pixelRatio,
      _radius * scale,
      _style.bevel * scale,
      _style.refraction * scale,
      _style.blur * scale,
      _style.tint.r,
      _style.tint.g,
      _style.tint.b,
      _style.tint.a,
      _style.saturation,
      _style.rim,
      _style.dark ? 1 : 0,
      _style.adapt,
      dropCenter.dx * _pixelRatio,
      dropCenter.dy * _pixelRatio,
      (drop?.rect.width ?? 0) / 2 * scale,
      (drop?.rect.height ?? 0) / 2 * scale,
      drop?.lift ?? 0,
      drop?.tint.r ?? 0,
      drop?.tint.g ?? 0,
      drop?.tint.b ?? 0,
      drop?.tint.a ?? 0,
    ];
    // The engine fills the first two floats with the texture size.
    for (var i = 0; i < values.length; i++) {
      _shader.setFloat(i + 2, values[i]);
    }

    // The shader draws the outline itself. The clip only bounds its work,
    // and it widens while a droplet reaches past the glass.
    final reach = (drop?.lift ?? 0) > 0 ? LiquidLens.overflow : 1.0;
    context.pushClipRect(
      true,
      offset,
      (Offset.zero & size).inflate(reach),
      (context, offset) => context.pushLayer(
        BackdropFilterLayer(filter: ui.ImageFilter.shader(_shader)),
        super.paint,
        offset,
      ),
    );
  }
}
