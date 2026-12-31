import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_coach_session.dart';
import 'package:parkiwell/motion_coach/motion_pose_bridge.dart';
import 'package:parkiwell/motion_coach/motion_raised_hand.dart';

/// The hand sign that starts an exercise, on the movements that the pose model
/// measured in the exercise videos.
void main() {
  final _Tracks tracks = _Tracks.load();

  /// The number of signs in [samples].
  int signs(Iterable<MotionPoseSample> samples, {RaisedHandSign? detector}) {
    final RaisedHandSign sign = detector ?? RaisedHandSign();
    return samples.where(sign.add).length;
  }

  /// A person from the arm raise video who sits still.
  final _Pose still = tracks.arms.first;

  /// The same person with the arms as high as in the video.
  final _Pose raised = tracks.arms.reduce(
    (_Pose a, _Pose b) => a[15].dy + a[16].dy < b[15].dy + b[16].dy ? a : b,
  );

  /// [seconds] of one pose at 30 frames a second. [shake] moves both hands up
  /// and down by this many trunk lengths, five times a second.
  Iterable<_Pose> hold(_Pose pose, double seconds, {double shake = 0}) =>
      Iterable<_Pose>.generate((seconds * 30).round(), (int frame) {
        final double by = shake * math.sin(2 * math.pi * 5 * frame / 30);
        return pose.withHands(
          left: pose[15] + Offset(0, by),
          right: pose[16] + Offset(0, -by),
        );
      });

  /// The person with one hand of [raised] and the other one at rest.
  _Pose oneHand({required bool isLeft, double height = 1}) {
    final int hand = isLeft ? 15 : 16;
    final Offset up = Offset.lerp(still[hand], raised[hand], height)!;
    // Above the shoulder, as when someone waves.
    final Offset place = Offset(up.dx * 0.6, still[11].dy - 0.35 * height);
    return isLeft
        ? still.withHands(left: place, right: still[16])
        : still.withHands(left: still[15], right: place);
  }

  for (final bool isLeft in <bool>[true, false]) {
    test('one raised ${isLeft ? 'left' : 'right'} hand is one sign', () {
      final Iterable<_Pose> movement = hold(
        still,
        1,
      ).followedBy(hold(oneHand(isLeft: isLeft), 3));
      expect(signs(_film(movement)), 1);
      // Shorter than it takes to mean it.
      expect(
        signs(
          _film(
            hold(still, 1)
                .followedBy(hold(oneHand(isLeft: isLeft), 0.5))
                .followedBy(hold(still, 1)),
          ),
        ),
        0,
      );
    });
  }

  test('a trembling hand gives a sign, and a resting one does not', () {
    // About 4 cm up and down, five times a second.
    const double shake = 0.08;
    expect(signs(_film(hold(still, 60, shake: shake))), 0);
    expect(
      signs(
        _film(
          hold(still, 1, shake: shake).followedBy(
            hold(oneHand(isLeft: true, height: 0.5), 3, shake: shake),
          ),
        ),
      ),
      1,
    );
  });

  test('the hand has to come down before the next sign', () {
    final RaisedHandSign detector = RaisedHandSign();
    final _Pose up = oneHand(isLeft: true);
    final Iterable<_Pose> movement = hold(still, 1)
        .followedBy(hold(up, 10))
        .followedBy(hold(still, 1))
        .followedBy(hold(up, 2));
    expect(signs(_film(movement), detector: detector), 2);
    // A page that starts to wait does not take a hand that is still up.
    detector.reset();
    expect(signs(_film(hold(up, 5)), detector: detector), 0);
  });

  test('two raised arms, or a hand at the face, are no sign', () {
    expect(signs(_film(hold(still, 1).followedBy(hold(raised, 5)))), 0);
    final Offset mouth = still[0] + const Offset(0.09, 0.05);
    expect(
      signs(
        _film(
          hold(
            still,
            1,
          ).followedBy(hold(still.withHands(left: mouth, right: still[16]), 5)),
        ),
      ),
      0,
    );
  });

  /// [body] with one hand at [place]. [onRight] is the side of the picture.
  _Pose handAt(_Pose body, {required bool onRight, required Offset place}) {
    final bool isLeft = (body[15].dx > body[16].dx) == onRight;
    return isLeft
        ? body.withHands(left: place, right: body[16])
        : body.withHands(left: body[15], right: place);
  }

  /// The person with a trunk of half a meter, which is 12 cm more.
  final _Pose tall = still.withLongerTrunk(0.12);

  group('a hand at the head is no sign when someone', () {
    // The place of the wrist from the nose, in meters.
    for (final (String what, Offset wrist) in const <(String, Offset)>[
      ('scratches the top of it', Offset(0.17, -0.06)),
      ('scratches the back of it', Offset(0.19, 0.02)),
      ('smooths the hair', Offset(0.14, -0.10)),
      ('touches a hearing aid', Offset(0.16, 0.08)),
      ('supports it', Offset(0.09, 0.14)),
      ('holds a phone', Offset(0.15, 0.10)),
    ]) {
      test(what, () {
        for (final _Pose body in <_Pose>[still, tall]) {
          for (final bool onRight in const <bool>[true, false]) {
            final Offset place =
                body[0] + Offset(onRight ? wrist.dx : -wrist.dx, wrist.dy);
            final _Pose pose = handAt(body, onRight: onRight, place: place);
            expect(
              signs(_film(hold(body, 1).followedBy(hold(pose, 3)))),
              0,
              reason: 'on the right: $onRight',
            );
          }
        }
      });
    }
  });

  group('someone who cannot lift the arm far', () {
    for (final (String who, _Pose body) in <(String, _Pose)>[
      ('gives the sign', still),
      ('gives the sign with a long trunk', tall),
    ]) {
      test('$who with the forearm up beside the body', () {
        for (final bool onRight in const <bool>[true, false]) {
          final Offset shoulder = (body[11].dx > body[12].dx) == onRight
              ? body[11]
              : body[12];
          final double top = math.min(body[11].dy, body[12].dy);
          // The wrist is 5 cm above the shoulders, so the hand is beside the
          // face.
          final Offset place = Offset(
            shoulder.dx + (onRight ? 0.07 : -0.07),
            top - 0.05,
          );
          final _Pose pose = handAt(body, onRight: onRight, place: place);
          expect(
            signs(_film(hold(body, 1).followedBy(hold(pose, 3)))),
            1,
            reason: 'on the right: $onRight',
          );
        }
      });
    }
  });

  test('a hand straight above the head is a sign', () {
    for (final _Pose body in <_Pose>[still, tall]) {
      final _Pose pose = handAt(
        body,
        onRight: true,
        place: body[0] + const Offset(0.05, -0.3),
      );
      expect(signs(_film(hold(body, 1).followedBy(hold(pose, 3)))), 1);
    }
  });

  test('an arm raise with a weaker side is no sign', () {
    // One arm goes to the top, and the other one gets halfway.
    final _Pose uneven = still.withHands(
      left: raised[15],
      right: Offset.lerp(still[16], raised[16], 0.6)!,
    );
    expect(uneven[16].dy, greaterThan(uneven[12].dy));
    expect(signs(_film(hold(still, 1).followedBy(hold(uneven, 3)))), 0);
  });

  test('no exercise in the videos looks like the sign', () {
    double seconds = 0;
    for (final MapEntry<String, List<_Pose>> track in tracks.all.entries) {
      expect(signs(_film(track.value)), 0, reason: track.key);
      // Seen from the other side, and by a smaller person farther away.
      expect(
        signs(_film(track.value.map((_Pose pose) => pose.mirrored))),
        0,
        reason: track.key,
      );
      expect(signs(_film(track.value, scale: 0.4)), 0, reason: track.key);
      seconds += track.value.length / 30;
    }
    expect(seconds, greaterThan(120));
  });

  test('someone who walks in or sits down gives no sign', () {
    final _Pose up = oneHand(isLeft: false);
    // One hand is up all the time, for example with the phone or on a wall.
    Iterable<MotionPoseSample> walk({required bool towards}) {
      int frame = 0;
      return hold(still, 1).followedBy(hold(up, 4)).map((_Pose pose) {
        final double way = frame / 150;
        final MotionPoseSample sample = pose.sample(
          frame * 33,
          scale: towards ? 0.5 + way * 0.6 : 0.8,
          shift: towards ? Offset.zero : Offset(-0.35 + way * 0.7, 0),
        );
        frame += 1;
        return sample;
      });
    }

    expect(signs(walk(towards: false)), 0);
    expect(signs(walk(towards: true)), 0);

    // Lowering the body onto the chair with a hand on something high.
    int frame = 0;
    expect(
      signs(
        hold(still, 1).followedBy(hold(up, 1.2)).map((_Pose pose) {
          final double way = (frame / 60).clamp(0.0, 1.0);
          return pose.sample(
            frame++ * 33,
            shift: Offset(0, -0.25 + way * 0.25),
          );
        }),
      ),
      0,
    );
  });

  test('a hand that the camera cannot see gives no sign', () {
    final _Pose up = oneHand(isLeft: true);
    expect(
      signs(
        _film(
          hold(still, 1).followedBy(hold(up, 3)),
        ).map((MotionPoseSample sample) => _withoutHands(sample)),
      ),
      0,
    );
  });
}

Iterable<MotionPoseSample> _film(
  Iterable<_Pose> poses, {
  double scale = 0.8,
}) sync* {
  int frame = 0;
  for (final _Pose pose in poses) {
    yield pose.sample(frame++ * 33, scale: scale);
  }
}

MotionPoseSample _withoutHands(MotionPoseSample sample) => MotionPoseSample(
  detection: MotionPoseDetection(
    timestampMs: sample.detection.timestampMs,
    worldLandmarks: null,
    inferenceMs: 0,
    normalizedLandmarks: <MotionPoseLandmark>[
      for (final (int joint, MotionPoseLandmark mark)
          in sample.detection.normalizedLandmarks!.indexed)
        MotionPoseLandmark(
          x: mark.x,
          y: mark.y,
          z: 0,
          visibility: joint == 15 || joint == 16 ? 0.2 : mark.visibility,
          presence: 1,
        ),
    ],
  ),
  frameWidth: sample.frameWidth,
  frameHeight: sample.frameHeight,
);

/// 33 joints in meters around the middle of the hips, with y downward.
class _Pose {
  const _Pose(this.points, this.visibility);

  final List<Offset> points;
  final List<double> visibility;

  Offset operator [](int joint) => points[joint];

  _Pose withHands({required Offset left, required Offset right}) =>
      _Pose(<Offset>[
        for (final (int joint, Offset point) in points.indexed)
          joint == 15
              ? left
              : joint == 16
              ? right
              : point,
      ], visibility);

  /// The same person with the hips and the legs [by] meters lower.
  _Pose withLongerTrunk(double by) => _Pose(<Offset>[
    for (final (int joint, Offset point) in points.indexed)
      joint >= 23 ? point + Offset(0, by) : point,
  ], visibility);

  _Pose get mirrored => _Pose(<Offset>[
    for (final Offset point in points) Offset(-point.dx, point.dy),
  ], visibility);

  /// The pose in an upright picture that is [scale] of a meter for each tenth
  /// of its height. [shift] is a share of the picture.
  MotionPoseSample sample(
    int timestampMs, {
    double scale = 0.8,
    Offset shift = Offset.zero,
  }) => MotionPoseSample(
    detection: MotionPoseDetection(
      timestampMs: timestampMs,
      worldLandmarks: null,
      inferenceMs: 0,
      normalizedLandmarks: <MotionPoseLandmark>[
        for (final (int joint, Offset point) in points.indexed)
          MotionPoseLandmark(
            x: 0.5 + shift.dx + point.dx * scale * 0.6 * 4 / 3,
            y: 0.6 + shift.dy + point.dy * scale * 0.6,
            z: 0,
            visibility: visibility[joint],
            presence: 1,
          ),
      ],
    ),
    frameWidth: 480,
    frameHeight: 640,
  );
}

/// The poses that the model measured in the public-domain exercise videos.
class _Tracks {
  _Tracks(this.all);

  factory _Tracks.load() {
    final Map<String, Object?> document =
        jsonDecode(
              utf8.decode(
                gzip.decode(
                  File(
                    'test/fixtures/motion-replays.v1.json.gz',
                  ).readAsBytesSync(),
                ),
              ),
            )
            as Map<String, Object?>;
    final Map<String, List<_Pose>> all = <String, List<_Pose>>{};
    for (final MapEntry<String, Object?> exercise
        in (document['exercises']! as Map<String, Object?>).entries) {
      final Object? video = (exercise.value! as Map<String, Object?>)['nia'];
      if (video == null) continue;
      final List<Object?> frames =
          (video as Map<String, Object?>)['frames']! as List<Object?>;
      all[exercise.key] = <_Pose>[
        for (final Object? frame in frames)
          if ((frame! as List<Object?>)[1] case final List<Object?> marks)
            _pose(marks.cast<int>()),
      ];
    }
    return _Tracks(all);
  }

  static _Pose _pose(List<int> marks) => _Pose(
    <Offset>[
      for (int at = 0; at < marks.length; at += 4)
        Offset(marks[at] / 10000, marks[at + 1] / 10000),
    ],
    <double>[for (int at = 0; at < marks.length; at += 4) marks[at + 3] / 1000],
  );

  final Map<String, List<_Pose>> all;

  List<_Pose> get arms => all['seated_bilateral_lateral_arm_raise']!;
}
