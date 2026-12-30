import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show ExerciseCueKind;

import '../theme/app_theme.dart';
import 'motion_body_painter.dart';
import 'motion_coach_layout.dart';
import 'motion_demonstration_view.dart' show GuideFigureTones;
import 'motion_exercise_catalog.dart';
import 'motion_session_gauge.dart' show MotionGauge;

/// Color of the limb to change. It differs from the guide's blue in
/// brightness as well as hue, and a label always goes with it.
const Color motionAttention = Color(0xFFD9660A);

/// Whether a still picture of the furthest point shows what [kind] asks for.
/// Pace and smoothness only exist in motion.
bool poseShowsCue(ExerciseCueKind kind) => switch (kind) {
  ExerciseCueKind.amplitude ||
  ExerciseCueKind.smallerRange ||
  ExerciseCueKind.symmetry ||
  ExerciseCueKind.bothSides ||
  ExerciseCueKind.sideLean ||
  ExerciseCueKind.straighterElbows ||
  ExerciseCueKind.straighterKnee ||
  ExerciseCueKind.differentMovement => true,
  _ => false,
};

/// The furthest point of a movement over the same point of the guide.
///
/// Both bodies have the same torso length and place, so a gap between them is
/// a difference in the movement and not in how far away someone stood. The
/// person's limbs are orange, the guide's are blue, and arrows lead from one
/// to the other.
class MotionPoseCompare extends StatelessWidget {
  const MotionPoseCompare({
    super.key,
    required this.you,
    required this.guide,
    required this.exercise,
    this.guideLabel = 'Guide',
  });

  /// 33 landmarks in picture units that are equal in both directions.
  final List<Offset> you;
  final List<Offset> guide;
  final MotionExerciseDefinition exercise;

  /// The live session calls it the guide, and a report the reference.
  final String guideLabel;

  @override
  Widget build(BuildContext context) {
    final (List<Offset> person, List<Offset> target) = alignedPoses(
      you: you,
      guide: guide,
      exercise: exercise,
    );
    final GuideFigureTones tones = GuideFigureTones.of(context);
    return Column(
      children: <Widget>[
        Expanded(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: _ComparePainter(
                you: person,
                guide: target,
                exercise: exercise,
                tones: tones,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const _Key(label: 'You', color: motionAttention),
            const SizedBox(width: 28),
            _Key(label: guideLabel, color: tones.highlight),
          ],
        ),
      ],
    );
  }
}

/// A gap shorter than this share of the torso needs no arrow.
const double _smallGap = 0.22;

/// The hands and feet that lead the exercise.
const List<int> _arrowJoints = <int>[15, 16, 27, 28];

/// Whether the picture of [you] over [guide] has an arrow.
bool posesDiffer({
  required List<Offset> you,
  required List<Offset> guide,
  required MotionExerciseDefinition exercise,
}) {
  final (List<Offset> person, List<Offset> target) = alignedPoses(
    you: you,
    guide: guide,
    exercise: exercise,
  );
  return _arrowJoints.any(
    (int joint) =>
        exercise.activeLandmarks.contains(joint) &&
        (person[joint] - target[joint]).distance >= _smallGap,
  );
}

/// [you] and [guide] around the same hips, with the same torso length, facing
/// the same way.
(List<Offset> you, List<Offset> guide) alignedPoses({
  required List<Offset> you,
  required List<Offset> guide,
  required MotionExerciseDefinition exercise,
}) {
  final List<Offset> person = _normalized(you);
  return (person, _facing(_normalized(guide), person, exercise));
}

List<Offset> _normalized(List<Offset> pose) {
  final Offset neck = (pose[11] + pose[12]) / 2;
  final Offset pelvis = (pose[23] + pose[24]) / 2;
  final double torso = math.max((neck - pelvis).distance, 1e-6);
  return <Offset>[for (final Offset point in pose) (point - pelvis) / torso];
}

/// [guide] turned to face the same way as [person], with the same side in
/// motion.
///
/// A front camera shows people mirrored, so their left shoulder can be on
/// either side of the picture.
List<Offset> _facing(
  List<Offset> guide,
  List<Offset> person,
  MotionExerciseDefinition exercise,
) {
  List<Offset> flipped(List<Offset> pose) => <Offset>[
    for (final Offset point in pose) Offset(-point.dx, point.dy),
  ];
  // Landmarks past the face come in pairs, an odd left and an even right.
  List<Offset> swapped(List<Offset> pose) => <Offset>[
    for (int i = 0; i < pose.length; i += 1)
      pose[i < 11
          ? i
          : i.isOdd
          ? i + 1
          : i - 1],
  ];
  double facing(List<Offset> pose) => pose[11].dx - pose[12].dx;

  final List<Offset> facingSame = facing(guide) * facing(person) < 0
      ? flipped(guide)
      : guide;
  final List<Offset> otherSide = swapped(flipped(facingSame));
  double gap(List<Offset> pose) => <double>[
    for (final int joint in exercise.activeLandmarks)
      (pose[joint] - person[joint]).distance,
  ].fold(0, (double sum, double value) => sum + value);
  return gap(otherSide) < gap(facingSame) ? otherSide : facingSame;
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: const SizedBox.square(dimension: 14),
      ),
      const SizedBox(width: 8),
      Text(
        label,
        // The key shares a drawing of a fixed height with the two bodies.
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
        style: Theme.of(context).textTheme.titleLarge,
      ),
    ],
  );
}

class _ComparePainter extends CustomPainter {
  const _ComparePainter({
    required this.you,
    required this.guide,
    required this.exercise,
    required this.tones,
  });

  final List<Offset> you;
  final List<Offset> guide;
  final MotionExerciseDefinition exercise;
  final GuideFigureTones tones;

  @override
  void paint(Canvas canvas, Size size) {
    final Set<int> active = exercise.activeLandmarks;
    // Still legs are left out of the frame, so moving arms are drawn larger.
    final bool legsMove = active.contains(25);
    Rect bounds = Offset.zero & Size.zero;
    for (final List<Offset> pose in <List<Offset>>[you, guide]) {
      for (int i = 0; i < 33; i += 1) {
        if (i > 24 && !legsMove) continue;
        bounds = bounds.expandToInclude(pose[i] & Size.zero);
      }
    }
    // The outline of the body reaches past its landmarks.
    bounds = bounds.inflate(0.22);
    final double scale = math.min(
      size.width / bounds.width,
      size.height / bounds.height,
    );
    final Offset origin = size.center(Offset.zero) - bounds.center * scale;
    List<Offset> place(List<Offset> points) => <Offset>[
      for (final Offset point in points) origin + point * scale,
    ];
    final List<Offset> person = place(you);
    final List<Offset> target = place(guide);
    const Color clear = Color(0x00000000);
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    paintGuideFigure(
      canvas,
      target,
      body: clear,
      highlight: Color.lerp(Colors.white, tones.highlight, 0.62)!,
      active: active,
    );
    paintGuideFigure(
      canvas,
      person,
      body: tones.body,
      highlight: motionAttention,
      active: active,
      seated: exercise.posture == MotionExercisePosture.seated,
      stool: tones.stool,
    );
    for (final int joint in _arrowJoints) {
      if (!active.contains(joint)) continue;
      if ((you[joint] - guide[joint]).distance < _smallGap) continue;
      _arrow(canvas, person[joint], target[joint], scale);
    }
    canvas.restore();
  }

  static void _arrow(Canvas canvas, Offset from, Offset to, double unit) {
    final Offset axis = (to - from) / (to - from).distance;
    final Offset side = Offset(-axis.dy, axis.dx);
    final double head = unit * 0.13;
    final Offset start = from + axis * unit * 0.12;
    final Offset tip = to;
    final Path path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(tip.dx, tip.dy)
      ..moveTo(
        (tip - axis * head + side * head).dx,
        (tip - axis * head + side * head).dy,
      )
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(
        (tip - axis * head - side * head).dx,
        (tip - axis * head - side * head).dy,
      );
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(
        path,
        line
          ..strokeWidth = unit * 0.12
          ..color = Colors.white,
      )
      ..drawPath(
        path,
        line
          ..strokeWidth = unit * 0.06
          ..color = motionNight,
      );
  }

  @override
  bool shouldRepaint(_ComparePainter oldDelegate) =>
      !listEquals(oldDelegate.you, you) ||
      !listEquals(oldDelegate.guide, guide) ||
      oldDelegate.tones != tones;
}

/// Rebuilds [builder] when the person starts or ends a movement, and not with
/// every camera frame, which would repaint everything around it.
class MotionWhileStill extends StatefulWidget {
  const MotionWhileStill({
    super.key,
    required this.gauge,
    required this.builder,
  });

  final ValueListenable<MotionGauge> gauge;
  final Widget Function(BuildContext context, {required bool isStill}) builder;

  @override
  State<MotionWhileStill> createState() => _MotionWhileStillState();
}

class _MotionWhileStillState extends State<MotionWhileStill> {
  late bool _isStill = _read();

  bool _read() => widget.gauge.value.progress < 0.25;

  void _onGauge() {
    if (_read() != _isStill) setState(() => _isStill = !_isStill);
  }

  @override
  void initState() {
    super.initState();
    widget.gauge.addListener(_onGauge);
  }

  @override
  void didUpdateWidget(MotionWhileStill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.gauge == widget.gauge) return;
    oldWidget.gauge.removeListener(_onGauge);
    widget.gauge.addListener(_onGauge);
    _isStill = _read();
  }

  @override
  void dispose() {
    widget.gauge.removeListener(_onGauge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, isStill: _isStill);
}

/// The comparison over a picture, while a correction is explained.
class MotionCorrectionCard extends StatelessWidget {
  const MotionCorrectionCard({
    super.key,
    required this.you,
    required this.guide,
    required this.exercise,
  });

  final List<Offset>? you;
  final List<Offset>? guide;
  final MotionExerciseDefinition exercise;

  /// A static function, because the switcher rebuilds its transitions when it
  /// gets a new one.
  static Widget _rise(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.12),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.disableAnimationsOf(context);
    final List<Offset>? you = this.you;
    final List<Offset>? guide = this.guide;
    // The words of the cue are already spoken and announced.
    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedSwitcher(
          duration: Duration(milliseconds: still ? 0 : 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: _rise,
          child: you == null || guide == null
              ? const SizedBox.expand()
              : Align(
                  alignment: Alignment.bottomCenter,
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints box) =>
                        SizedBox(
                          width: math.min(box.maxWidth, 520),
                          height: math.min(box.maxHeight * 0.62, 340),
                          child: Theme(
                            // The card is white in either theme, so it stands
                            // out from the camera picture.
                            data: AppTheme.lightTheme(),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(30),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: motionNight.withValues(alpha: 0.4),
                                    blurRadius: 28,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  14,
                                  14,
                                  16,
                                ),
                                child: MotionPoseCompare(
                                  you: you,
                                  guide: guide,
                                  exercise: exercise,
                                ),
                              ),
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
