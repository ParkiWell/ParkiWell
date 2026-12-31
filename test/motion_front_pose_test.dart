import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_front_poses.dart';
import 'package:parkiwell/motion_coach/motion_pose_compare.dart';
import 'package:parkiwell/motion_coach/motion_report_evidence.dart';

/// A phone in front of the person: its distance from the hips and its height
/// above them, in meters.
typedef _Camera = ({double distance, double height});

const List<_Camera> _cameras = <_Camera>[
  (distance: 1.8, height: 0.35),
  (distance: 2.5, height: 0.35),
  (distance: 2.5, height: 0),
  (distance: 3.5, height: 0.35),
];

Object? _unpack(String name) => jsonDecode(
  utf8.decode(gzip.decode(File('test/fixtures/$name').readAsBytesSync())),
);

final Map<String, Object?> _replays =
    (_unpack('motion-replays.v1.json.gz')!
            as Map<String, Object?>)['exercises']!
        as Map<String, Object?>;
final Map<String, Object?> _expanded =
    _unpack('expanded_motion_exercises.v1.json.gz')! as Map<String, Object?>;

PoseFrame _frame(int ms, List<num> points, {required int width}) => PoseFrame(
  timestampMs: ms,
  landmarks: <PoseLandmark>[
    for (int at = 0; at < points.length; at += width)
      PoseLandmark(
        position: Vector3(
          points[at].toDouble(),
          points[at + 1].toDouble(),
          points[at + 2].toDouble(),
        ),
        visibility: 1,
      ),
  ],
);

/// The movement that the reference of [exerciseId] was measured from, in
/// meters.
List<PoseFrame> _reference(String exerciseId) {
  if (_expanded[exerciseId] case final Map<String, Object?> replay) {
    final List<PoseFrame> frames = <PoseFrame>[];
    for (final Object? cycle in <Object?>[
      ...replay['cycles']! as List<Object?>,
      ...replay['cycles']! as List<Object?>,
    ]) {
      for (final Object? points in cycle! as List<Object?>) {
        frames.add(
          _frame(
            frames.length * 50,
            (points! as List<Object?>).cast<num>(),
            width: 3,
          ),
        );
      }
    }
    return frames;
  }
  final Map<String, Object?> replay =
      (_replays[exerciseId]! as Map<String, Object?>)[hasMeasuredReference(
                exerciseId,
              )
              ? 'nia'
              : 'synthetic']!
          as Map<String, Object?>;
  return <PoseFrame>[
    for (final Object? value in replay['frames']! as List<Object?>)
      if (value case [final int ms, final List<Object?> points])
        _frame(ms, <num>[
          for (final Object? number in points) (number! as int) / 10000,
        ], width: 4),
  ];
}

Map<String, Object?> _template(String exerciseId) =>
    jsonDecode(
          File(
            'assets/motion/templates/$exerciseId.template.v1.json',
          ).readAsStringSync(),
        )
        as Map<String, Object?>;

/// [frame] as [camera] sees it. Without a camera it is a plain front view. A
/// front camera also mirrors the picture.
List<Offset> _seen(PoseFrame frame, {_Camera? camera, bool mirrored = false}) =>
    <Offset>[
      for (final PoseLandmark point in frame.landmarks!)
        () {
          final Vector3 at = point.position!;
          final double size = camera == null
              ? 1
              : camera.distance / (camera.distance + at.z);
          final double height = camera?.height ?? 0;
          return Offset(
            (mirrored ? -1 : 1) * at.x * size,
            (at.y + height) * size - height,
          );
        }(),
    ];

void main() {
  for (final MotionExerciseDefinition exercise in measurableExercises) {
    final String id = exercise.exerciseId;

    test('$id shows no arrow to someone who copies the guide', () {
      final List<PoseFrame> frames = _reference(id);
      final MovementComparison comparison = compareToReference(
        frames: frames,
        template: _template(id),
      );
      PoseFrame at(int ms) => frames.firstWhere(
        (PoseFrame frame) => frame.timestampMs - frames.first.timestampMs >= ms,
      );
      double signal(PoseFrame frame) => computeFrameFeatures(
        frame.landmarks!,
        exercise.engineSpec,
      )[exercise.engineSpec.primarySignal]!;

      final double top = median(<double>[
        for (final RepetitionComparison rep in comparison.repetitions)
          rep.topDeg,
      ]);
      final List<RepetitionComparison> copies = <RepetitionComparison>[
        for (final RepetitionComparison rep in comparison.repetitions)
          if ((rep.topDeg - top).abs() <= 0.1 * comparison.reference.romDeg)
            rep,
      ];
      expect(copies, isNotEmpty);
      // Without a picture, the front view of the movement stands in for it.
      final List<Offset> guide =
          frontPoseOf(id) ?? _seen(at(copies.first.peakMs));
      bool copyFits = true;
      bool lessDiffers = true;
      for (final RepetitionComparison rep in copies) {
        final PoseFrame peak = at(rep.peakMs);
        final double rest = signal(at(rep.startMs));
        final PoseFrame less = frames.lastWhere(
          (PoseFrame frame) =>
              frame.timestampMs < peak.timestampMs &&
              (signal(frame) - rest) / (signal(peak) - rest) <= 0.4,
        );
        for (final _Camera camera in _cameras) {
          for (final bool mirrored in <bool>[false, true]) {
            List<Offset> seen(PoseFrame frame) =>
                _seen(frame, camera: camera, mirrored: mirrored);
            expect(
              guideToShow(exercise, seen(peak)),
              isNull,
              reason: 'repetition ${rep.index}, $camera',
            );
            bool differs(PoseFrame frame) =>
                posesDiffer(you: seen(frame), guide: guide, exercise: exercise);
            copyFits &= !differs(peak);
            lessDiffers &= differs(less);
          }
        }
      }
      // A picture exists exactly where the front view is right about a copy
      // and gives a much smaller movement its arrow.
      expect(frontPoseOf(id) != null, copyFits && lessDiffers);
    });
  }
}
