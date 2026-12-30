import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';

/// The outline of a sitting or standing body over the camera.
///
/// It shows where to be and how much of the body has to fit. The outline is
/// traced once per size, so the camera under it costs nothing extra.
class MotionBodyOutline extends StatelessWidget {
  const MotionBodyOutline({super.key, required this.posture});

  final MotionExercisePosture posture;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _OutlinePainter(posture),
        ),
      ),
    ),
  );
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter(this.posture);

  final MotionExercisePosture posture;

  @override
  void paint(Canvas canvas, Size size) {
    final Path outline = motionBodyPath(posture, size);
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(
        outline,
        line
          ..strokeWidth = 12
          ..color = motionNight.withValues(alpha: 0.45),
      )
      ..drawPath(
        outline,
        line
          ..strokeWidth = 6
          ..color = Colors.white,
      );
  }

  @override
  bool shouldRepaint(_OutlinePainter oldDelegate) =>
      oldDelegate.posture != posture;
}

/// The body of [MotionBodyOutline] in a picture of [size], [zoom] times as
/// large as someone who stands in the right place.
Path motionBodyPath(
  MotionExercisePosture posture,
  Size size, {
  double zoom = 1,
}) {
  final double height = math.min(size.height * 0.76, size.width * 1.5) * zoom;
  return _body(posture).transform(
    (Matrix4.identity()
          ..translateByDouble(size.width / 2, (size.height - height) / 2, 0, 1)
          ..scaleByDouble(height / 1000, height / 1000, 1, 1))
        .storage,
  );
}

/// A joint of the right half of the body: x from the middle, y from the top
/// of the head, and the thickness of the body there. The body is 1000 high,
/// because path operations lose precision on small shapes.
typedef _Joint = (double x, double y, double radius);

const List<List<_Joint>> _standing = <List<_Joint>>[
  // Shoulder, elbow, wrist.
  <_Joint>[(125, 235, 50), (185, 390, 40), (195, 530, 36)],
  // Hip, knee, ankle, toes.
  <_Joint>[(70, 520, 74), (88, 740, 56), (92, 930, 42), (120, 960, 36)],
];

const List<List<_Joint>> _sitting = <List<_Joint>>[
  <_Joint>[(150, 305, 58), (196, 470, 46), (160, 610, 42)],
  // The thigh points at the camera, so the knee is just below the hip.
  <_Joint>[(92, 600, 88), (124, 690, 72), (122, 920, 46), (150, 952, 40)],
];

Path _body(MotionExercisePosture posture) {
  final bool sitting = posture == MotionExercisePosture.seated;
  final List<List<_Joint>> limbs = sitting ? _sitting : _standing;
  final (double shoulderX, double shoulderY, _) = limbs[0][0];
  final (double hipX, double hipY, double hipRadius) = limbs[1][0];
  Path body = Path()
    ..addPolygon(<Offset>[
      Offset(-shoulderX, shoulderY - 50),
      Offset(shoulderX, shoulderY - 50),
      Offset(hipX + hipRadius * 0.9, hipY),
      Offset(-hipX - hipRadius * 0.9, hipY),
    ], true);
  void add(Path part) => body = Path.combine(PathOperation.union, body, part);
  for (final List<_Joint> limb in limbs) {
    for (int index = 1; index < limb.length; index += 1) {
      final (double x1, double y1, double r1) = limb[index - 1];
      final (double x2, double y2, double r2) = limb[index];
      add(_taper(Offset(x1, y1), Offset(x2, y2), r1, r2));
      add(_taper(Offset(-x1, y1), Offset(-x2, y2), r1, r2));
    }
  }
  final double head = sitting ? 92 : 75;
  add(_taper(Offset(0, head), Offset(0, shoulderY), head * 0.58, head * 0.66));
  add(
    Path()..addOval(
      Rect.fromCenter(
        center: Offset(0, head * 1.18),
        width: head * 1.9,
        height: head * 2.36,
      ),
    ),
  );
  return body;
}

/// A limb that is wider at one end: the outline around two circles.
Path _taper(Offset from, Offset to, double fromRadius, double toRadius) {
  final Path ends = Path.combine(
    PathOperation.union,
    Path()..addOval(Rect.fromCircle(center: from, radius: fromRadius)),
    Path()..addOval(Rect.fromCircle(center: to, radius: toRadius)),
  );
  final Offset axis = to - from;
  final Offset normal = Offset(-axis.dy, axis.dx) / axis.distance;
  return Path.combine(
    PathOperation.union,
    ends,
    Path()..addPolygon(<Offset>[
      from + normal * fromRadius,
      to + normal * toRadius,
      to - normal * toRadius,
      from - normal * fromRadius,
    ], true),
  );
}
