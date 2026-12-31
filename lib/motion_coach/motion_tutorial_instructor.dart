import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion_body_painter.dart';
import 'motion_exercise_catalog.dart';
import 'motion_instructor_clip.dart' show motionClipCredit;

/// The instructor of the arm raise video, read by how high the arms are.
///
/// The pictures are stills of one real repetition. A finger or the guide can
/// therefore move the instructor in both directions, and no video has to be
/// decoded while the camera runs. `scripts/build-tutorial-frames.py` makes
/// them.
class TutorialInstructor {
  TutorialInstructor._({
    required this.sheet,
    required this.cell,
    required int columns,
    required List<int> joints,
    required List<double> heights,
    required List<List<int>> points,
  }) : _columns = columns,
       _joints = joints,
       _heights = heights,
       _points = points;

  static const String _folder = 'assets/motion/tutorial';

  static Future<TutorialInstructor> load([AssetBundle? bundle]) async {
    final AssetBundle assets = bundle ?? rootBundle;
    final Map<String, Object?> document =
        jsonDecode(await assets.loadString('$_folder/arm_raise.json'))!
            as Map<String, Object?>;
    if (document['schema_version'] != 'tutorial-frames.v1') {
      throw const FormatException('unsupported tutorial frames');
    }
    final ByteData data = await assets.load('$_folder/arm_raise.webp');
    final ui.Codec codec = await ui.instantiateImageCodec(
      Uint8List.sublistView(data),
    );
    final ui.Image sheet = (await codec.getNextFrame()).image;
    codec.dispose();
    List<T> list<T>(Object? value) => List<T>.from(value! as List<Object?>);
    return TutorialInstructor._(
      sheet: sheet,
      cell: Size(
        (document['cell_width']! as num).toDouble(),
        (document['cell_height']! as num).toDouble(),
      ),
      columns: document['columns']! as int,
      joints: list<int>(document['joints']),
      heights: <double>[
        for (final num height in list<num>(document['heights']))
          height.toDouble(),
      ],
      points: <List<int>>[
        for (final Object? row in list<Object?>(document['points']))
          list<int>(row),
      ],
    );
  }

  /// Every still in one picture.
  final ui.Image sheet;

  /// The size of one still in [sheet].
  final Size cell;
  final int _columns;
  final List<int> _joints;
  final List<double> _heights;
  final List<List<int>> _points;

  /// The two stills around [lift], from 0 at rest to 1 at the top, and how far
  /// it is from the first to the second.
  (int, int, double) _around(double lift) {
    final int upper = _heights
        .indexWhere((double height) => height >= lift)
        .clamp(1, _heights.length - 1);
    if (lift >= 1) return (_heights.length - 2, _heights.length - 1, 1);
    final double from = _heights[upper - 1];
    final double mix = (lift - from) / (_heights[upper] - from);
    return (upper - 1, upper, mix.clamp(0.0, 1.0));
  }

  Rect _still(int index) =>
      Offset(index % _columns * cell.width, index ~/ _columns * cell.height) &
      cell;

  /// Draws the instructor into [target] with the arms at [lift].
  void paint(Canvas canvas, Rect target, double lift) {
    final (int first, int second, double mix) = _around(lift);
    final Paint paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(sheet, _still(first), target, paint);
    if (mix <= 0) return;
    // The next still fades in over the last one, which hides the steps.
    canvas.drawImageRect(
      sheet,
      _still(second),
      target,
      paint..color = Colors.white.withValues(alpha: mix),
    );
  }

  /// The tracked joints for the arms at [lift], placed in [target].
  Map<int, Offset> joints(Rect target, double lift) {
    final (int first, int second, double mix) = _around(lift);
    double read(int column) =>
        ui.lerpDouble(_points[first][column], _points[second][column], mix)! /
        1000;
    return <int, Offset>{
      for (final (int i, int joint) in _joints.indexed)
        joint:
            target.topLeft +
            Offset(read(i * 2) * target.width, read(i * 2 + 1) * target.height),
    };
  }

  void dispose() => sheet.dispose();
}

/// The instructor with the arms at [lift], filling the width of the box.
///
/// A blurred still fills the rest of a tall box, so the picture has no edge.
class TutorialInstructorView extends StatelessWidget {
  const TutorialInstructorView({
    super.key,
    required this.instructor,
    required this.lift,
    this.closeness,
    this.showJoints = true,
    this.showCredit = true,
  });

  final TutorialInstructor instructor;
  final ValueListenable<double> lift;

  /// How far the instructor is from the right distance: 0 is in place and 1
  /// is much too close. Null leaves the instructor in place.
  final ValueListenable<double>? closeness;
  final bool showJoints;
  final bool showCredit;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          RepaintBoundary(child: CustomPaint(painter: _Backdrop(instructor))),
          RepaintBoundary(
            child: CustomPaint(
              painter: _InstructorPainter(
                instructor: instructor,
                lift: lift,
                closeness: closeness,
                showJoints: showJoints,
              ),
            ),
          ),
          if (showCredit)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 34),
                child: Text(
                  motionClipCredit,
                  textAlign: TextAlign.center,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.15),
                  style: Theme.of(context).textTheme.labelSmall!.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w400,
                    shadows: const <Shadow>[
                      Shadow(blurRadius: 6, color: Colors.black),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// The place of one still that shows both hands and sits in the middle.
Rect _placeStill(Size box, Size cell) {
  final double scale = math.min(
    box.width / cell.width,
    box.height / cell.height,
  );
  return Rect.fromCenter(
    center: box.center(Offset.zero),
    width: cell.width * scale,
    height: cell.height * scale,
  );
}

class _Backdrop extends CustomPainter {
  const _Backdrop(this.instructor);

  final TutorialInstructor instructor;

  @override
  void paint(Canvas canvas, Size size) {
    final Size cell = instructor.cell;
    final double scale =
        1.15 * math.max(size.width / cell.width, size.height / cell.height);
    canvas
      ..saveLayer(
        Offset.zero & size,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 22,
            sigmaY: 22,
            tileMode: TileMode.clamp,
          ),
      )
      ..drawImageRect(
        instructor.sheet,
        instructor._still(0),
        Rect.fromCenter(
          center: size.center(Offset.zero),
          width: cell.width * scale,
          height: cell.height * scale,
        ),
        Paint(),
      )
      ..restore()
      ..drawRect(Offset.zero & size, Paint()..color = const Color(0x73070D1C));
  }

  @override
  bool shouldRepaint(_Backdrop oldDelegate) =>
      oldDelegate.instructor != instructor;
}

class _InstructorPainter extends CustomPainter {
  _InstructorPainter({
    required this.instructor,
    required this.lift,
    required this.closeness,
    required this.showJoints,
  }) : super(repaint: Listenable.merge(<Listenable?>[lift, closeness]));

  final TutorialInstructor instructor;
  final ValueListenable<double> lift;
  final ValueListenable<double>? closeness;
  final bool showJoints;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Rect placed = _placeStill(size, instructor.cell);
    final double zoom = 1 + 1.3 * (closeness?.value ?? 0);
    // A step toward the camera grows the picture around the chest.
    final Offset chest =
        placed.topLeft + Offset(placed.width * 0.5, placed.height * 0.42);
    final Rect target = Rect.fromLTWH(
      chest.dx - (chest.dx - placed.left) * zoom,
      chest.dy - (chest.dy - placed.top) * zoom,
      placed.width * zoom,
      placed.height * zoom,
    );
    final double height = lift.value.clamp(0.0, 1.0);
    // The upper and the lower edge fade into the backdrop.
    canvas.saveLayer(Offset.zero & size, Paint());
    instructor.paint(canvas, target, height);
    canvas
      ..drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            target.topCenter,
            target.bottomCenter,
            const <Color>[
              Color(0x00000000),
              Colors.black,
              Colors.black,
              Color(0x00000000),
            ],
            const <double>[0, 0.06, 0.92, 1],
          ),
      )
      ..restore();
    if (!showJoints) return;
    final Map<int, Offset> joints = instructor.joints(target, height);
    paintTrackedBody(
      canvas,
      // The legs are below the edge of the picture.
      joints..removeWhere((int joint, _) => joint > 24),
      unit: math.max((joints[11]! - joints[12]!).distance, size.height * 0.12),
      emphasized: seatedArmRaiseExercise.activeLandmarks,
    );
  }

  @override
  bool shouldRepaint(_InstructorPainter oldDelegate) =>
      oldDelegate.instructor != instructor ||
      oldDelegate.lift != lift ||
      oldDelegate.closeness != closeness ||
      oldDelegate.showJoints != showJoints;
}
