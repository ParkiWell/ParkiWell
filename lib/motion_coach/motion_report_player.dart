import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

/// One silent video that the report can control.
abstract class MotionReportPlayer extends ChangeNotifier {
  /// Load the video. Throws when it cannot be played.
  Future<void> open();

  double get aspectRatio;
  Duration get duration;

  /// The last position the platform reported.
  Duration get position;
  bool get isPlaying;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);

  /// The moving picture, without controls.
  Widget buildPicture();
}

/// Plays a file, an Android `content://` address, or a bundled asset.
class VideoFilePlayer extends MotionReportPlayer {
  VideoFilePlayer(String path, {required bool isAsset}) {
    final VideoPlayerOptions options = VideoPlayerOptions(mixWithOthers: true);
    _controller =
        (isAsset
              ? VideoPlayerController.asset(path, videoPlayerOptions: options)
              : path.startsWith('content://')
              ? VideoPlayerController.contentUri(
                  Uri.parse(path),
                  videoPlayerOptions: options,
                )
              : VideoPlayerController.file(
                  File(path),
                  videoPlayerOptions: options,
                ))
          ..addListener(notifyListeners);
    _loops = isAsset;
  }

  late final VideoPlayerController _controller;
  late final bool _loops;

  @override
  Future<void> open() async {
    await _controller.initialize();
    await _controller.setVolume(0);
    await _controller.setLooping(_loops);
  }

  @override
  double get aspectRatio => _controller.value.aspectRatio;

  @override
  Duration get duration => _controller.value.duration;

  @override
  Duration get position => _controller.value.position;

  @override
  bool get isPlaying => _controller.value.isPlaying;

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> seek(Duration position) => _controller.seekTo(position);

  @override
  Future<void> setSpeed(double speed) => _controller.setPlaybackSpeed(speed);

  @override
  Widget buildPicture() => VideoPlayer(_controller);

  @override
  void dispose() {
    _controller
      ..removeListener(notifyListeners)
      ..dispose();
    super.dispose();
  }
}
