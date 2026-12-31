import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion_coach_layout.dart' show motionFollow;

/// Draws tracked joints over a picture of a person.
///
/// The same marks appear on the demonstration clips, the live camera, and a
/// played recording, so a person learns to read them once. [joints] is keyed
/// by MediaPipe landmark index, in canvas coordinates. A missing joint
/// leaves out the lines that need it.
void paintTrackedBody(
  Canvas canvas,
  Map<int, Offset> joints, {
  required double unit,
  Set<int> emphasized = const <int>{},
}) {
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = unit * 0.05;
  for (final (int a, int b) in trackedBones) {
    final Offset? from = joints[a];
    final Offset? to = joints[b];
    if (from == null || to == null) continue;
    final bool strong = emphasized.contains(a) && emphasized.contains(b);
    canvas
      ..drawLine(
        from,
        to,
        line
          ..color = Colors.black.withValues(alpha: 0.22)
          ..strokeWidth = unit * 0.085,
      )
      ..drawLine(
        from,
        to,
        line
          ..color = strong ? motionFollow : Colors.white.withValues(alpha: 0.9)
          ..strokeWidth = unit * (strong ? 0.062 : 0.045),
      );
  }
  for (final int joint in trackedJoints) {
    final Offset? at = joints[joint];
    if (at == null) continue;
    final bool strong = emphasized.contains(joint);
    canvas
      ..drawCircle(
        at,
        unit * (strong ? 0.098 : 0.072),
        Paint()..color = Colors.black.withValues(alpha: 0.22),
      )
      ..drawCircle(
        at,
        unit * (strong ? 0.082 : 0.056),
        Paint()..color = strong ? motionFollow : Colors.white,
      );
    if (strong) {
      canvas.drawCircle(at, unit * 0.036, Paint()..color = Colors.white);
    }
  }
}

const List<(int, int)> trackedBones = <(int, int)>[
  (11, 12),
  (23, 24),
  (11, 23),
  (12, 24),
  (11, 13),
  (13, 15),
  (12, 14),
  (14, 16),
  (23, 25),
  (25, 27),
  (24, 26),
  (26, 28),
];

const List<int> trackedJoints = <int>[
  11,
  12,
  13,
  14,
  15,
  16,
  23,
  24,
  25,
  26,
  27,
  28,
];

/// Draws a complete figure from 33 landmarks, for an exercise with no clip.
///
/// The body is quiet and the [active] limbs are bright, so the picture shows
/// what moves. A [seated] figure gets a stool, because a front view of
/// sitting otherwise looks like standing on short legs.
void paintGuideFigure(
  Canvas canvas,
  List<Offset> pose, {
  required Color body,
  required Color highlight,
  Set<int> active = const <int>{},
  bool seated = false,
  Color? stool,
}) {
  final leftShoulder = pose[11];
  final rightShoulder = pose[12];
  final leftHip = pose[23];
  final rightHip = pose[24];
  final neck = Offset.lerp(leftShoulder, rightShoulder, 0.5)!;
  final pelvis = Offset.lerp(leftHip, rightHip, 0.5)!;
  // A turned body has narrow shoulders on screen, so limb width comes from
  // the larger of shoulder width and torso length.
  final unit = math.max(
    (leftShoulder - rightShoulder).distance,
    (neck - pelvis).distance * 0.66,
  );
  final quiet = Paint()..color = body;
  final bright = Paint()..color = highlight;

  void limb(int from, int to, double start, double end) {
    final paint = active.contains(from) && active.contains(to) ? bright : quiet;
    _taper(canvas, pose[from], pose[to], unit * start, unit * end, paint);
  }

  if (seated && stool != null) {
    final floor = math.max(pose[27].dy, pose[28].dy) + unit * 0.10;
    final top = math.max(leftHip.dy, rightHip.dy) + unit * 0.10;
    if (floor > top) {
      final width = math.max((leftHip - rightHip).distance, unit * 0.5);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(
            pelvis.dx - width * 0.92,
            top,
            pelvis.dx + width * 0.92,
            floor,
          ),
          topLeft: Radius.circular(unit * 0.14),
          topRight: Radius.circular(unit * 0.14),
          bottomLeft: Radius.circular(unit * 0.05),
          bottomRight: Radius.circular(unit * 0.05),
        ),
        Paint()..color = stool,
      );
    }
  }

  // The torso narrows to the waist and its outline is rounded by a stroke.
  // A trunk exercise lights it up.
  final trunkMoves = active.contains(11) && active.contains(23);
  final waistLeft = Offset.lerp(leftShoulder, leftHip, 0.6)!;
  final waistRight = Offset.lerp(rightShoulder, rightHip, 0.6)!;
  final center = Offset.lerp(waistLeft, waistRight, 0.5)!;
  final innerLeft = Offset.lerp(waistLeft, center, 0.42)!;
  final innerRight = Offset.lerp(waistRight, center, 0.42)!;
  final torso = Path()
    ..moveTo(leftShoulder.dx, leftShoulder.dy)
    ..lineTo(rightShoulder.dx, rightShoulder.dy)
    ..quadraticBezierTo(innerRight.dx, innerRight.dy, rightHip.dx, rightHip.dy)
    ..lineTo(leftHip.dx, leftHip.dy)
    ..quadraticBezierTo(
      innerLeft.dx,
      innerLeft.dy,
      leftShoulder.dx,
      leftShoulder.dy,
    )
    ..close();
  final trunk = trunkMoves ? bright : quiet;
  canvas
    ..drawPath(torso, trunk)
    ..drawPath(
      torso,
      Paint()
        ..color = trunk.color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = unit * 0.24,
    );

  final up = pose[0] - neck;
  final head = neck + up * 1.06;
  _taper(canvas, neck, head, unit * 0.10, unit * 0.10, trunk);
  canvas
    ..save()
    ..translate(head.dx, head.dy)
    ..rotate(up.direction + math.pi / 2)
    ..drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: unit * 0.44,
        height: unit * 0.54,
      ),
      trunk,
    )
    ..restore();

  for (final (hip, knee, ankle, toe) in const [
    (23, 25, 27, 31),
    (24, 26, 28, 32),
  ]) {
    limb(hip, knee, 0.165, 0.125);
    limb(knee, ankle, 0.122, 0.080);
    limb(ankle, toe, 0.080, 0.064);
  }
  for (final (shoulder, elbow, wrist) in const [(11, 13, 15), (12, 14, 16)]) {
    limb(shoulder, elbow, 0.122, 0.092);
    limb(elbow, wrist, 0.090, 0.066);
    canvas.drawCircle(
      pose[wrist],
      unit * 0.088,
      active.contains(wrist) ? bright : quiet,
    );
  }
}

/// A limb that is wider at one end: the outline around two circles.
void _taper(
  Canvas canvas,
  Offset from,
  Offset to,
  double fromRadius,
  double toRadius,
  Paint paint,
) {
  final axis = to - from;
  final length = axis.distance;
  canvas
    ..drawCircle(from, fromRadius, paint)
    ..drawCircle(to, toRadius, paint);
  if (length < 0.5) return;
  final normal = Offset(-axis.dy, axis.dx) / length;
  canvas.drawPath(
    Path()..addPolygon(<Offset>[
      from + normal * fromRadius,
      to + normal * toRadius,
      to - normal * toRadius,
      from - normal * fromRadius,
    ], true),
    paint,
  );
}
