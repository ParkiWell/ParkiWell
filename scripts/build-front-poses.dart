// Run from the app root with: dart run scripts/build-front-poses.dart
//
// Writes lib/motion_coach/motion_front_poses.dart: the guide at the peak of its
// movement as a camera in front of the person sees it. The landmarks are those
// that the reference measurements come from, without their depth.
import 'dart:convert';
import 'dart:io';

import 'package:motion_engine/motion_engine.dart';

/// The exercises whose difference from the guide can be seen from the front.
/// `test/motion_front_pose_test.dart` checks this list for every exercise.
const exerciseIds = [
  'seated_bilateral_lateral_arm_raise',
  'standing_hip_flexion',
];

void main() {
  final replays =
      (jsonDecode(
                utf8.decode(
                  gzip.decode(
                    File(
                      'test/fixtures/motion-replays.v1.json.gz',
                    ).readAsBytesSync(),
                  ),
                ),
              )
              as Map<String, Object?>)['exercises']!
          as Map<String, Object?>;
  final out = StringBuffer('''
import 'dart:ui';

/// The guide at the peak of its movement as a camera in front of the person sees
/// it: 33 landmarks as x and y in millimeters, y pointing down.
///
/// Only exercises whose difference can be seen from the front are here. A
/// forward reach or a raised heel mostly changes the distance to the camera, and
/// a picture of it would show arrows to someone who copies the guide exactly.
///
/// Written by scripts/build-front-poses.dart.
const Map<String, String> _poses = <String, String>{
''');
  for (final id in exerciseIds) {
    final frames = [
      for (final value
          in ((replays[id]! as Map<String, Object?>)['nia']!
                  as Map<String, Object?>)['frames']!
              as List<Object?>)
        _frame(value! as List<Object?>),
    ];
    final comparison = compareToReference(
      frames: frames,
      template:
          jsonDecode(
                File(
                  'assets/motion/templates/$id.template.v1.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>,
    );
    // The mean of the repetitions that go about as far as the reference, all with
    // the same side in motion. One of them alone would mark its own small
    // differences as those of the person.
    final reference = comparison.reference;
    final reps = [
      for (final rep in comparison.repetitions)
        if ((rep.topDeg - reference.topDeg).abs() <= 0.1 * reference.romDeg)
          rep,
    ];
    if (reps.isEmpty) {
      throw StateError('no repetition of $id goes as far as its reference');
    }
    final peaks = [
      for (final rep in reps)
        if (rep.side == reps.first.side)
          frames
              .firstWhere(
                (frame) =>
                    frame.timestampMs - frames.first.timestampMs >= rep.peakMs,
              )
              .landmarks!,
    ];
    int mean(double Function(Vector3 point) axis, int landmark) =>
        (peaks.fold<double>(
                  0,
                  (sum, pose) => sum + axis(pose[landmark].position!),
                ) /
                peaks.length *
                1000)
            .round();
    out.writeln("  '$id':");
    final points = [
      for (var i = 0; i < 33; i++)
        '${mean((point) => point.x, i)},${mean((point) => point.y, i)}',
    ];
    for (var i = 0; i < points.length; i += 7) {
      final last = i + 7 >= points.length;
      out.writeln(
        "      '${points.sublist(i, last ? points.length : i + 7).join(' ')}"
        "${last ? "'," : " '"}",
      );
    }
  }
  out.write('''
};

/// See [_poses]. Null for an exercise that a front view does not explain.
List<Offset>? frontPoseOf(String exerciseId) => switch (_poses[exerciseId]) {
  null => null,
  final String points => <Offset>[
    for (final String point in points.split(' '))
      if (point.split(',') case <String>[final String x, final String y])
        Offset(double.parse(x), double.parse(y)),
  ],
};
''');
  const path = 'lib/motion_coach/motion_front_poses.dart';
  File(path).writeAsStringSync(out.toString());
  Process.runSync('dart', ['format', path]);
}

/// Every landmark counts as seen. A moment that the pose model was unsure of
/// would leave out the whole repetition, and only its farthest point is used.
PoseFrame _frame(List<Object?> value) {
  final points = (value[1] as List<Object?>?)?.cast<int>();
  return PoseFrame(
    timestampMs: value[0]! as int,
    landmarks: points == null
        ? null
        : [
            for (var i = 0; i < points.length; i += 4)
              PoseLandmark(
                position: Vector3(
                  points[i] / 10000,
                  points[i + 1] / 10000,
                  points[i + 2] / 10000,
                ),
                visibility: 1,
              ),
          ],
  );
}
