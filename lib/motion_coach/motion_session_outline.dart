import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';

/// The outline of a sitting or standing body over the camera.
///
/// It shows where to be, and which parts of the body [exercise] needs in the
/// picture. The other parts are fainter. The outline is traced once per size,
/// so the camera under it costs nothing extra.
class MotionBodyOutline extends StatelessWidget {
  const MotionBodyOutline({super.key, required this.exercise});

  final MotionExerciseDefinition exercise;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _OutlinePainter(exercise),
        ),
      ),
    ),
  );
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter(this.exercise);

  final MotionExerciseDefinition exercise;

  @override
  void paint(Canvas canvas, Size size) {
    final bool sits = exercise.equipment == MotionEquipment.chair;
    final List<String> needed = exercise.engineSpec.requiredLandmarks;
    bool needs(List<String> parts) => needed.any(
      (String name) => parts.any((String part) => name.endsWith(part)),
    );
    final double height = math.min(size.height * 0.8, size.width * 1.5);
    final double scale = height / 1000;
    canvas
      ..save()
      // Toward the lower edge, where the notes at the top do not cover the head.
      ..translate(size.width / 2, (size.height - height) * 0.75)
      ..scale(scale);
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void draw(Path path, {required bool isNeeded}) {
      final double width = (isNeeded ? 6 : 3) / scale;
      canvas
        ..drawPath(
          path,
          line
            ..strokeWidth = width + 6 / scale
            ..color = motionNight.withValues(alpha: 0.45),
        )
        ..drawPath(
          path,
          line
            ..strokeWidth = width
            ..color = Colors.white.withValues(alpha: isNeeded ? 1 : 0.6),
        );
    }

    if (sits) draw(_chair, isNeeded: false);
    draw(
      _legs(sits ? _sitting[1] : _standing[1]),
      isNeeded: needs(const <String>['knee', 'ankle', 'foot_index']),
    );
    draw(
      _upperBody(sits),
      isNeeded: needs(const <String>['shoulder', 'elbow', 'wrist', 'hip']),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter oldDelegate) =>
      oldDelegate.exercise.exerciseId != exercise.exerciseId;
}

/// The seat, its front legs, and the sides of its back. A sitting body looks
/// much like a standing one from the front, and the chair tells them apart.
final Path _chair = Path()
  ..addRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTRB(-215, 636, 215, 690),
      const Radius.circular(22),
    ),
  )
  ..moveTo(-190, 690)
  ..lineTo(-200, 985)
  ..moveTo(190, 690)
  ..lineTo(200, 985)
  ..moveTo(-215, 660)
  ..lineTo(-215, 330)
  ..moveTo(215, 660)
  ..lineTo(215, 330);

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

Path _legs(List<_Joint> leg) => _limb(Path(), leg);

Path _upperBody(bool sits) {
  final List<_Joint> arm = (sits ? _sitting : _standing)[0];
  final (double shoulderX, double shoulderY, _) = arm[0];
  final (double hipX, double hipY, double hipRadius) = (sits
      ? _sitting
      : _standing)[1][0];
  Path body = Path()
    ..addPolygon(<Offset>[
      Offset(-shoulderX, shoulderY - 50),
      Offset(shoulderX, shoulderY - 50),
      Offset(hipX + hipRadius * 0.9, hipY),
      Offset(-hipX - hipRadius * 0.9, hipY),
    ], true);
  body = _limb(body, arm);
  final double head = sits ? 92 : 75;
  for (final Path part in <Path>[
    _taper(Offset(0, head), Offset(0, shoulderY), head * 0.58, head * 0.66),
    Path()..addOval(
      Rect.fromCenter(
        center: Offset(0, head * 1.18),
        width: head * 1.9,
        height: head * 2.36,
      ),
    ),
  ]) {
    body = Path.combine(PathOperation.union, body, part);
  }
  return body;
}

/// [body] with a limb on both sides.
Path _limb(Path body, List<_Joint> joints) {
  Path whole = body;
  for (int index = 1; index < joints.length; index += 1) {
    final (double x1, double y1, double r1) = joints[index - 1];
    final (double x2, double y2, double r2) = joints[index];
    for (final double side in const <double>[1, -1]) {
      whole = Path.combine(
        PathOperation.union,
        whole,
        _taper(Offset(side * x1, y1), Offset(side * x2, y2), r1, r2),
      );
    }
  }
  return whole;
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
