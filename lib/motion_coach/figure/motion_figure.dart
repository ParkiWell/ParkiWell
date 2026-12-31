import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/slow_ticker.dart';
import '../motion_exercise_catalog.dart';
import 'figure_painter.dart';
import 'figure_specs.dart';
import 'figure_timing.dart';

/// The drawn person who shows an exercise.
///
/// The figure is an illustration. It has no clock of its own: [moment] says
/// where the movement is, and a change of it repaints the figure without a
/// build. It fills its box and has no ground.
class MotionFigure extends StatelessWidget {
  const MotionFigure({
    super.key,
    required this.exercise,
    required ValueListenable<FigureMoment> this.moment,
    this.onStage = true,
  }) : _at = null,
       _isSign = false;

  /// The figure at its most telling moment, with the arrow, or at [at].
  const MotionFigure.still({
    super.key,
    required this.exercise,
    FigureMoment? at,
    this.onStage = true,
  }) : moment = null,
       _at = at,
       _isSign = false;

  /// One raised hand, the sign that starts [exercise], in its position.
  const MotionFigure.handSign({
    super.key,
    required this.exercise,
    this.onStage = true,
  }) : moment = null,
       _at = null,
       _isSign = true;

  final MotionExerciseDefinition exercise;
  final ValueListenable<FigureMoment>? moment;
  final FigureMoment? _at;
  final bool _isSign;

  /// Whether the ground is the dark blue of a demonstration. Otherwise it is a
  /// card in the colors of the theme.
  final bool onStage;

  @override
  Widget build(BuildContext context) {
    final FigureSpec spec = _isSign
        ? handSignSpec(isSeated: exercise.equipment == MotionEquipment.chair)
        : figureSpecs[exercise.exerciseId]!;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _FigurePainter(
          scene: FigureScene.of(spec),
          moment:
              moment ??
              AlwaysStoppedAnimation<FigureMoment>(
                _at ?? FigureMoment(spec.pictureAt, arrow: 1),
              ),
          tones: onStage
              ? FigureTones.onStage
              : context.isDarkMode
              ? FigureTones.onDark
              : FigureTones.onLight,
        ),
      ),
    );
  }
}

class _FigurePainter extends CustomPainter {
  _FigurePainter({
    required this.scene,
    required this.moment,
    required this.tones,
  }) : super(repaint: moment);

  final FigureScene scene;
  final ValueListenable<FigureMoment> moment;
  final FigureTones tones;

  @override
  void paint(Canvas canvas, Size size) {
    final FigureMoment now = moment.value;
    scene.paint(
      canvas,
      size,
      tones,
      amount: now.amount,
      otherSide: now.otherSide,
      arrow: now.arrow,
    );
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.scene != scene ||
      old.tones != tones ||
      old.moment.value != moment.value;
}

/// The two halves of a repetition.
enum FigurePhase { goingOut, comingBack }

/// The figure of a live session, which follows the person.
///
/// It moves slowly to the end of [phase] and waits there, so it never sets a
/// pace. Pass `goingOut` while the person rests or moves out, and `comingBack`
/// from the farthest point until they are back. Without a phase the figure is
/// dimmed and keeps its position. Reduce Motion changes between two still
/// pictures.
class MotionPhaseFigure extends StatefulWidget {
  const MotionPhaseFigure({
    super.key,
    required this.exercise,
    required this.phase,
    this.otherSide = false,
    this.onStage = true,
  });

  final MotionExerciseDefinition exercise;
  final FigurePhase? phase;

  /// Shows the left side of the figure at work instead of the right one.
  final bool otherSide;
  final bool onStage;

  @override
  State<MotionPhaseFigure> createState() => _MotionPhaseFigureState();
}

class _MotionPhaseFigureState extends State<MotionPhaseFigure> {
  static const Duration _wholeWay = Duration(seconds: 2);

  final ValueNotifier<FigureMoment> _moment = ValueNotifier<FigureMoment>(
    FigureMoment.start,
  );
  late final SlowTicker _ticker = SlowTicker(_move);
  double _from = 0;

  double get _target => widget.phase == FigurePhase.goingOut ? 1 : 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(MotionPhaseFigure old) {
    super.didUpdateWidget(old);
    if (old.exercise.exerciseId != widget.exercise.exerciseId ||
        old.otherSide != widget.otherSide) {
      _moment.value = FigureMoment(0, otherSide: widget.otherSide, arrow: 1);
    } else if (old.phase == widget.phase) {
      return;
    }
    _follow();
  }

  void _follow() {
    _ticker
      ..run(false)
      ..restart();
    if (widget.phase == null) return;
    _from = _moment.value.amount;
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _show(_target);
    } else {
      _show(_from);
      _ticker.run(_from != _target);
    }
  }

  void _move(Duration elapsed) {
    final double way = (_target - _from).abs();
    final double t = elapsed.inMicroseconds / (_wholeWay.inMicroseconds * way);
    if (t >= 1) {
      _ticker.run(false);
      _show(_target);
    } else {
      _show(_from + (_target - _from) * FigureMoment.ease(t));
    }
  }

  void _show(double amount) {
    final bool isReturning = widget.phase == FigurePhase.comingBack;
    _moment.value = FigureMoment(
      amount,
      otherSide: widget.otherSide,
      isReturning: isReturning,
      arrow: isReturning ? 0 : 1,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _moment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: widget.phase == null ? 0.4 : 1,
    child: MotionFigure(
      exercise: widget.exercise,
      moment: _moment,
      onStage: widget.onStage,
    ),
  );
}
