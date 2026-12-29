import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_shaders.dart';
import 'parkiwell_mark.dart';
import 'silk.dart' show idleBeat;

/// The ParkiWell mark as a solid, polished object.
///
/// It sways at rest and turns with a drag. A tap spins it away from the
/// finger and sends a ripple of light along the strokes. The mark draws
/// itself from the base up as [grow] goes from 0 to 1.
///
/// Reduce Motion holds it still, and the flat mark takes its place when the
/// shader is unavailable.
class Logo3D extends StatefulWidget {
  final double size;

  /// How much of the mark is drawn. Null draws all of it.
  final Animation<double>? grow;

  /// A change of this value sends one ripple through the mark.
  final Object? pulse;

  const Logo3D({super.key, required this.size, this.grow, this.pulse});

  @override
  State<Logo3D> createState() => _Logo3DState();
}

class _Logo3DState extends State<Logo3D> with SingleTickerProviderStateMixin {
  final _frame = ValueNotifier<int>(0);
  late final Ticker _clock = createTicker(_onTick);
  final _pose = _LogoPose();

  double _last = 0;
  int _beat = -1;
  bool _dragging = false;

  // A soft spring. The mark swings past its rest position about twice.
  static const double _stiffness = 26;
  static const double _damping = 3.4;
  static const double _turn = 2 * math.pi;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      if (_clock.isActive) _clock.stop();
      _pose.reset();
    } else if (!_clock.isActive && AppShaders.logo != null) {
      _last = 0;
      _clock.start();
    }
  }

  @override
  void didUpdateWidget(Logo3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulse != widget.pulse && _clock.isActive) {
      _pose.startRipple(Offset.zero);
      _pose.yawSpeed += 2.4;
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    // A long frame would make the spring overshoot, so the step is capped.
    final dt = math.min(now - _last, 1 / 30);
    _last = now;
    _pose.time = now;
    _pose.rippleAge += dt;

    if (!_dragging) {
      // Rest is the nearest full turn, so a hard spin carries on around.
      final home = (_pose.yaw / _turn).roundToDouble() * _turn;
      _pose.yawSpeed +=
          ((home - _pose.yaw) * _stiffness - _pose.yawSpeed * _damping) * dt;
      _pose.pitchSpeed +=
          (-_pose.pitch * _stiffness - _pose.pitchSpeed * _damping) * dt;
      _pose.yaw += _pose.yawSpeed * dt;
      _pose.pitch += _pose.pitchSpeed * dt;
    }

    final busy =
        _dragging ||
        _pose.rippleAge < _LogoPose.rippleSeconds ||
        _pose.yawSpeed.abs() + _pose.pitchSpeed.abs() > 0.05 ||
        (widget.grow?.isAnimating ?? false);
    final beat = idleBeat();
    if (!busy && beat == _beat) return;
    _beat = beat;
    _frame.value++;
  }

  Offset _fromCenter(Offset local) =>
      Offset(local.dx / widget.size - 0.5, local.dy / widget.size - 0.5);

  void _onTap(TapUpDetails details) {
    final at = _fromCenter(details.localPosition);
    HapticUtils.mediumImpact();
    // The pressed side turns away from the finger.
    final side = at.dx < 0 ? -1.0 : 1.0;
    _pose.yawSpeed += side * 15;
    _pose.pitchSpeed += at.dy * 9;
    _pose.startRipple(at);
  }

  void _onDrag(DragUpdateDetails details) {
    final scale = 3.4 / widget.size;
    _pose.yaw += details.delta.dx * scale;
    _pose.pitch = (_pose.pitch - details.delta.dy * scale).clamp(-0.9, 0.9);
  }

  void _release(DragEndDetails details) {
    final speed = details.velocity.pixelsPerSecond * (3.4 / widget.size);
    _dragging = false;
    _pose.yawSpeed = speed.dx.clamp(-22, 22);
    _pose.pitchSpeed = (-speed.dy).clamp(-8, 8);
    HapticUtils.lightImpact();
  }

  @override
  Widget build(BuildContext context) {
    final program = AppShaders.logo;
    final field = AppShaders.logoField;
    final dark = context.isDarkMode;
    if (program == null || field == null) {
      return Center(
        child: ParkiWellMark(
          size: widget.size * 0.8,
          color: context.colors.textPrimary,
        ),
      );
    }

    final mark = Semantics(
      image: true,
      label: 'ParkiWell',
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _LogoPainter(
            shader: program.fragmentShader(),
            field: field,
            pose: _pose,
            grow: widget.grow,
            finish: dark ? _LogoFinish.night : _LogoFinish.day,
            repaint: Listenable.merge([_frame, widget.grow]),
          ),
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return mark;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTapUp: _onTap,
      onPanStart: (_) {
        HapticUtils.selectionClick();
        _dragging = true;
        _pose.yawSpeed = 0;
        _pose.pitchSpeed = 0;
      },
      onPanUpdate: _onDrag,
      onPanEnd: _release,
      onPanCancel: () => _dragging = false,
      child: mark,
    );
  }
}

/// The moving state of the mark. The painter reads it on every frame.
class _LogoPose {
  static const double rippleSeconds = 1.1;

  double time = 0;
  double yaw = 0;
  double pitch = 0;
  double yawSpeed = 0;
  double pitchSpeed = 0;
  double rippleAge = rippleSeconds;
  Offset rippleCenter = Offset.zero;

  void startRipple(Offset center) {
    rippleCenter = center;
    rippleAge = 0;
  }

  void reset() {
    time = 0;
    yaw = pitch = yawSpeed = pitchSpeed = 0;
    rippleAge = rippleSeconds;
  }

  double get swayingYaw => yaw - 0.30 + 0.24 * math.sin(time * 0.62);
  double get swayingPitch => pitch + 0.14 + 0.07 * math.sin(time * 0.47 + 1);
}

/// The material of the mark for one brightness.
@immutable
class _LogoFinish {
  final Color body;
  final Color sky;
  final Color ground;
  final Color glow;

  const _LogoFinish({
    required this.body,
    required this.sky,
    required this.ground,
    required this.glow,
  });

  static const day = _LogoFinish(
    body: Color(0xFFF3F8FF),
    sky: Color(0xFFFFFFFF),
    ground: Color(0xFF1F55DC),
    glow: Color(0xFF5CE1E6),
  );

  static const night = _LogoFinish(
    body: Color(0xFFE4EEFF),
    sky: Color(0xFFFFFFFF),
    ground: Color(0xFF2258DE),
    glow: Color(0xFF5CE1E6),
  );
}

class _LogoPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final ui.Image field;
  final _LogoPose pose;
  final Animation<double>? grow;
  final _LogoFinish finish;

  _LogoPainter({
    required this.shader,
    required this.field,
    required this.pose,
    required this.grow,
    required this.finish,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final drawn = grow?.value ?? 1;
    if (size.isEmpty || drawn <= 0) return;
    var index = 0;
    void add(double value) => shader.setFloat(index++, value);
    void addColor(Color color) {
      add(color.r);
      add(color.g);
      add(color.b);
      add(1);
    }

    final age = (pose.rippleAge / _LogoPose.rippleSeconds).clamp(0.0, 1.0);
    add(size.width);
    add(size.height);
    add(pose.swayingYaw);
    add(pose.swayingPitch);
    add(drawn);
    add(pose.rippleCenter.dx);
    add(pose.rippleCenter.dy);
    add(Curves.easeOut.transform(age) * 1.1);
    add(0.55 * (1 - age));
    addColor(finish.body);
    addColor(finish.sky);
    addColor(finish.ground);
    addColor(finish.glow);
    shader.setImageSampler(0, field);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) =>
      oldDelegate.finish != finish || oldDelegate.grow != grow;
}
