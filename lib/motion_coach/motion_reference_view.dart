import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/app_logger.dart';
import '../widgets/slow_ticker.dart';
import 'motion_body_painter.dart';
import 'motion_clip_track.dart';
import 'motion_demonstration_view.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';

/// The owner of the clips, who asks for credit wherever they play.
const String motionClipSource = 'National Institute on Aging, NIH';
const String motionClipCredit = 'Source: $motionClipSource';

/// How to do an exercise: a real clip with tracked joints when one exists,
/// and the animated figure otherwise.
///
/// The view fills its box, and a clip is cropped around the person without
/// cutting off the head. The clip
/// is toned blue so footage from an old broadcast sits with the rest of the
/// app. Reduce Motion holds a still frame.
///
/// Do not use a clip while the camera runs. Decoding video would compete
/// with the pose model, so pass [preferFigure] there.
class MotionReferenceView extends StatefulWidget {
  const MotionReferenceView({
    super.key,
    required this.exercise,
    this.library,
    this.preferFigure = false,
    this.showTracking = true,
    this.playing = true,
    this.onDark = true,
    this.onPosition,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary? library;
  final bool preferFigure;
  final bool showTracking;
  final bool playing;

  /// Picks figure colors for a dark blue or a light background.
  final bool onDark;

  /// Reports the clip position with its joints on every displayed frame. It
  /// is not called for the figure.
  final void Function(Duration position, Map<int, Offset> joints)? onPosition;

  @override
  State<MotionReferenceView> createState() => _MotionReferenceViewState();
}

class _MotionReferenceViewState extends State<MotionReferenceView> {
  final _frame = ValueNotifier<Duration>(Duration.zero);

  /// The clips run at 30 frames a second, so the joints do too.
  late final _clock = SlowTicker((_) => _readPosition());
  VideoPlayerController? _video;
  MotionClipTrack? _track;
  MotionDemonstrationLoop? _loop;
  int _generation = 0;

  /// The player reports its position a few times a second. The clock fills in
  /// between those reports.
  Duration _reported = Duration.zero;
  final Stopwatch _sinceReport = Stopwatch();

  MotionReferenceLibrary get _library =>
      widget.library ?? MotionReferenceLibrary.shared;

  bool get _wantsClip =>
      !widget.preferFigure && widget.exercise.demoVideoAsset != null;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  ScrollPosition? _scroll;
  bool _onScreen = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_checkOnScreen);
      _scroll = scroll?..addListener(_checkOnScreen);
    }
    _syncPlayback();
  }

  /// Stops the clip once it has scrolled away. A playing video decodes and
  /// draws even when nobody can see it.
  void _checkOnScreen() {
    final box = context.findRenderObject();
    final viewport = _scroll?.context.storageContext.findRenderObject();
    if (box is! RenderBox || viewport is! RenderBox || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final onScreen = top < viewport.size.height && top + box.size.height > 0;
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    _syncPlayback();
  }

  @override
  void didUpdateWidget(MotionReferenceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exercise.exerciseId != widget.exercise.exerciseId ||
        oldWidget.preferFigure != widget.preferFigure) {
      _releaseVideo();
      _track = null;
      _loop = null;
      unawaited(_load());
    } else {
      _syncPlayback();
    }
  }

  @override
  void dispose() {
    _scroll?.removeListener(_checkOnScreen);
    _clock.dispose();
    _releaseVideo();
    _frame.dispose();
    super.dispose();
  }

  void _releaseVideo() {
    final video = _video;
    _video = null;
    video?.removeListener(_onVideo);
    unawaited(video?.dispose());
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    bool current() => mounted && generation == _generation;
    if (_wantsClip) {
      final video = VideoPlayerController.asset(
        widget.exercise.demoVideoAsset!,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      try {
        final (track, _) = await (
          _library.loadClipTrack(widget.exercise),
          video.initialize(),
        ).wait;
        if (!current()) {
          unawaited(video.dispose());
          return;
        }
        await video.setVolume(0);
        await video.setLooping(true);
        if (!current()) {
          unawaited(video.dispose());
          return;
        }
        setState(() {
          _track = track;
          _video = video..addListener(_onVideo);
        });
        _syncPlayback();
        return;
      } on Object catch (error, stackTrace) {
        AppLogger().warning(
          'Clip for ${widget.exercise.exerciseId} failed to load',
          error,
          stackTrace,
        );
        unawaited(video.dispose());
        if (!current()) return;
      }
    }
    try {
      final loop = await _library.loadDemonstration(widget.exercise.exerciseId);
      if (current()) setState(() => _loop = loop);
    } on Object catch (error, stackTrace) {
      AppLogger().warning(
        'Guide for ${widget.exercise.exerciseId} failed to load',
        error,
        stackTrace,
      );
    }
  }

  void _syncPlayback() {
    final video = _video;
    if (video == null) return;
    // The ticker mode is off while another page covers this one.
    final play =
        widget.playing &&
        _onScreen &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    _clock.run(play);
    if (play == video.value.isPlaying) return;
    unawaited(play ? video.play() : video.pause());
  }

  void _onVideo() {
    final value = _video?.value;
    if (value == null) return;
    if (value.position != _reported || !value.isPlaying) {
      _reported = value.position;
      _sinceReport
        ..reset()
        ..start();
    }
    if (!value.isPlaying) {
      _sinceReport.stop();
      _show(_reported);
    }
  }

  void _readPosition() {
    final value = _video?.value;
    if (value == null || !value.isPlaying) return;
    // A stalled player must not let the joints run ahead of the picture.
    final ahead = math.min(_sinceReport.elapsedMilliseconds, 600);
    _show(_reported + Duration(milliseconds: ahead));
  }

  void _show(Duration position) {
    if (_frame.value == position) return;
    _frame.value = position;
    final track = _track;
    if (track != null) widget.onPosition?.call(position, track.at(position));
  }

  // Blue tones by brightness: shadows go navy and highlights stay white.
  static const ColorFilter _tone = ColorFilter.matrix(<double>[
    0.34, 0.60, 0.12, 0, -34, //
    0.29, 0.62, 0.13, 0, -8, //
    0.18, 0.52, 0.22, 0, 62, //
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final video = _video;
    final track = _track;
    if (video != null) {
      return LayoutBuilder(
        builder: (context, box) {
          final placed = placeClip(
            box.biggest,
            video.value.aspectRatio,
            track,
            active: widget.exercise.activeLandmarks,
          );
          return ClipRect(
            child: Stack(
              children: [
                Positioned.fromRect(
                  rect: placed,
                  child: ColorFiltered(
                    colorFilter: _tone,
                    child: VideoPlayer(video),
                  ),
                ),
                if (track != null && widget.showTracking)
                  Positioned.fromRect(
                    rect: placed,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _TrackPainter(
                          track: track,
                          frame: _frame,
                          emphasized: widget.exercise.activeLandmarks,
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
    final loop = _loop;
    if (loop == null) return const SizedBox.expand();
    return MotionDemonstrationView(
      loop: loop,
      playing: widget.playing,
      onDark: widget.onDark,
    );
  }
}

/// Where a clip of [aspect] goes to cover [box] with the person in the middle.
///
/// A box that is too low for the whole body shows the [active] joints, which do
/// the work, and always the whole head.
@visibleForTesting
Rect placeClip(
  Size box,
  double aspect,
  MotionClipTrack? track, {
  required Set<int> active,
}) {
  if (box.isEmpty) return Rect.zero;
  final cover = box.width / box.height > aspect
      ? Size(box.width, box.width / aspect)
      : Size(box.height * aspect, box.height);
  final body = track?.bounds ?? const Rect.fromLTRB(0.5, 0.5, 0.5, 0.5);
  final left = box.width / 2 - body.center.dx * cover.width;
  var top = (box.height - cover.height) / 2;
  if (track != null) {
    final fits = body.height * cover.height <= box.height;
    final middle = (fits ? body : track.boundsOf(active)).center.dy;
    top = math.max(
      box.height / 2 - middle * cover.height,
      0.06 * box.height - track.headTop * cover.height,
    );
  }
  return Offset(
        left.clamp(box.width - cover.width, 0.0),
        top.clamp(box.height - cover.height, 0.0),
      ) &
      cover;
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.track,
    required this.frame,
    required this.emphasized,
  }) : super(repaint: frame);

  final MotionClipTrack track;
  final ValueNotifier<Duration> frame;
  final Set<int> emphasized;

  @override
  void paint(Canvas canvas, Size size) {
    final joints = track
        .at(frame.value)
        .map(
          (index, point) => MapEntry(
            index,
            Offset(point.dx * size.width, point.dy * size.height),
          ),
        );
    final shoulders = (joints[11]! - joints[12]!).distance;
    paintTrackedBody(
      canvas,
      joints,
      unit: math.max(shoulders, size.height * 0.14),
      emphasized: emphasized,
    );
  }

  @override
  bool shouldRepaint(_TrackPainter oldDelegate) =>
      oldDelegate.track != track || oldDelegate.emphasized != emphasized;
}
