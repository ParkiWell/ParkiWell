import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import 'figure/motion_figure.dart';
import 'motion_body_painter.dart';
import 'motion_feedback_copy.dart' show exercisePlural;
import 'motion_instructor_clip.dart' show motionClipSource;
import 'motion_report_playback.dart';
import 'motion_report_player.dart';
import 'motion_report_timeline.dart';
import 'motion_coach_layout.dart' show motionAction;
import 'motion_report_track.dart';

/// The dark ground of every screen that shows a person moving.
const Color reportVideoGround = Color(0xFF070D1C);
const Color reportTeal = Color(0xFF5CE1E6);
const Color _panel = Color(0xFF111B31);
const Color _quiet = Color(0xFFB8C4DA);

/// The person's video and the demonstration side by side, with one timeline.
///
/// Only the two pictures, the joints of the person, and the playhead repaint
/// while the videos play. The clip of an instructor has no joints drawn on it,
/// because nothing measures them while it plays.
class MotionReportCompare extends StatelessWidget {
  const MotionReportCompare({
    super.key,
    required this.playback,
    this.demonstrationDeg,
  });

  final MotionReportPlayback playback;

  /// The range of the demonstration, which turns the range of a repetition into
  /// degrees. Without it the page names the share of the demonstrated range.
  final int? demonstrationDeg;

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
                  _NowShowing(
                    playback: playback,
                    demonstrationDeg: demonstrationDeg,
                  ),
                  // Its marks are a few pixels wide. With large text, the
                  // buttons below do the same with less aim.
                  if (!usesLargeText(context)) ...<Widget>[
                    const SizedBox(height: 12),
                    MotionReportTimeline(playback: playback),
                  ],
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

/// The person and the demonstration beside each other. With large text, one
/// stands below the other, and both have the whole width.
class _Pictures extends StatelessWidget {
  const _Pictures({required this.playback});

  final MotionReportPlayback playback;

  @override
  Widget build(BuildContext context) {
    final Set<int> moving = playback.exercise.activeLandmarks;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        const double gap = 8;
        final Widget person = _Picture(
          key: const ValueKey<String>('report-person'),
          label: 'You',
          description:
              'Your recording, with the measured body positions marked',
          child: _PersonPicture(playback: playback, moving: moving),
        );
        final Widget demonstration = ValueListenableBuilder<MotionReportGuide?>(
          valueListenable: playback.guide,
          builder: (_, MotionReportGuide? guide, _) => _Picture(
            key: const ValueKey<String>('report-guide'),
            label: 'Demonstration',
            description:
                'Demonstration of '
                '${exercisePlural(playback.exercise.exerciseId)}'
                '${guide?.clip == null ? '' : ', a video of an instructor'}',
            child: guide == null
                ? const SizedBox.expand()
                : _GuidePicture(guide: guide, playback: playback),
          ),
        );
        if (usesLargeText(context)) {
          final double height = math.min(box.maxWidth * 0.82, 320);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(height: height, child: person),
              const SizedBox(height: gap),
              SizedBox(height: height, child: demonstration),
            ],
          );
        }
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
              Expanded(child: person),
              const SizedBox(width: gap),
              Expanded(child: demonstration),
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
    required this.description,
    required this.child,
  });

  final String label;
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
                        child: Text(
                          label,
                          // The name lies over a small picture.
                          textScaler: MediaQuery.textScalerOf(
                            context,
                          ).clamp(maxScaleFactor: 1.3),
                          style: Theme.of(
                            context,
                          ).textTheme.labelLarge?.copyWith(color: Colors.white),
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
  const _GuidePicture({required this.guide, required this.playback});

  final MotionReportGuide guide;
  final MotionReportPlayback playback;

  @override
  Widget build(BuildContext context) => switch (guide.clip) {
    final MotionReportPlayer clip => _Placed(
      aspectRatio: clip.aspectRatio,
      person: guide.instructor,
      picture: clip.buildPicture(),
      joints: null,
    ),
    // The name of the picture is below the feet.
    null => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 40),
      child: MotionFigure(exercise: playback.exercise, moment: playback.figure),
    ),
  };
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

/// Names the repetition on screen, with its range and its time.
class _NowShowing extends StatelessWidget {
  const _NowShowing({required this.playback, required this.demonstrationDeg});

  final MotionReportPlayback playback;
  final int? demonstrationDeg;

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
              rep == null ? 'Repetitions' : 'Repetition ${rep.index}',
              style: text.titleLarge?.copyWith(color: Colors.white),
            ),
            const SizedBox(height: 2),
            Text(
              rep == null
                  ? 'Select one to watch it.'
                  : '${switch (demonstrationDeg) {
                      final int degrees => '${(degrees * rep.rangeRatio).round()}°',
                      null => '${(100 * rep.rangeRatio).round()}% of the demonstrated range',
                    }}, ${rep.durationS.toStringAsFixed(1)} seconds',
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
    final bool hasOthers = playback.repetitions.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (hasOthers) ...<Widget>[
              _RoundButton(
                icon: AppIcons.back,
                label: 'Previous repetition',
                onPressed: () => unawaited(playback.step(-1)),
              ),
              const SizedBox(width: AppSpace.s6),
            ],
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
            if (hasOthers) ...<Widget>[
              const SizedBox(width: AppSpace.s6),
              _RoundButton(
                icon: AppIcons.forward,
                label: 'Next repetition',
                onPressed: () => unawaited(playback.step(1)),
              ),
            ],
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
