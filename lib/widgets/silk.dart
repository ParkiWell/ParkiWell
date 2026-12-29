import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../theme/app_theme.dart';
import 'app_shaders.dart';

/// Counts up 30 times a second on the shared frame clock.
///
/// Slow idle motion needs only every second display frame. Surfaces that
/// repaint when this changes do so in the same frame, so two of them cost no
/// more frames than one.
int idleBeat() =>
    SchedulerBinding.instance.currentFrameTimeStamp.inMicroseconds ~/ 33333;

/// Colors and light for one use of the silk.
@immutable
class SilkPalette {
  final Color base;
  final Color deep;
  final Color mid;
  final Color light;
  final Color accent;

  /// Brightness of a fold in full shade.
  final double floor;
  final double gloss;

  const SilkPalette({
    required this.base,
    required this.deep,
    required this.mid,
    required this.light,
    required this.accent,
    required this.floor,
    required this.gloss,
  });

  /// The full-screen backdrop of launch and setup. It fades into the page
  /// canvas.
  factory SilkPalette.backdrop(BuildContext context) => context.isDarkMode
      ? SilkPalette(
          base: context.colors.background,
          deep: const Color(0xFF0A2A7A),
          mid: const Color(0xFF2866EE),
          light: const Color(0xFF8DB8FF),
          accent: const Color(0xFF17A9A4),
          floor: 0.62,
          gloss: 0.30,
        )
      : SilkPalette(
          base: context.colors.background,
          deep: const Color(0xFF1F5BEA),
          mid: const Color(0xFF5C97FF),
          light: const Color(0xFFDCEBFF),
          accent: const Color(0xFF6FE0DA),
          floor: 0.86,
          gloss: 0.42,
        );

  /// A card that carries white text. Every color keeps white at 4:1 or
  /// better, and the gloss is low so no highlight washes out a word.
  static const SilkPalette card = SilkPalette(
    base: Color(0xFF1B4BC0),
    deep: Color(0xFF12388F),
    mid: Color(0xFF1F55D2),
    light: Color(0xFF3672E8),
    accent: Color(0xFF0F7F8A),
    floor: 0.70,
    gloss: 0.05,
  );
}

/// The ParkiWell signature surface: slow folds of lit silk.
///
/// [horizon] is the fraction of the height the cloth covers, and [phase]
/// rearranges the folds. Changes to either one animate. The cloth lifts
/// under a finger when [interactive] is true. Reduce Motion holds it still.
class SilkBackdrop extends StatefulWidget {
  final double horizon;
  final double phase;

  /// 0 is lively and 1 is smooth.
  final double calm;
  final bool interactive;
  final Duration duration;

  /// Opens the cloth outward from [bloomCenter] as it goes from 0 to 1.
  /// Null shows all of it.
  final Animation<double>? bloom;

  /// Where the opening starts, as a fraction of the width and height.
  final Offset bloomCenter;

  const SilkBackdrop({
    super.key,
    this.horizon = 0.66,
    this.phase = 0,
    this.calm = 0.2,
    this.interactive = true,
    this.duration = const Duration(milliseconds: 1100),
    this.bloom,
    this.bloomCenter = const Offset(0.5, 0.5),
  });

  @override
  State<SilkBackdrop> createState() => _SilkBackdropState();
}

class _SilkBackdropState extends State<SilkBackdrop>
    with TickerProviderStateMixin {
  final _frame = ValueNotifier<double>(0);
  late final Ticker _clock = createTicker(_onTick);
  late final AnimationController _shift = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 1400),
  );

  late double _fromHorizon = widget.horizon;
  late double _fromPhase = widget.phase;
  late double _fromCalm = widget.calm;
  Offset _touch = const Offset(0.5, 0.3);

  static const _curve = Curves.easeInOutCubic;

  double _between(double from, double to) =>
      from + (to - from) * _curve.transform(_shift.value);

  int _beat = -1;

  void _onTick(Duration elapsed) {
    final now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final busy =
        _shift.isAnimating ||
        _press.value > 0 ||
        (widget.bloom?.isAnimating ?? false);
    final beat = idleBeat();
    if (!busy && beat == _beat) return;
    _beat = beat;
    _frame.value = now;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _clock.isActive) _clock.stop();
    if (!still && !_clock.isActive) _clock.start();
  }

  @override
  void didUpdateWidget(SilkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.horizon == widget.horizon &&
        oldWidget.phase == widget.phase &&
        oldWidget.calm == widget.calm) {
      return;
    }
    _fromHorizon = _between(_fromHorizon, oldWidget.horizon);
    _fromPhase = _between(_fromPhase, oldWidget.phase);
    _fromCalm = _between(_fromCalm, oldWidget.calm);
    _shift.duration = widget.duration;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shift.value = 1;
    } else {
      _shift.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _shift.dispose();
    _press.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _moveTouch(Offset position) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    _touch = Offset(position.dx / size.width, position.dy / size.height);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final palette = SilkPalette.backdrop(context);
    final cloth = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SilkPainter(
          palette: palette,
          repaint: Listenable.merge([_frame, _shift, _press, widget.bloom]),
          read: () => _SilkState(
            time: _frame.value,
            horizon: _between(_fromHorizon, widget.horizon),
            phase: _between(_fromPhase, widget.phase),
            calm: _between(_fromCalm, widget.calm),
            touch: _touch,
            press: Curves.easeOut.transform(_press.value),
            bloom: widget.bloom?.value ?? 1,
            bloomCenter: widget.bloomCenter,
          ),
        ),
      ),
    );
    if (!widget.interactive || still) return cloth;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _moveTouch(event.localPosition);
        _press.forward();
      },
      onPointerMove: (event) => _moveTouch(event.localPosition),
      onPointerUp: (_) => _press.reverse(),
      onPointerCancel: (_) => _press.reverse(),
      child: cloth,
    );
  }
}

@immutable
class _SilkState {
  final double time;
  final double horizon;
  final double phase;
  final double calm;
  final Offset touch;
  final double press;
  final double bloom;
  final Offset bloomCenter;

  const _SilkState({
    required this.time,
    required this.horizon,
    required this.phase,
    required this.calm,
    this.touch = const Offset(0.5, 0.5),
    this.press = 0,
    this.bloom = 1,
    this.bloomCenter = const Offset(0.5, 0.5),
  });
}

class _SilkPainter extends CustomPainter {
  final SilkPalette palette;
  final _SilkState Function() read;

  /// One shader serves every frame of this painter. Creating it per frame
  /// would add work to the only surface that repaints continuously.
  final ui.FragmentShader? _shader = AppShaders.silk?.fragmentShader();

  _SilkPainter({required this.palette, required this.read, super.repaint});

  /// Skips the opening seconds, where every wave starts in step and the
  /// folds look regular.
  static const double _timeOffset = 3;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final state = read();
    final rect = Offset.zero & size;
    final shader = _shader;
    if (shader == null) {
      if (state.bloom >= 1) _paintGradient(canvas, rect, state);
      return;
    }

    var index = 0;
    void add(double value) => shader.setFloat(index++, value);
    void addColor(Color color) {
      add(color.r);
      add(color.g);
      add(color.b);
      add(1);
    }

    add(size.width);
    add(size.height);
    add(state.time + _timeOffset);
    add(state.touch.dx);
    add(state.touch.dy);
    add(state.press);
    add(state.calm);
    add(state.horizon);
    add(state.phase);
    addColor(palette.base);
    addColor(palette.deep);
    addColor(palette.mid);
    addColor(palette.light);
    addColor(palette.accent);
    add(palette.floor);
    add(palette.gloss);
    add(state.bloomCenter.dx);
    add(state.bloomCenter.dy);
    // Far enough at 1 to pass every corner of a tall screen.
    add(
      state.bloom >= 1 ? 100 : state.bloom * (size.aspectRatio > 1 ? 2 : 2.2),
    );
    canvas.drawRect(rect, Paint()..shader = shader);
  }

  void _paintGradient(Canvas canvas, Rect rect, _SilkState state) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomCenter,
          colors: [palette.mid, palette.deep, palette.base],
          stops: [
            0,
            (state.horizon * 0.6).clamp(0.0, 1.0),
            state.horizon.clamp(0.0, 1.0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_SilkPainter oldDelegate) =>
      oldDelegate.palette.base != palette.base ||
      oldDelegate.palette.deep != palette.deep;
}

/// Draws one arrangement of the card silk from a stored picture.
///
/// The folds never move, so running the shader on every scrolled frame would
/// repeat the same work. The picture is stored at the logical size, which is
/// enough for soft folds, and one painter call later stretches it.
class _StillSilkPainter extends CustomPainter {
  final double seed;

  const _StillSilkPainter(this.seed);

  static final Map<(double, int, int), ui.Image> _pictures = {};

  /// A screen shows one card, and rotation or a second size adds another.
  static const int _maximumPictures = 8;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final width = size.width.ceil();
    final height = size.height.ceil();
    final key = (seed, width, height);
    // Reading a picture again moves it to the end, so the oldest is dropped.
    final picture = _pictures.remove(key) ?? _draw(width, height);
    _pictures[key] = picture;
    if (_pictures.length > _maximumPictures) {
      _pictures.remove(_pictures.keys.first)?.dispose();
    }
    canvas.drawImageRect(
      picture,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  ui.Image _draw(int width, int height) {
    final recorder = ui.PictureRecorder();
    _SilkPainter(
      palette: SilkPalette.card,
      read: () =>
          _SilkState(time: seed * 7, horizon: 3, phase: seed, calm: 0.35),
    ).paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }

  @override
  bool shouldRepaint(_StillSilkPainter oldDelegate) => oldDelegate.seed != seed;
}

/// The level 1 surface of a screen: a still piece of silk that holds the
/// single most important item. White text is readable on all of it.
///
/// A screen has at most one. [seed] picks the arrangement of the folds, so
/// two screens do not show the same piece.
class HeroSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double seed;
  final BorderRadius borderRadius;

  const HeroSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(26),
    this.seed = 0,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadius.hero)),
  });

  @override
  Widget build(BuildContext context) {
    final flat = MediaQuery.highContrastOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: SilkPalette.card.deep.withValues(
              alpha: context.isDarkMode ? 0.5 : 0.28,
            ),
            blurRadius: 34,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: flat ? null : _StillSilkPainter(seed),
            child: ColoredBox(
              color: flat ? SilkPalette.card.deep : Colors.transparent,
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: Colors.white),
                child: IconTheme.merge(
                  data: const IconThemeData(color: Colors.white),
                  child: Padding(padding: padding, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
