import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'motion_coach_session.dart';
import 'motion_pose_bridge.dart';

/// Notices one raised hand, the sign for "start" and "I'm ready" from across
/// the room.
///
/// The person first keeps both hands down for a moment and stays in place.
/// Then one hand goes above the shoulders and stays there, while the other one
/// does not move up with it. Someone who walks in, sits down, lifts both arms,
/// or drinks gives no sign.
///
/// Every length is a share of the trunk, so the distance to the phone makes no
/// difference.
class RaisedHandSign {
  /// How long both hands are down before a sign can begin, and how long the
  /// hand stays up.
  static const int _downMs = 600;
  static const int _upMs = 800;

  /// A tremor can carry a hand across the line for this long.
  static const int _bridgedMs = 250;

  /// How far the wrist is above the shoulders, about 4 cm.
  static const double _above = 0.08;

  /// A hand this close to the nose holds a cup or glasses, about 15 cm.
  static const double _atFace = 0.3;

  /// How far the other hand may rise before both arms count as moving.
  static const double _otherRise = 0.3;

  /// Someone who stays in place moves the hips and changes in size by less.
  static const double _drift = 0.2;
  static const double _growth = 1.15;

  static const double _visible = 0.5;

  _Body? _anchor;
  int? _downSinceMs;
  int _lastDownMs = 0;

  /// The wrists while both hands were down, or null before that.
  (Offset, Offset)? _resting;
  int? _upSinceMs;
  int _lastUpMs = 0;
  int _lastSeenMs = 0;

  /// Whether the picture shows enough of the person, and enough room above the
  /// shoulders, to notice a raised hand. A phone on the floor in front of the
  /// feet does not.
  static bool canBeSeen(MotionPoseSample sample) {
    final _Body? body = _Body.of(sample, minimumVisibility: _visible);
    return body != null &&
        body.shoulders > 2 * _above * body.trunk &&
        body.shoulders < sample.frameHeight;
  }

  /// Forgets everything, so that a hand that is up now has to come down first.
  void reset() {
    _anchor = null;
    _downSinceMs = null;
    _resting = null;
    _upSinceMs = null;
  }

  /// Takes one camera sample. Returns true once for each sign.
  bool add(MotionPoseSample sample) {
    final int now = sample.detection.timestampMs;
    final _Body? body = _Body.of(sample, minimumVisibility: _visible);
    if (body == null) {
      if (now - _lastSeenMs > _bridgedMs) reset();
      return false;
    }
    _lastSeenMs = now;
    final _Body? anchor = _anchor;
    if (anchor == null || body.hasLeft(anchor, _drift, _growth)) {
      reset();
      _anchor = body;
    }

    if (body.leftHand.dy > body.shoulders &&
        body.rightHand.dy > body.shoulders) {
      _downSinceMs ??= now;
      _lastDownMs = now;
      if (now - _downSinceMs! >= _downMs) {
        _resting = (body.leftHand, body.rightHand);
      }
    } else if (now - _lastDownMs > _bridgedMs) {
      _downSinceMs = null;
    }

    final (Offset, Offset)? resting = _resting;
    if (resting == null) return false;
    bool isUp(Offset hand, double visibility, Offset other, Offset atRest) =>
        visibility >= _visible &&
        body.shoulders - hand.dy > _above * body.trunk &&
        (hand - body.nose).distance > _atFace * body.trunk &&
        other.dy > body.shoulders &&
        atRest.dy - other.dy < _otherRise * body.trunk;
    if (isUp(body.leftHand, body.leftVisibility, body.rightHand, resting.$2) ||
        isUp(body.rightHand, body.rightVisibility, body.leftHand, resting.$1)) {
      _upSinceMs ??= now;
      _lastUpMs = now;
      if (now - _upSinceMs! < _upMs) return false;
      reset();
      return true;
    }
    if (now - _lastUpMs > _bridgedMs) _upSinceMs = null;
    return false;
  }
}

/// The points of a body that the sign needs, in pixels with y downward.
class _Body {
  _Body._({
    required this.nose,
    required this.leftHand,
    required this.rightHand,
    required this.leftVisibility,
    required this.rightVisibility,
    required this.shoulders,
    required this.hips,
    required this.trunk,
  });

  static _Body? of(
    MotionPoseSample sample, {
    required double minimumVisibility,
  }) {
    final List<MotionPoseLandmark>? marks =
        sample.detection.normalizedLandmarks;
    if (sample.detection.poseCount != 1 ||
        marks == null ||
        marks.length != 33) {
      return null;
    }
    double visibility(int joint) =>
        math.min(marks[joint].visibility, marks[joint].presence);
    Offset at(int joint) => Offset(
      marks[joint].x * sample.frameWidth,
      marks[joint].y * sample.frameHeight,
    );
    if (<int>[11, 12, 23, 24].any((j) => visibility(j) < minimumVisibility)) {
      return null;
    }
    final Offset hips = (at(23) + at(24)) / 2;
    final double trunk = (hips - (at(11) + at(12)) / 2).distance;
    if (trunk < 1) return null;
    return _Body._(
      nose: at(0),
      leftHand: at(15),
      rightHand: at(16),
      leftVisibility: visibility(15),
      rightVisibility: visibility(16),
      // The higher shoulder, so that a lean to one side lifts no hand.
      shoulders: math.min(at(11).dy, at(12).dy),
      hips: hips,
      trunk: trunk,
    );
  }

  final Offset nose, leftHand, rightHand, hips;
  final double leftVisibility, rightVisibility;

  /// Height of the shoulders.
  final double shoulders;
  final double trunk;

  bool hasLeft(_Body anchor, double drift, double growth) =>
      (hips - anchor.hips).distance > drift * anchor.trunk ||
      trunk > growth * anchor.trunk ||
      anchor.trunk > growth * trunk;
}
