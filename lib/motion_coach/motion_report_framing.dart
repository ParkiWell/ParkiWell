import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_body_painter.dart';
import 'motion_demonstration_view.dart';
import 'motion_reference_library.dart';

/// Shows what a usable video looks like: a whole, still figure inside a phone.
///
/// The figure sits or stands as [exercise] asks, and the parts that move are
/// bright. Guides that come from the demonstration clips end at the knee, so
/// the pose is always from a guide with its feet in view.
class MotionReportFraming extends StatelessWidget {
  const MotionReportFraming({
    super.key,
    required this.exercise,
    required this.lines,
    this.library,
  });

  final MotionExerciseDefinition exercise;
  final List<String> lines;
  final MotionReferenceLibrary? library;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Widget words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        for (int index = 0; index < lines.length; index += 1) ...<Widget>[
          if (index > 0) const SizedBox(height: AppSpace.s3),
          Text(lines[index], style: text.bodyLarge),
        ],
      ],
    );
    final Widget phone = _Phone(
      child: _StillFigure(
        exercise: exercise,
        library: library ?? MotionReferenceLibrary.shared,
      ),
    );
    if (usesLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: phone),
          const SizedBox(height: AppSpace.s4),
          words,
        ],
      );
    }
    return Row(
      children: <Widget>[
        phone,
        const SizedBox(width: AppSpace.s4),
        Expanded(child: words),
      ],
    );
  }
}

class _StillFigure extends StatefulWidget {
  const _StillFigure({required this.exercise, required this.library});

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary library;

  @override
  State<_StillFigure> createState() => _StillFigureState();
}

class _StillFigureState extends State<_StillFigure> {
  late final Future<MotionDemonstrationLoop> _guide = widget.library
      .loadDemonstration(
        widget.exercise.posture == MotionExercisePosture.seated
            ? 'seated_alternating_march'
            : 'supported_shallow_knee_bend',
      );

  @override
  Widget build(BuildContext context) => FutureBuilder<MotionDemonstrationLoop>(
    future: _guide,
    builder:
        (BuildContext context, AsyncSnapshot<MotionDemonstrationLoop> guide) {
          final MotionDemonstrationLoop? loop = guide.data;
          if (loop == null) return const SizedBox.expand();
          return CustomPaint(
            size: Size.infinite,
            painter: _FigurePainter(
              exercise: widget.exercise,
              pose: <Offset>[
                for (int joint = 0; joint < 33; joint += 1)
                  Offset(
                    loop.pointsXy[joint * 2],
                    loop.pointsXy[joint * 2 + 1],
                  ),
              ],
              tones: GuideFigureTones.of(context),
            ),
          );
        },
  );
}

class _FigurePainter extends CustomPainter {
  const _FigurePainter({
    required this.exercise,
    required this.pose,
    required this.tones,
  });

  final MotionExerciseDefinition exercise;
  final List<Offset> pose;
  final GuideFigureTones tones;

  @override
  void paint(Canvas canvas, Size size) {
    Rect body = pose.first & Size.zero;
    for (final Offset joint in pose) {
      body = body.expandToInclude(joint & Size.zero);
    }
    // The outline reaches past the joints, most of all at the head.
    final double margin = size.shortestSide * 0.12;
    final double scale = math.min(
      (size.width - margin * 2) / body.width,
      (size.height - margin * 2) / body.height,
    );
    final Offset origin =
        size.center(Offset(0, margin * 0.3)) - body.center * scale;
    paintGuideFigure(
      canvas,
      <Offset>[for (final Offset joint in pose) origin + joint * scale],
      body: tones.body,
      highlight: tones.highlight,
      stool: tones.stool,
      active: exercise.activeLandmarks,
      seated: exercise.posture == MotionExercisePosture.seated,
    );
  }

  @override
  bool shouldRepaint(_FigurePainter old) =>
      old.exercise != exercise || old.tones != tones;
}

class _Phone extends StatelessWidget {
  const _Phone({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: 124,
        height: 216,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: colors.surfaceVariant,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.textPrimary, width: 4),
        ),
        child: child,
      ),
    );
  }
}
