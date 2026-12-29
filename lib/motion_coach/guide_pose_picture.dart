import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import 'motion_body_painter.dart';
import 'motion_demonstration_view.dart' show GuideFigureTones;
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';

/// A still figure at the most telling moment of [exercise].
class GuidePosePicture extends StatefulWidget {
  const GuidePosePicture({
    super.key,
    required this.exercise,
    this.library,
    this.onDark = false,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary? library;
  final bool onDark;

  @override
  State<GuidePosePicture> createState() => _GuidePosePictureState();
}

class _GuidePosePictureState extends State<GuidePosePicture> {
  Map<String, List<Offset>>? _poses;

  MotionReferenceLibrary get _library =>
      widget.library ?? MotionReferenceLibrary.shared;

  @override
  void initState() {
    super.initState();
    _poses = _library.guidePoses;
    if (_poses == null) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final poses = await _library.loadGuidePoses();
      if (mounted) setState(() => _poses = poses);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Guide poses failed to load', error, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pose = _poses?[widget.exercise.exerciseId];
    if (pose == null) return const SizedBox.expand();
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _PosePainter(
          pose: pose,
          exercise: widget.exercise,
          tones: GuideFigureTones.of(context, onDark: widget.onDark),
        ),
      ),
    );
  }
}

class _PosePainter extends CustomPainter {
  const _PosePainter({
    required this.pose,
    required this.exercise,
    required this.tones,
  });

  final List<Offset> pose;
  final MotionExerciseDefinition exercise;
  final GuideFigureTones tones;

  @override
  void paint(Canvas canvas, Size size) {
    var bounds = pose.first & Size.zero;
    for (final point in pose) {
      bounds = bounds.expandToInclude(point & Size.zero);
    }
    if (bounds.isEmpty) return;
    final box = (Offset.zero & size).deflate(size.shortestSide * 0.12);
    final scale = (box.width / bounds.width).clamp(
      0.0,
      box.height / bounds.height,
    );
    final origin = box.center - bounds.center * scale;
    paintGuideFigure(
      canvas,
      [for (final point in pose) origin + point * scale],
      body: tones.body,
      highlight: tones.highlight,
      stool: tones.stool,
      active: exercise.activeLandmarks,
      seated: exercise.posture == MotionExercisePosture.seated,
    );
  }

  @override
  bool shouldRepaint(_PosePainter oldDelegate) =>
      oldDelegate.pose != pose || oldDelegate.tones != tones;
}
