import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import 'motion_body_painter.dart';
import 'motion_demonstration_view.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart' show exercisePlural;
import 'motion_pose_compare.dart' show motionAttention;
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';
import 'motion_report_playback.dart';
import 'motion_report_timeline.dart';
import 'motion_coach_layout.dart' show motionAction;
import 'motion_report_track.dart';

/// The dark ground of every screen that shows a person moving.
const Color reportVideoGround = Color(0xFF070D1C);
const Color reportTeal = Color(0xFF5CE1E6);
const Color _panel = Color(0xFF111B31);
const Color _quiet = Color(0xFFB8C4DA);

/// The person's video and the guide side by side, with one timeline.
///
/// Only the two pictures, the joints of the person, and the playhead repaint
/// while the videos play. The clip of an instructor has no joints drawn on it,
/// because nothing measures them while it plays.
class MotionReportCompare extends StatelessWidget {
  const MotionReportCompare({super.key, required this.playback});

  final MotionReportPlayback playback;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: reportVideoGround,
        borderRadius: BorderRadius.circular(AppRadius.sheet),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Pictures(playback: playback),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _NowShowing(playback: playback),
                  const SizedBox(height: 12),
                  MotionReportTimeline(playback: playback),
                  const SizedBox(height: 18),
                  _Controls(playback: playback),
                  ValueListenableBuilder<MotionReportGuide?>(
                    valueListenable: playback.guide,
                    builder: (_, MotionReportGuide? guide, _) =>
                        guide?.clip == null
                        ? const SizedBox.shrink()
                        : const Padding(
                            padding: EdgeInsets.only(top: AppSpace.s4),
                            child: SourceCredit(
                              motionClipSource,
                              color: _quiet,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pictures extends StatelessWidget {
  const _Pictures({required this.playback});

  final MotionReportPlayback playback;

  @override
  Widget build(BuildContext context) {
    final Set<int> moving = playback.exercise.activeLandmarks;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        const double gap = 8;
        final double width = (box.maxWidth - gap) / 2;
        // Wide movements get squarer pictures, so both people stay large. The
        // clips are wider than they are tall and need less height.
        final double shape = personShape(
          playback.player.aspectRatio,
          playback.track.bounds,
        ).clamp(1.0, playback.exercise.demoVideoAsset == null ? 1.55 : 1.3);
        final double height = math.min(width * shape, 460);
        return SizedBox(
          height: height,
          child: Row(
            children: <Widget>[
              Expanded(
                child: _Picture(
                  key: const ValueKey<String>('report-person'),
                  label: 'You',
                  color: motionAttention,
                  description:
                      'Your recording, with the measured body positions marked',
                  child: _PersonPicture(playback: playback, moving: moving),
                ),
              ),
              const SizedBox(width: gap),
              Expanded(
                child: ValueListenableBuilder<MotionReportGuide?>(
                  valueListenable: playback.guide,
                  builder: (_, MotionReportGuide? guide, _) => _Picture(
                    key: const ValueKey<String>('report-guide'),
                    label: 'Guide',
                    color: GuideFigureTones.of(context, onDark: true).highlight,
                    description:
                        'Guide for '
                        '${exercisePlural(playback.exercise.exerciseId)}'
                        '${guide?.clip == null ? '' : ', a video of an instructor'}',
                    child: guide == null
                        ? const SizedBox.expand()
                        : _GuidePicture(
                            guide: guide,
                            exercise: playback.exercise,
                            position: playback.guidePosition,
                          ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One rounded picture with its name in the corner.
class _Picture extends StatelessWidget {
  const _Picture({
    super.key,
    required this.label,
    required this.color,
    required this.description,
    required this.child,
  });

  final String label;

  /// The color of this body in the picture of a suggestion.
  final Color color;
  final String description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: description,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sheet - 10),
        child: ColoredBox(
          color: _panel,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              child,
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: reportVideoGround.withValues(alpha: 0.82),
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                              child: const SizedBox.square(dimension: 12),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              label,
                              // The name lies over a small picture.
                              textScaler: MediaQuery.textScalerOf(
                                context,
                              ).clamp(maxScaleFactor: 1.3),
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A video cropped around the person, with joints in a layer of their own.
class _Placed extends StatelessWidget {
  const _Placed({
    required this.aspectRatio,
    required this.person,
    required this.picture,
    required this.joints,
  });

  final double aspectRatio;
  final Rect person;
  final Widget picture;
  final CustomPainter? joints;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final Rect rect = placeAroundPerson(box.biggest, aspectRatio, person);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: <Widget>[
            Positioned.fromRect(rect: rect, child: picture),
            if (joints != null)
              Positioned.fromRect(
                rect: rect,
                child: RepaintBoundary(
                  // Joints outside the picture would float on the panel.
                  child: ClipRect(child: CustomPaint(painter: joints)),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PersonPicture extends StatelessWidget {
  const _PersonPicture({required this.playback, required this.moving});

  final MotionReportPlayback playback;
  final Set<int> moving;

  @override
  Widget build(BuildContext context) => _Placed(
    aspectRatio: playback.player.aspectRatio,
    person: playback.track.bounds,
    picture: playback.player.buildPicture(),
    joints: _JointsPainter(
      position: playback.position,
      jointsAt: playback.track.at,
      moving: moving,
    ),
  );
}

class _GuidePicture extends StatelessWidget {
  const _GuidePicture({
    required this.guide,
    required this.exercise,
    required this.position,
  });

  final MotionReportGuide guide;
  final MotionExerciseDefinition exercise;
  final ValueNotifier<Duration> position;

  @override
  Widget build(BuildContext context) {
    if (guide.figure case final MotionDemonstrationLoop loop) {
      return RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _FigurePainter(
            loop: loop,
            position: position,
            exercise: exercise,
            tones: GuideFigureTones.of(context, onDark: true),
          ),
        ),
      );
    }
    return _Placed(
      aspectRatio: guide.clip!.aspectRatio,
      person: guide.instructor,
      picture: guide.clip!.buildPicture(),
      joints: null,
    );
  }
}

class _JointsPainter extends CustomPainter {
  _JointsPainter({
    required this.position,
    required this.jointsAt,
    required this.moving,
  }) : super(repaint: position);

  final ValueNotifier<Duration> position;
  final Map<int, Offset> Function(Duration position) jointsAt;
  final Set<int> moving;

  @override
  void paint(Canvas canvas, Size size) {
    final Map<int, Offset> joints = jointsAt(position.value).map(
      (int index, Offset at) => MapEntry<int, Offset>(
        index,
        Offset(at.dx * size.width, at.dy * size.height),
      ),
    );
    final Offset? left = joints[11];
    final Offset? right = joints[12];
    paintTrackedBody(
      canvas,
      joints,
      unit: math.max(
        left == null || right == null ? 0 : (left - right).distance,
        size.height * 0.1,
      ),
      emphasized: moving,
    );
  }

  @override
  bool shouldRepaint(_JointsPainter oldDelegate) =>
      oldDelegate.position != position ||
      oldDelegate.jointsAt != jointsAt ||
      oldDelegate.moving != moving;
}

/// The guide figure at the position the report sets.
///
/// MotionReferenceView keeps its own time. The figure here has to start over
/// with each replayed repetition and slow down with the person's video.
class _FigurePainter extends CustomPainter {
  _FigurePainter({
    required this.loop,
    required this.position,
    required this.exercise,
    required this.tones,
  }) : super(repaint: position);

  final MotionDemonstrationLoop loop;
  final ValueNotifier<Duration> position;
  final MotionExerciseDefinition exercise;
  final GuideFigureTones tones;

  late final Rect _bounds = _measure();

  Rect _measure() {
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (int at = 0; at < loop.pointsXy.length; at += 2) {
      left = math.min(left, loop.pointsXy[at]);
      right = math.max(right, loop.pointsXy[at]);
      top = math.min(top, loop.pointsXy[at + 1]);
      bottom = math.max(bottom, loop.pointsXy[at + 1]);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (_bounds.isEmpty) return;
    // The outline reaches past the joints, most of all at the head.
    final double margin = size.shortestSide * 0.1;
    final double scale = math.min(
      (size.width - margin * 2) / _bounds.width,
      (size.height - margin * 3) / _bounds.height,
    );
    final Offset origin =
        Offset(size.width / 2, size.height / 2) - _bounds.center * scale;
    final double frame =
        position.value.inMicroseconds / 1000 / loop.frameIntervalMs;
    final List<Offset> from = loop.frame(frame.floor());
    final List<Offset> to = loop.frame(frame.floor() + 1);
    final double mix = frame - frame.floor();
    paintGuideFigure(
      canvas,
      <Offset>[
        for (int i = 0; i < from.length; i += 1)
          origin + Offset.lerp(from[i], to[i], mix)! * scale,
      ],
      body: tones.body,
      highlight: tones.highlight,
      stool: tones.stool,
      active: exercise.activeLandmarks,
      seated: exercise.posture == MotionExercisePosture.seated,
    );
  }

  @override
  bool shouldRepaint(_FigurePainter oldDelegate) =>
      oldDelegate.loop != loop || oldDelegate.position != position;
}

/// Names the repetition on screen and how it compared.
class _NowShowing extends StatelessWidget {
  const _NowShowing({required this.playback});

  final MotionReportPlayback playback;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<ReportRepetition> reps = playback.repetitions;
    return ValueListenableBuilder<int?>(
      valueListenable: playback.current,
      builder: (_, int? index, _) {
        final ReportRepetition? rep = index == null ? null : reps[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              rep == null
                  ? counted(reps.length, 'repetition')
                  : 'Repetition ${rep.index} of ${reps.length}',
              style: text.titleLarge?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 2),
            Text(
              rep?.note ?? 'Select a repetition to watch it.',
              style: text.bodyMedium?.copyWith(color: _quiet),
            ),
          ],
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.playback});

  final MotionReportPlayback playback;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            _RoundButton(
              icon: AppIcons.back,
              label: 'Previous repetition',
              onPressed: () => unawaited(playback.step(-1)),
            ),
            const SizedBox(width: AppSpace.s6),
            ValueListenableBuilder<bool>(
              valueListenable: playback.playing,
              builder: (_, bool playing, _) => _RoundButton(
                icon: playing ? AppIcons.pause : AppIcons.play,
                label: playing ? 'Pause both videos' : 'Play both videos',
                size: 72,
                color: motionAction,
                onPressed: () => unawaited(playback.toggle()),
              ),
            ),
            const SizedBox(width: AppSpace.s6),
            _RoundButton(
              icon: AppIcons.forward,
              label: 'Next repetition',
              onPressed: () => unawaited(playback.step(1)),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s4),
        ValueListenableBuilder<bool>(
          valueListenable: playback.halfSpeed,
          builder: (_, bool slow, _) => _SlowToggle(
            selected: slow,
            onChanged: (bool value) => unawaited(playback.setHalfSpeed(value)),
          ),
        ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.size = 60,
    this.color = const Color(0xFF1B2742),
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    void press() {
      HapticUtils.lightImpact();
      onPressed();
    }

    return Semantics(
      button: true,
      label: label,
      onTap: press,
      excludeSemantics: true,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: press,
          child: SizedBox.square(
            dimension: size,
            child: Icon(icon, color: Colors.white, size: size * 0.4),
          ),
        ),
      ),
    );
  }
}

class _SlowToggle extends StatelessWidget {
  const _SlowToggle({required this.selected, required this.onChanged});

  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    void press() {
      HapticUtils.selectionClick();
      onChanged(!selected);
    }

    return Semantics(
      button: true,
      toggled: selected,
      label: 'Half speed',
      onTap: press,
      excludeSemantics: true,
      child: Material(
        color: selected ? Colors.white : const Color(0xFF1B2742),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: press,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (selected) ...<Widget>[
                    const Icon(
                      AppIcons.check,
                      size: 18,
                      color: reportVideoGround,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      'Half speed',
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: selected ? reportVideoGround : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
