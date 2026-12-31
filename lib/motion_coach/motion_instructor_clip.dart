import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/on_screen.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';

/// The owner of the clips, who asks for credit wherever they play.
const String motionClipSource = 'National Institute on Aging, NIH';
const String motionClipCredit = 'Source: $motionClipSource';

/// A real person doing [exercise], which has to have a clip.
///
/// The clip plays without sound until the person pauses it, and with Reduce
/// Motion only after a tap. It is toned blue so footage from an old broadcast
/// sits with the rest of the app.
///
/// Do not show it while the camera runs. Decoding video would compete with the
/// pose model.
class MotionInstructorClip extends StatefulWidget {
  const MotionInstructorClip({
    super.key,
    required this.exercise,
    this.playing = true,
  });

  final MotionExerciseDefinition exercise;
  final bool playing;

  @override
  State<MotionInstructorClip> createState() => _MotionInstructorClipState();
}

class _MotionInstructorClipState extends State<MotionInstructorClip>
    with OnScreen<MotionInstructorClip> {
  late final VideoPlayerController _video = VideoPlayerController.asset(
    widget.exercise.demoVideoAsset!,
    videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
  );
  bool _isReady = false;
  bool _hasFailed = false;

  /// What the person chose, or null before a choice.
  bool? _choice;

  bool get _isPlaying => _choice ?? !MediaQuery.disableAnimationsOf(context);

  // Blue tones by brightness: shadows go navy and highlights stay white.
  static const ColorFilter _tone = ColorFilter.matrix(<double>[
    0.34, 0.60, 0.12, 0, -34, //
    0.29, 0.62, 0.13, 0, -8, //
    0.18, 0.52, 0.22, 0, 62, //
    0, 0, 0, 1, 0,
  ]);

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _video.initialize();
      await _video.setVolume(0);
      await _video.setLooping(true);
      if (!mounted) return;
      setState(() => _isReady = true);
      _sync();
    } on Object catch (error, stackTrace) {
      AppLogger().warning(
        'Clip for ${widget.exercise.exerciseId} failed to load',
        error,
        stackTrace,
      );
      if (mounted) setState(() => _hasFailed = true);
    }
  }

  void _sync() {
    if (!_isReady) return;
    // The ticker mode is off while another page covers this one.
    final bool play =
        _isPlaying &&
        widget.playing &&
        isOnScreen &&
        TickerMode.valuesOf(context).enabled;
    if (play == _video.value.isPlaying) return;
    unawaited(play ? _video.play() : _video.pause());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(MotionInstructorClip old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void onScreenChanged() => _sync();

  @override
  void dispose() {
    unawaited(_video.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = Theme.of(context).textTheme.bodyLarge;
    if (_hasFailed) return Text("Couldn't open the video.", style: style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Stack(
            alignment: AlignmentDirectional.bottomStart,
            children: <Widget>[
              Semantics(
                image: true,
                label: 'An instructor does ${widget.exercise.shortTitle}',
                child: ColoredBox(
                  color: motionStageBlue,
                  child: AspectRatio(
                    aspectRatio: _isReady ? _video.value.aspectRatio : 1.35,
                    child: _isReady
                        ? ColorFiltered(
                            colorFilter: _tone,
                            child: VideoPlayer(_video),
                          )
                        : null,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpace.s3),
                child: MotionRoundButton(
                  icon: _isPlaying ? AppIcons.pause : AppIcons.play,
                  label: _isPlaying ? 'Pause the video' : 'Play the video',
                  color: motionAction,
                  dimension: AppSpace.control,
                  onPressed: () {
                    setState(() => _choice = !_isPlaying);
                    _sync();
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s2),
        if (widget.exercise.instructorUsesWeights) ...<Widget>[
          Text(
            "The instructor uses weights. You don't need them.",
            style: style,
          ),
          const SizedBox(height: AppSpace.s1),
        ],
        const SourceCredit(motionClipSource),
      ],
    );
  }
}
