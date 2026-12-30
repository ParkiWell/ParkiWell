import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'accessibility_scope.dart';
import 'adaptive_layout.dart';
import 'app_page.dart' show kMaxContentWidth, scaledIconSize;
import 'liquid_lens.dart';

/// The color of the page canvas [y] logical pixels below the top of a
/// screen [height] tall.
///
/// The canvas is one vertical blend, so a floating bar can hide content
/// behind the exact color of the canvas under it. That costs one gradient,
/// where a mask would need an offscreen layer the size of the page.
Color canvasColorAt(BuildContext context, double y, double height) {
  final colors = context.colors;
  if (MediaQuery.highContrastOf(context)) return colors.background;
  final t = height <= 0 ? 1.0 : (y / (height * _canvasBlend)).clamp(0.0, 1.0);
  return Color.lerp(colors.canvasTop, colors.background, t)!;
}

/// Fraction of the screen height over which the canvas settles into the
/// background color.
const double _canvasBlend = 0.45;

/// The page canvas: the background color with a clear blue sky at the top.
///
/// The canvas paints once and does not animate. Body text belongs on a
/// solid surface or directly on the canvas at full ink. It also sets the
/// status bar text to contrast with the canvas, because a dark camera or
/// video screen may have changed it.
class AmbientCanvas extends StatelessWidget {
  final Widget child;

  const AmbientCanvas({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final flat = MediaQuery.highContrastOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: context.isDarkMode
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.background,
          gradient: flat
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [colors.canvasTop, colors.background],
                  stops: const [0, _canvasBlend],
                ),
        ),
        child: child,
      ),
    );
  }
}

/// Hides [child] behind the canvas color near the top edge, so scrolling
/// content dissolves under a floating title with no hard line.
///
/// [top] is the distance from the top at which the child is fully visible,
/// and the blend takes the last [topLength] pixels before it. Everything
/// above the blend is covered. A screen with its own floating control under
/// the top bar wraps its scroll view in a second EdgeFade whose [top] is
/// the bottom of that control.
class EdgeFade extends StatelessWidget {
  final Widget child;
  final double top;
  final double topLength;

  const EdgeFade({
    super.key,
    required this.child,
    this.top = 0,
    this.topLength = 20,
  });

  @override
  Widget build(BuildContext context) {
    if (top <= 0) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: top,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _CanvasCoverPainter(
                topLength: topLength,
                colorAt: (y) => canvasColorAt(
                  context,
                  y,
                  MediaQuery.sizeOf(context).height,
                ),
                top: context.colors.canvasTop,
                bottom: context.colors.background,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CanvasCoverPainter extends CustomPainter {
  final double topLength;
  final Color Function(double y) colorAt;
  final Color top;
  final Color bottom;

  const _CanvasCoverPainter({
    required this.topLength,
    required this.colorAt,
    required this.top,
    required this.bottom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // The cover starts below the title bar, and the canvas is measured from
    // the top of the screen. The canvas transform holds that distance.
    final transform = canvas.getTransform();
    final originY = transform[13] / (transform[5] == 0 ? 1 : transform[5]);
    final fadeStart = ((size.height - topLength) / size.height).clamp(0.0, 1.0);
    final atFade = colorAt(originY + size.height - topLength);
    final atEnd = colorAt(originY + size.height);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colorAt(originY), atFade, atEnd.withValues(alpha: 0)],
          stops: [0, fadeStart, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_CanvasCoverPainter oldDelegate) =>
      oldDelegate.topLength != topLength ||
      oldDelegate.top != top ||
      oldDelegate.bottom != bottom;
}

/// Liquid glass, for the layer that floats above content.
///
/// With [live] true the glass refracts what is behind it, which costs one
/// pass over the backdrop. Use it where content scrolls or moves behind the
/// glass, and on one or two surfaces per screen. The default draws the same
/// tint, rim, and shadow with no backdrop pass, for controls that sit on
/// the still canvas.
///
/// Increase Contrast and Reduce Transparency replace the material with an opaque
/// surface.
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;

  /// Replaces the tint of still glass. Keep the alpha at 0.5 or higher so a
  /// label stays readable over any backdrop.
  final Color? tint;
  final bool shadow;
  final bool live;

  const Glass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadius.card)),
    this.padding = EdgeInsets.zero,
    this.tint,
    this.shadow = true,
    this.live = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = context.isDarkMode;
    final content = Padding(padding: padding, child: child);

    final Widget body;
    if (usesSolidSurfaces(context)) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: borderRadius,
          border: Border.all(color: colors.border, width: AppEdge.strong),
        ),
        child: content,
      );
    } else if (live && LiquidLens.isSupported) {
      body = LiquidLens(
        radius: borderRadius.topLeft.x,
        style: LensStyle.bar(dark: isDark),
        child: content,
      );
    } else {
      final painted = CustomPaint(
        foregroundPainter: _GlassRimPainter(
          borderRadius: borderRadius,
          bright: colors.glassRim,
          dim: colors.glassRim.withValues(alpha: isDark ? 0.05 : 0.22),
          edge: isDark
              ? Colors.black.withValues(alpha: 0.3)
              : colors.textPrimary.withValues(alpha: 0.07),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint ?? colors.glassTint,
            borderRadius: borderRadius,
          ),
          child: content,
        ),
      );
      body = ClipRRect(
        borderRadius: borderRadius,
        child: live
            // Renderers without shader filters still get a real blur.
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: painted,
              )
            : painted,
      );
    }

    if (!shadow) return body;
    return GlassShadow(borderRadius: borderRadius, child: body);
  }
}

/// A soft drop shadow around a glass shape. [strength] scales it.
class GlassShadow extends StatelessWidget {
  final BorderRadius borderRadius;
  final double strength;
  final Widget child;

  const GlassShadow({
    super.key,
    required this.borderRadius,
    required this.child,
    this.strength = 1,
  });

  @override
  Widget build(BuildContext context) {
    final base = context.isDarkMode ? 0.45 : 0.16;
    return CustomPaint(
      painter: _GlassShadowPainter(
        borderRadius: borderRadius,
        color: context.colors.shadow.withValues(alpha: base * strength),
      ),
      child: child,
    );
  }
}

/// Paints a soft drop shadow outside a glass shape only.
///
/// The area inside the shape is clipped out. A shadow painted there would
/// be sampled by the backdrop blur and grey the glass, and an outer-only
/// blur of an offset shape leaves a pale second outline under the glass.
class _GlassShadowPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final Color color;

  const _GlassShadowPainter({required this.borderRadius, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final shape = borderRadius.toRRect(Offset.zero & size);
    canvas.save();
    canvas.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(shape.outerRect.inflate(80)),
        Path()..addRRect(shape),
      ),
    );
    canvas.drawRRect(
      shape.shift(const Offset(0, 10)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassShadowPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius || oldDelegate.color != color;
}

class _GlassRimPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final Color bright;
  final Color dim;
  final Color edge;

  const _GlassRimPainter({
    required this.borderRadius,
    required this.bright,
    required this.dim,
    required this.edge,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.5);
    final rrect = borderRadius.toRRect(rect);
    // A faint dark line first, so the glass keeps an edge over a white
    // surface where the bright rim alone would vanish.
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = edge,
    );
    canvas.drawRRect(
      rrect.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            bright,
            dim,
            dim,
            bright.withValues(alpha: bright.a * 0.55),
          ],
          stops: const [0, 0.38, 0.7, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.bright != bright ||
      oldDelegate.dim != dim ||
      oldDelegate.edge != edge;
}

/// A solid card that carries text: the content counterpart of [Glass].
///
/// Without [onTap] the card informs, and lies flat on the page. With it the card
/// acts, so it is raised, and it must show a button or a chevron.
class SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;

  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadius.card)),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: onTap == null
        ? surfaceDecoration(context, borderRadius: borderRadius)
        : raisedDecoration(context, borderRadius: borderRadius),
    child: ClipRRect(
      borderRadius: borderRadius,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: Padding(padding: padding, child: child),
        ),
      ),
    ),
  );
}

/// The look of a surface that informs, such as a list or a chart: a tone and a
/// thin edge, with no shadow.
///
/// The edge groups content and is too faint to mark a control. Increase Contrast
/// makes it strong.
BoxDecoration surfaceDecoration(
  BuildContext context, {
  Color? color,
  Color? edge,
  double edgeWidth = 1,
  BorderRadius borderRadius = const BorderRadius.all(
    Radius.circular(AppRadius.card),
  ),
}) => BoxDecoration(
  color: color ?? context.colors.surface,
  borderRadius: borderRadius,
  border: Border.all(color: edge ?? surfaceEdge(context), width: edgeWidth),
);

/// The look of a card that acts, as a whole or through its button. It stands off
/// the page by a shadow, and in dark mode by a lighter tone. A [color] fills it,
/// for the action that the day suggests.
BoxDecoration raisedDecoration(
  BuildContext context, {
  Color? color,
  BorderRadius borderRadius = const BorderRadius.all(
    Radius.circular(AppRadius.card),
  ),
}) => BoxDecoration(
  color: color ?? context.colors.surfaceRaised,
  borderRadius: borderRadius,
  border: Border.all(color: color ?? surfaceEdge(context)),
  boxShadow: surfaceShadow(context),
);

/// The edge of a surface. White on a pale page needs a gray one, and a dark
/// surface needs a light one.
Color surfaceEdge(BuildContext context) =>
    context.isDarkMode ? context.colors.hairline : context.colors.divider;

/// The shadow of a raised card. Dark mode and Increase Contrast have none: a
/// lighter tone or a strong edge separates the card there.
List<BoxShadow> surfaceShadow(BuildContext context) =>
    context.isDarkMode || MediaQuery.highContrastOf(context)
    ? const []
    : [
        BoxShadow(
          color: context.colors.shadow.withValues(alpha: 0.07),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ];

/// A round glass button for the top bar: back, close, settings.
///
/// The target is 48 by 48 pixels. [tooltip] also labels the button for
/// screen readers.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final Color? iconColor;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 48,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(size / 2);

    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      // The tap action sits on this node because ExcludeSemantics hides
      // the InkWell's own action from assistive technology.
      child: Semantics(
        container: true,
        button: true,
        label: tooltip,
        enabled: onPressed != null,
        onTap: onPressed == null
            ? null
            : () {
                HapticUtils.lightImpact();
                onPressed!();
              },
        child: ExcludeSemantics(
          child: Glass(
            borderRadius: radius,
            shadow: false,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: radius,
                onTap: onPressed == null
                    ? null
                    : () {
                        HapticUtils.lightImpact();
                        onPressed!();
                      },
                child: SizedBox(
                  width: size,
                  height: size,
                  child: Icon(
                    icon,
                    // The icon grows inside a target of one size.
                    size: math.min(scaledIconSize(context, 22), size * 0.6),
                    color: iconColor ?? colors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The solid ground of a pinned button, with a fade above it.
///
/// Content fades out before it reaches the button and does not show again under
/// it.
class DockGround extends StatelessWidget {
  final Widget child;

  /// The color behind the content. Defaults to the canvas.
  final Color? color;

  /// Height of the fade, which is painted above the bounds of this widget.
  final double fade;

  const DockGround({
    super.key,
    required this.child,
    this.color,
    this.fade = fadeExtent,
  });

  static const double fadeExtent = 24;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DockGroundPainter(color ?? context.colors.background, fade),
    child: child,
  );
}

class _DockGroundPainter extends CustomPainter {
  final Color color;
  final double fade;

  const _DockGroundPainter(this.color, this.fade);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    if (fade <= 0) return;
    // One pixel of overlap hides the seam at a fractional position.
    final above = Rect.fromLTRB(0, -fade, size.width, 1);
    canvas.drawRect(
      above,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0), color],
        ).createShader(above),
    );
  }

  @override
  bool shouldRepaint(_DockGroundPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.fade != fade;
}

/// The primary action of a screen, pinned above the home indicator on a solid
/// ground.
///
/// [AppPage] builds one for its `dock`. A page or a sheet with its own layout
/// puts one below its scroll view, whose content ends with 24 pixels or more of
/// padding for the fade.
class ActionDock extends StatelessWidget {
  final Widget child;

  /// The color behind the content. Defaults to the canvas.
  final Color? ground;

  /// The button lines up with a content column of this width.
  final double maxWidth;

  const ActionDock({
    super.key,
    required this.child,
    this.ground,
    this.maxWidth = kMaxContentWidth,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return DockGround(
      color: ground,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.gutter,
          AppSpace.s2,
          AppSpace.gutter,
          bottomInset > 0 ? bottomInset : 14,
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth - AppSpace.gutter * 2,
            ),
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      ),
    );
  }
}

/// A section title on the page, with an optional line that explains it.
class SectionHeading extends StatelessWidget {
  final String title;
  final String? description;

  const SectionHeading({super.key, required this.title, this.description});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: WholeWordText(title, style: textTheme.titleLarge),
          ),
          if (description != null) ...[
            const SizedBox(height: AppSpace.s1),
            WholeWordText(
              description!,
              style: textTheme.bodyMedium?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
