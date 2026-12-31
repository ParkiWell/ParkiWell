/// A body that is posed with joint angles, for the pictures of an exercise.
///
/// Bones keep their length, a planted foot and a resting hand stay where they
/// are, and the chair does not depend on the body. The figure faces +z, its
/// left side is +x, up is +y, and the floor is at y = 0. Lengths are in meters,
/// and angles are in degrees.
library;

import 'dart:math' as math;

import 'package:motion_engine/motion_engine.dart' show Vector3;

double _radians(double degrees) => degrees * math.pi / 180;

extension FigureVector on Vector3 {
  Vector3 operator *(double k) => Vector3(x * k, y * k, z * k);
  double dot(Vector3 o) => x * o.x + y * o.y + z * o.z;
  double get length => math.sqrt(dot(this));
  Vector3 get unit => this / length;

  Vector3 aboutX(double degrees) {
    final double c = math.cos(_radians(degrees));
    final double s = math.sin(_radians(degrees));
    return Vector3(x, y * c - z * s, y * s + z * c);
  }

  Vector3 aboutY(double degrees) {
    final double c = math.cos(_radians(degrees));
    final double s = math.sin(_radians(degrees));
    return Vector3(x * c + z * s, y, -x * s + z * c);
  }

  Vector3 aboutZ(double degrees) {
    final double c = math.cos(_radians(degrees));
    final double s = math.sin(_radians(degrees));
    return Vector3(x * c - y * s, x * s + y * c, z);
  }
}

Vector3 mixPoints(Vector3 a, Vector3 b, double t) => a + (b - a) * t;

double _mix(double a, double b, double t) => a + (b - a) * t;

/// Turns the direction [a] into the direction [b] along the shorter arc.
Vector3 _turn(Vector3 a, Vector3 b, double t) {
  final double angle = math.acos(a.dot(b).clamp(-1.0, 1.0));
  if (angle < 1e-3) return b;
  final double s = math.sin(angle);
  return a * (math.sin((1 - t) * angle) / s) + b * (math.sin(t * angle) / s);
}

/// The direction of an arm segment. [lift] is 0 for hanging down, 90 for
/// level, and 180 for straight up. [side] is 0 for forward, 90 for out to the
/// side, 180 for backward, and negative for across the body.
class Aim {
  const Aim(this.lift, [this.side = 0]);

  final double lift, side;

  /// [outward] is 1 for the left arm and -1 for the right one.
  Vector3 vector(int outward) {
    final double level = math.sin(_radians(lift));
    return Vector3(
      outward * level * math.sin(_radians(side)),
      -math.cos(_radians(lift)),
      level * math.cos(_radians(side)),
    );
  }
}

/// How one arm is held.
sealed class ArmPose {
  const ArmPose();
}

/// The directions of the upper arm and of the forearm.
class Aimed extends ArmPose {
  const Aimed(this.upper, this.fore);

  final Aim upper, fore;

  static const Aimed hanging = Aimed(Aim(8, 78), Aim(13, 28));
}

/// The hand stays at a place, and the elbow follows from it.
///
/// [x] points to the side of this arm. The place belongs to the room, or to the
/// chest when [onChest] is true, so that folded arms turn with the upper body.
class Resting extends ArmPose {
  const Resting(
    this.x,
    this.y,
    this.z, {
    this.elbow = const Aim(60, 120),
    this.onChest = false,
  });

  final double x, y, z;

  /// The direction in which the elbow points.
  final Aim elbow;
  final bool onChest;

  /// Hands on the thighs of someone who sits.
  static const Resting onThigh = Resting(0.105, 0.63, 0.235);
}

/// How one leg is held.
sealed class LegPose {
  const LegPose();
}

/// The foot stays on the floor. A negative [pitch] lifts the heel around the
/// ball of the foot, and a positive one lifts the toes around the heel. The knee
/// follows from the hip and the ankle.
class Planted extends LegPose {
  const Planted([this.pitch = 0]);

  final double pitch;
}

/// The foot is off the floor. [thigh] and [shin] are measured from straight
/// down, forward positive. [foot] is the pitch of the sole, and [out] swings the
/// leg to the side.
class Lifted extends LegPose {
  const Lifted({
    required this.thigh,
    required this.shin,
    this.foot = 0,
    this.out = 0,
  });

  final double thigh, shin, foot, out;
}

class FigurePose {
  const FigurePose({
    this.rise = 0,
    this.shift = 0,
    this.bend = 0,
    this.lean = 0,
    this.turn = 0,
    this.leftArm = Aimed.hanging,
    this.rightArm = Aimed.hanging,
    this.leftLeg = const Planted(),
    this.rightLeg = const Planted(),
  });

  /// The pelvis above and in front of where the exercise begins.
  final double rise, shift;

  /// The upper body: forward, to the left, and turned to the left.
  final double bend, lean, turn;
  final ArmPose leftArm, rightArm;
  final LegPose leftLeg, rightLeg;

  /// The same exercise to the other side. The arms stay as they are, so a hand
  /// on a chair or a folded arm does not jump between two repetitions.
  FigurePose get otherSide => FigurePose(
    rise: rise,
    shift: shift,
    bend: bend,
    lean: -lean,
    turn: -turn,
    leftArm: leftArm,
    rightArm: rightArm,
    leftLeg: rightLeg,
    rightLeg: leftLeg,
  );
}

/// The points of a posed body.
class FigureBody {
  const FigureBody({
    required this.pelvis,
    required this.waist,
    required this.chest,
    required this.head,
    required this.face,
    required this.crown,
    required this.left,
    required this.right,
  });

  final Vector3 pelvis, waist, chest, head;

  /// The directions from the head to the nose and to the top of the head.
  final Vector3 face, crown;
  final FigureSide left, right;

  Vector3 get nose => head + face * 0.108;

  FigureSide side(int outward) => outward > 0 ? left : right;
}

/// The joints of one side.
class FigureSide {
  const FigureSide({
    required this.shoulder,
    required this.elbow,
    required this.wrist,
    required this.hand,
    required this.hip,
    required this.knee,
    required this.ankle,
    required this.heel,
    required this.ball,
    required this.toe,
  });

  final Vector3 shoulder, elbow, wrist, hand;
  final Vector3 hip, knee, ankle, heel, ball, toe;
}

const double _lowerTrunk = 0.24;
const double _upperTrunk = 0.27;
const double _shoulderHalf = 0.175;
const double _hipHalf = 0.095;
const double _upperArm = 0.28;
const double _forearm = 0.245;
const double _hand = 0.075;
const double _thigh = 0.42;
const double _shin = 0.40;

// The foot in its own plane: forward and up from the point on the floor under
// the ankle.
const double _ankleHeight = 0.075;
const double _heelBack = -0.055;
const double _ballAhead = 0.115;
const double _toeAhead = 0.175;

/// Where the body is held.
enum FigureBase {
  /// The pelvis rests on the seat, and the feet are under the knees.
  seat(hip: 0.56, footAhead: 0.41),

  /// The feet carry the body.
  feet(hip: _thigh + _shin + _ankleHeight - 0.001, footAhead: 0);

  const FigureBase({required this.hip, required this.footAhead});

  final double hip, footAhead;
}

/// Turns a point of the sole around the ankle. A positive [pitch] lifts the
/// toes.
(double, double) _pitched(double z, double y, double pitch) {
  final double c = math.cos(_radians(pitch)), s = math.sin(_radians(pitch));
  return (z * c - y * s, z * s + y * c);
}

/// The directions of two bones that lead from [from] to [to] when the joint
/// between them points toward [pole].
(Vector3, Vector3) _bones(
  Vector3 from,
  Vector3 to,
  double first,
  double second,
  Vector3 pole,
) {
  final Vector3 way = to - from;
  final double reach = math.min(way.length, first + second - 1e-5);
  final Vector3 along = way.unit;
  final double before =
      (first * first + reach * reach - second * second) / (2 * reach);
  final double beside = math.sqrt(math.max(0, first * first - before * before));
  final Vector3 bend = (pole - along * pole.dot(along)).unit;
  final Vector3 joint = along * before + bend * beside;
  return (joint / first, (along * reach - joint) / second);
}

typedef _Leg = ({Vector3 thigh, Vector3 shin, double pitch, double out});

/// The body between [from] and [to]. Directions are blended, never positions,
/// so no bone changes its length.
FigureBody bodyBetween(
  FigurePose from,
  FigurePose to,
  double t,
  FigureBase base,
) {
  final FigurePose pose = FigurePose(
    rise: _mix(from.rise, to.rise, t),
    shift: _mix(from.shift, to.shift, t),
    bend: _mix(from.bend, to.bend, t),
    lean: _mix(from.lean, to.lean, t),
    turn: _mix(from.turn, to.turn, t),
  );
  final _Trunk trunk = _Trunk(pose, base);
  // A hand or a foot that rests at one place needs only the present trunk. The
  // others are blended between the two poses.
  late final _Trunk first = _Trunk(from, base);
  late final _Trunk last = _Trunk(to, base);

  FigureSide side(
    int outward,
    ArmPose armA,
    ArmPose armB,
    LegPose legA,
    LegPose legB,
  ) {
    final (Vector3 upper, Vector3 fore) = identical(armA, armB)
        ? trunk.arm(armA, outward)
        : () {
            final (Vector3, Vector3) a = first.arm(armA, outward);
            final (Vector3, Vector3) b = last.arm(armB, outward);
            return (_turn(a.$1, b.$1, t), _turn(a.$2, b.$2, t));
          }();
    final Vector3 shoulder = trunk.shoulder(outward);
    final Vector3 elbow = shoulder + upper * _upperArm;
    final Vector3 wrist = elbow + fore * _forearm;

    final bool isPlanted = legA is Planted && legB is Planted;
    final _Leg leg = legA is Planted && legB is Planted
        ? trunk.leg(Planted(_mix(legA.pitch, legB.pitch, t)), outward)
        : () {
            final _Leg a = first.leg(legA, outward);
            final _Leg b = last.leg(legB, outward);
            return (
              thigh: _turn(a.thigh, b.thigh, t),
              shin: _turn(a.shin, b.shin, t),
              pitch: _mix(a.pitch, b.pitch, t),
              out: _mix(a.out, b.out, t),
            );
          }();
    final Vector3 hip = trunk.hip(outward);
    final Vector3 knee = hip + leg.thigh * _thigh;
    final Vector3 ankle = knee + leg.shin * _shin;
    // A foot that leaves the floor drags its toes until there is room below.
    final double pitch = isPlanted
        ? leg.pitch
        : math.max(leg.pitch, _lowestPitch(ankle.y));
    Vector3 sole(double z) {
      final (double forward, double up) = _pitched(z, -_ankleHeight, pitch);
      return ankle + Vector3(0, up, forward).aboutZ(outward * leg.out);
    }

    final Vector3 ball = sole(_ballAhead);
    return FigureSide(
      shoulder: shoulder,
      elbow: elbow,
      wrist: wrist,
      hand: wrist + fore * _hand,
      hip: hip,
      knee: knee,
      ankle: ankle,
      heel: sole(_heelBack),
      ball: ball,
      // Toes stay flat on the floor under a lifted heel.
      toe: isPlanted && pitch < 0
          ? ball + const Vector3(0, 0, _toeAhead - _ballAhead)
          : sole(_toeAhead),
    );
  }

  return FigureBody(
    pelvis: trunk.pelvis,
    waist: trunk.waist,
    chest: trunk.chest,
    head: trunk.head,
    face: trunk.onHead(const Vector3(0, -0.06, 1).unit),
    crown: trunk.onHead(const Vector3(0, 1, 0)),
    left: side(1, from.leftArm, to.leftArm, from.leftLeg, to.leftLeg),
    right: side(-1, from.rightArm, to.rightArm, from.rightLeg, to.rightLeg),
  );
}

/// How far the toes of a lifted foot can point down with the ankle at
/// [height], in degrees and never above zero.
double _lowestPitch(double height) {
  final double reach = math.sqrt(
    _toeAhead * _toeAhead + _ankleHeight * _ankleHeight,
  );
  if (height >= reach) return -90;
  final double level = math.atan2(_ankleHeight, _toeAhead);
  return math.min(0, (level - math.asin(height / reach)) * 180 / math.pi);
}

/// The pelvis, the spine, and the head of one pose, and the limbs that hang on
/// them.
class _Trunk {
  _Trunk(this.pose, this.base)
    : pelvis = Vector3(0, base.hip + pose.rise, pose.shift);

  final FigurePose pose;
  final FigureBase base;
  final Vector3 pelvis;

  // The spine bends along its length, so the pelvis stays on the seat.
  Vector3 _tilt(Vector3 v, double share) =>
      v.aboutX(pose.bend * share).aboutZ(-pose.lean * share);

  late final Vector3 waist =
      pelvis + _tilt(const Vector3(0, _lowerTrunk, 0), 0.6);
  late final Vector3 chest =
      waist + _tilt(const Vector3(0, _upperTrunk, 0), 1.15);

  /// The head stays a little more upright than the chest, as people keep it.
  Vector3 onHead(Vector3 v) => _tilt(v.aboutY(pose.turn), 0.7);
  Vector3 onChest(Vector3 v) => _tilt(v.aboutY(pose.turn), 1.15);

  late final Vector3 head = chest + onHead(const Vector3(0, 0.218, 0.012));

  Vector3 shoulder(int outward) =>
      chest + onChest(Vector3(outward * _shoulderHalf, 0, 0));
  Vector3 hip(int outward) => pelvis + Vector3(outward * _hipHalf, 0, 0);

  (Vector3, Vector3) arm(ArmPose arm, int outward) {
    switch (arm) {
      case Aimed(:final Aim upper, :final Aim fore):
        // Arms that hang by the sides follow most of a lean.
        Vector3 aim(Aim aim) =>
            aim.vector(outward).aboutY(pose.turn).aboutZ(-pose.lean * 0.7);
        return (aim(upper), aim(fore));
      case Resting(:final double x, :final double y, :final double z):
        final Vector3 place = Vector3(outward * x, y, z);
        final Vector3 pole = arm.elbow.vector(outward);
        return _bones(
          shoulder(outward),
          arm.onChest ? chest + onChest(place) : place,
          _upperArm,
          _forearm + _hand,
          arm.onChest ? onChest(pole) : pole,
        );
    }
  }

  _Leg leg(LegPose leg, int outward) {
    switch (leg) {
      case Lifted(:final double thigh, :final double shin):
        Vector3 along(double degrees) => Vector3(
          0,
          -math.cos(_radians(degrees)),
          math.sin(_radians(degrees)),
        ).aboutZ(outward * leg.out);
        return (
          thigh: along(thigh),
          shin: along(shin),
          pitch: leg.foot,
          out: leg.out,
        );
      case Planted(:final double pitch):
        final double pivot = pitch < 0 ? _ballAhead : _heelBack;
        final (double z, double y) = _pitched(-pivot, _ankleHeight, pitch);
        final Vector3 from = hip(outward);
        final (Vector3 thigh, Vector3 shin) = _bones(
          from,
          Vector3(from.x, y, base.footAhead + pivot + z),
          _thigh,
          _shin,
          const Vector3(0, 0, 1),
        );
        return (thigh: thigh, shin: shin, pitch: pitch, out: 0);
    }
  }
}
