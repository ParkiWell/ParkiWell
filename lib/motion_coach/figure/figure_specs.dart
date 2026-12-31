/// What each demonstration shows: the poses, what moves, what stays still, and
/// from where it is seen.
library;

import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart' show Vector3;

import 'figure_body.dart';

/// Parts of the body that a demonstration can highlight.
enum FigurePart { trunk, arms, thigh, shin, foot }

/// The chair, which never moves.
enum FigureProp {
  /// The person sits on it.
  seat,

  /// It stands beside the person, who holds its back with the left hand.
  beside,

  /// It stands in front of the person, who holds its back with both hands.
  inFront,
}

/// A second, enlarged view in a circle beside the body.
enum FigureInset {
  none,

  /// The feet from the side, on a drawn floor.
  feet,

  /// The whole body from above, where a turn is easy to see.
  above,
}

/// Where the arrow runs, from the start of the movement to its peak.
class FigureArrow {
  /// Follows [point] through the movement, for the side that does the work.
  const FigureArrow.along(
    Vector3 Function(FigureBody body, FigureSide side) this.point, {
    this.from = 0.1,
    this.to = 0.95,
    this.onBothSides = false,
  }) : start = null,
       end = null;

  /// A straight arrow beside the body.
  const FigureArrow.straight(Vector3 this.start, Vector3 this.end)
    : point = null,
      from = 0,
      to = 1,
      onBothSides = false;

  final Vector3 Function(FigureBody body, FigureSide side)? point;
  final Vector3? start, end;
  final double from, to;

  /// Draws a second arrow for the other side of the body.
  final bool onBothSides;
}

/// One demonstration.
class FigureSpec {
  FigureSpec({
    required this.base,
    this.start = const FigurePose(),
    required this.peak,
    this.via,
    required this.moving,
    required this.yaw,
    this.pitch = 8,
    this.prop = FigureProp.seat,
    required this.arrow,
    this.alternates = false,
    this.inset = FigureInset.none,
    this.pictureAt = 1,
  });

  final FigureBase base;
  final FigurePose start, peak;

  /// A pose on the way to [peak], for a movement that is not one arc.
  final FigurePose? via;

  /// The parts that move. In a movement of one side they belong to that side.
  final Set<FigurePart> moving;

  /// Where the viewer stands: 0 is in front, -90 is at the person's right, and
  /// 180 is behind.
  final double yaw, pitch;

  /// Whether the viewer sees the back, and with it the left side on the left.
  bool get isSeenFromBehind => math.cos(yaw * math.pi / 180) < 0;
  final FigureProp prop;
  final FigureArrow arrow;

  /// The right side moves first, then the left side.
  final bool alternates;
  final FigureInset inset;

  /// The moment that a small still picture shows, from 0 to 1.
  final double pictureAt;

  /// How much of the movement leads to [via].
  static const double _viaShare = 0.36;

  /// Whether one leg or one arm works at a time.
  late final bool isOneSided =
      peak.rightLeg is Lifted ||
      (start.leftArm == peak.leftArm && start.rightArm != peak.rightArm);

  late final List<FigurePose?> _otherSide = <FigurePose?>[
    start.otherSide,
    via?.otherSide,
    peak.otherSide,
  ];

  /// The body at [amount], from 0 at the start to 1 at the peak.
  FigureBody bodyAt(double amount, {bool otherSide = false}) {
    final FigurePose first = otherSide ? _otherSide[0]! : start;
    final FigurePose last = otherSide ? _otherSide[2]! : peak;
    final FigurePose? middle = otherSide ? _otherSide[1] : via;
    if (middle == null) return bodyBetween(first, last, amount, base);
    return amount < _viaShare
        ? bodyBetween(first, middle, amount / _viaShare, base)
        : bodyBetween(
            middle,
            last,
            (amount - _viaShare) / (1 - _viaShare),
            base,
          );
  }
}

/// A point on the line from [pivot] through [point], [gap] meters past it.
Vector3 _beyond(Vector3 pivot, Vector3 point, double gap) {
  final Vector3 ray = point - pivot;
  return pivot + ray * (1 + gap / ray.length);
}

/// The hand on the back of a chair at the person's left side.
const ArmPose _onChair = Resting(0.4, 0.985, 0.16, elbow: Aim(70, 160));
const FigurePose _besideChair = FigurePose(leftArm: _onChair);

/// Both hands on the back of a chair in front of the person.
const ArmPose _onChairAhead = Resting(0.185, 0.985, 0.36, elbow: Aim(50, 90));
const FigurePose _behindChair = FigurePose(
  leftArm: _onChairAhead,
  rightArm: _onChairAhead,
);

const FigurePose _handsOnThighs = FigurePose(
  leftArm: Resting.onThigh,
  rightArm: Resting.onThigh,
);

/// The hands beside the hips on the edge of the seat, ready to push.
const ArmPose _onSeat = Resting(0.225, 0.505, 0.05, elbow: Aim(70, 165));

/// Forearms that lie on each other in front of the chest.
const ArmPose _foldedOver = Resting(
  -0.1,
  -0.17,
  0.185,
  elbow: Aim(35, 40),
  onChest: true,
);
const ArmPose _foldedUnder = Resting(
  -0.1,
  -0.2,
  0.15,
  elbow: Aim(35, 40),
  onChest: true,
);

final Map<String, FigureSpec> figureSpecs = <String, FigureSpec>{
  'seated_bilateral_lateral_arm_raise': FigureSpec(
    base: FigureBase.seat,
    peak: const FigurePose(
      leftArm: Aimed(Aim(90, 88), Aim(92, 84)),
      rightArm: Aimed(Aim(90, 88), Aim(92, 84)),
    ),
    moving: const <FigurePart>{FigurePart.arms},
    yaw: -16,
    pitch: 14,
    arrow: FigureArrow.along(
      (_, FigureSide side) => _beyond(side.shoulder, side.hand, 0.12),
      onBothSides: true,
    ),
  ),
  'seated_bilateral_forward_reach': FigureSpec(
    base: FigureBase.seat,
    peak: const FigurePose(
      leftArm: Aimed(Aim(88, 3), Aim(90, 0)),
      rightArm: Aimed(Aim(88, 3), Aim(90, 0)),
    ),
    moving: const <FigurePart>{FigurePart.arms},
    yaw: -66,
    arrow: FigureArrow.along(
      (FigureBody body, _) => _beyond(body.left.shoulder, body.left.hand, 0.14),
      from: 0.42,
    ),
  ),
  'seated_bilateral_elbow_flexion': FigureSpec(
    base: FigureBase.seat,
    start: const FigurePose(
      leftArm: Aimed(Aim(4, 60), Aim(8, 10)),
      rightArm: Aimed(Aim(4, 60), Aim(8, 10)),
    ),
    peak: const FigurePose(
      leftArm: Aimed(Aim(5, 40), Aim(122, 6)),
      rightArm: Aimed(Aim(5, 40), Aim(122, 6)),
    ),
    moving: const <FigurePart>{FigurePart.arms},
    yaw: -62,
    arrow: FigureArrow.along(
      (FigureBody body, _) => _beyond(body.left.elbow, body.left.hand, 0.13),
      from: 0.45,
    ),
  ),
  'seated_chest_press': FigureSpec(
    base: FigureBase.seat,
    start: const FigurePose(
      leftArm: Aimed(Aim(38, 150), Aim(94, -6)),
      rightArm: Aimed(Aim(38, 150), Aim(94, -6)),
    ),
    peak: const FigurePose(
      leftArm: Aimed(Aim(85, 6), Aim(90, -4)),
      rightArm: Aimed(Aim(85, 6), Aim(90, -4)),
    ),
    moving: const <FigurePart>{FigurePart.arms},
    yaw: -62,
    pitch: 12,
    arrow: const FigureArrow.straight(
      Vector3(0, 0.7, 0.36),
      Vector3(0, 0.7, 0.74),
    ),
  ),
  'seated_lateral_trunk_lean': FigureSpec(
    base: FigureBase.seat,
    peak: const FigurePose(lean: -21),
    moving: const <FigurePart>{FigurePart.trunk},
    yaw: -14,
    pitch: 14,
    arrow: FigureArrow.along(
      (FigureBody body, _) => _beyond(body.pelvis, body.head, 0.2),
      from: 0.05,
      to: 1.4,
    ),
    alternates: true,
  ),
  'seated_upper_body_turn': FigureSpec(
    base: FigureBase.seat,
    start: const FigurePose(leftArm: _foldedUnder, rightArm: _foldedOver),
    peak: const FigurePose(
      turn: -40,
      leftArm: _foldedUnder,
      rightArm: _foldedOver,
    ),
    moving: const <FigurePart>{FigurePart.trunk, FigurePart.arms},
    yaw: -16,
    pitch: 16,
    arrow: FigureArrow.along(
      (FigureBody body, _) =>
          body.chest + body.face * 0.46 + const Vector3(0, -0.1, 0),
      from: 0,
      to: 1,
    ),
    alternates: true,
    inset: FigureInset.above,
  ),
  'seated_alternating_march': FigureSpec(
    base: FigureBase.seat,
    peak: const FigurePose(rightLeg: Lifted(thigh: 106, shin: 2, foot: -4)),
    moving: const <FigurePart>{
      FigurePart.thigh,
      FigurePart.shin,
      FigurePart.foot,
    },
    yaw: -46,
    pitch: 10,
    arrow: const FigureArrow.straight(
      Vector3(0, 0.44, 0.84),
      Vector3(0, 0.88, 0.84),
    ),
    alternates: true,
  ),
  'seated_knee_extension': FigureSpec(
    base: FigureBase.seat,
    peak: const FigurePose(rightLeg: Lifted(thigh: 84, shin: 80, foot: 74)),
    moving: const <FigurePart>{FigurePart.shin, FigurePart.foot},
    yaw: -66,
    arrow: FigureArrow.along(
      (_, FigureSide side) => _beyond(side.knee, side.toe, 0.14),
      from: 0.1,
    ),
    alternates: true,
  ),
  'seated_heel_raise': FigureSpec(
    base: FigureBase.seat,
    start: _handsOnThighs,
    peak: const FigurePose(
      leftArm: Resting.onThigh,
      rightArm: Resting.onThigh,
      leftLeg: Planted(-32),
      rightLeg: Planted(-32),
    ),
    moving: const <FigurePart>{FigurePart.foot},
    yaw: -74,
    arrow: FigureArrow.along(
      (_, FigureSide side) => side.heel + const Vector3(0, 0.01, -0.075),
      from: 0,
      to: 1.2,
    ),
    inset: FigureInset.feet,
  ),
  'seated_toe_lift': FigureSpec(
    base: FigureBase.seat,
    start: _handsOnThighs,
    peak: const FigurePose(
      leftArm: Resting.onThigh,
      rightArm: Resting.onThigh,
      leftLeg: Planted(22),
      rightLeg: Planted(22),
    ),
    moving: const <FigurePart>{FigurePart.foot},
    yaw: -74,
    arrow: FigureArrow.along(
      (_, FigureSide side) => side.toe + const Vector3(0, 0.01, 0.08),
      from: 0,
      to: 1.2,
    ),
    inset: FigureInset.feet,
  ),
  'sit_to_stand': FigureSpec(
    base: FigureBase.seat,
    start: const FigurePose(leftArm: _onSeat, rightArm: _onSeat),
    via: const FigurePose(
      bend: 36,
      shift: 0.05,
      rise: 0.02,
      leftArm: _onSeat,
      rightArm: _onSeat,
    ),
    peak: const FigurePose(rise: 0.334, shift: 0.41),
    moving: const <FigurePart>{
      FigurePart.trunk,
      FigurePart.thigh,
      FigurePart.shin,
    },
    yaw: -66,
    arrow: const FigureArrow.straight(
      Vector3(0, 0.75, 0.86),
      Vector3(0, 1.3, 0.86),
    ),
    pictureAt: 0.36,
  ),
  'standing_hip_flexion': FigureSpec(
    base: FigureBase.feet,
    start: _besideChair,
    peak: const FigurePose(
      leftArm: _onChair,
      rightLeg: Lifted(thigh: 84, shin: 0, foot: -8),
    ),
    moving: const <FigurePart>{
      FigurePart.thigh,
      FigurePart.shin,
      FigurePart.foot,
    },
    yaw: -66,
    prop: FigureProp.beside,
    arrow: const FigureArrow.straight(
      Vector3(0, 0.5, 0.76),
      Vector3(0, 0.98, 0.76),
    ),
    alternates: true,
  ),
  'standing_knee_flexion': FigureSpec(
    base: FigureBase.feet,
    start: _besideChair,
    peak: const FigurePose(
      leftArm: _onChair,
      rightLeg: Lifted(thigh: 5, shin: -64, foot: -62),
    ),
    moving: const <FigurePart>{FigurePart.shin, FigurePart.foot},
    yaw: -74,
    prop: FigureProp.beside,
    arrow: FigureArrow.along(
      (_, FigureSide side) => _beyond(side.knee, side.ankle, 0.25),
      from: 0.4,
    ),
    alternates: true,
  ),
  'standing_side_leg_raise': FigureSpec(
    base: FigureBase.feet,
    start: _behindChair,
    peak: const FigurePose(
      leftArm: _onChairAhead,
      rightArm: _onChairAhead,
      rightLeg: Lifted(thigh: 0, shin: 0, out: 23),
    ),
    moving: const <FigurePart>{
      FigurePart.thigh,
      FigurePart.shin,
      FigurePart.foot,
    },
    yaw: 176,
    pitch: 12,
    prop: FigureProp.inFront,
    arrow: FigureArrow.along(
      (_, FigureSide side) => _beyond(side.hip, side.ankle, 0.16),
      from: 0.25,
    ),
    alternates: true,
  ),
  'standing_heel_raise': FigureSpec(
    base: FigureBase.feet,
    start: _behindChair,
    peak: const FigurePose(
      rise: 0.05,
      shift: 0.062,
      leftArm: _onChairAhead,
      rightArm: _onChairAhead,
      leftLeg: Planted(-34),
      rightLeg: Planted(-34),
    ),
    moving: const <FigurePart>{FigurePart.foot},
    yaw: -74,
    prop: FigureProp.inFront,
    arrow: FigureArrow.along(
      (_, FigureSide side) => side.heel + const Vector3(0, 0.01, -0.075),
      from: 0,
      to: 1.2,
    ),
    inset: FigureInset.feet,
  ),
  'standing_back_leg_reach': FigureSpec(
    base: FigureBase.feet,
    start: _besideChair,
    peak: const FigurePose(
      leftArm: _onChair,
      rightLeg: Lifted(thigh: -20, shin: -30, foot: -34),
    ),
    moving: const <FigurePart>{
      FigurePart.thigh,
      FigurePart.shin,
      FigurePart.foot,
    },
    yaw: -74,
    prop: FigureProp.beside,
    arrow: FigureArrow.along(
      (_, FigureSide side) => side.heel + const Vector3(0, 0, -0.1),
      from: 0.55,
      to: 1.45,
    ),
    alternates: true,
  ),
  'supported_shallow_knee_bend': FigureSpec(
    base: FigureBase.feet,
    start: _besideChair,
    peak: const FigurePose(
      rise: -0.075,
      shift: -0.075,
      bend: 12,
      leftArm: _onChair,
    ),
    moving: const <FigurePart>{FigurePart.thigh, FigurePart.shin},
    yaw: -70,
    prop: FigureProp.beside,
    arrow: const FigureArrow.straight(
      Vector3(0, 1.08, -0.42),
      Vector3(0, 0.76, -0.42),
    ),
  ),
};

/// One raised hand, the sign that starts an exercise.
FigureSpec handSignSpec({required bool isSeated}) =>
    isSeated ? _seatedHandSign : _standingHandSign;

const Aimed _raisedHand = Aimed(Aim(86, 72), Aim(170, 30));

final FigureSpec _seatedHandSign = FigureSpec(
  base: FigureBase.seat,
  peak: const FigurePose(rightArm: _raisedHand),
  moving: const <FigurePart>{FigurePart.arms},
  yaw: -12,
  pitch: 12,
  arrow: const FigureArrow.straight(
    Vector3(-0.62, 0.75, 0),
    Vector3(-0.62, 1.12, 0),
  ),
);

final FigureSpec _standingHandSign = FigureSpec(
  base: FigureBase.feet,
  start: _besideChair,
  peak: const FigurePose(leftArm: _onChair, rightArm: _raisedHand),
  moving: const <FigurePart>{FigurePart.arms},
  yaw: -12,
  pitch: 10,
  prop: FigureProp.beside,
  arrow: const FigureArrow.straight(
    Vector3(-0.62, 1.05, 0),
    Vector3(-0.62, 1.42, 0),
  ),
);
