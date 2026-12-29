import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

const String _voiceDirectory = 'assets/motion/voice';

/// Reads which recording says which sentence. The keys are exact sentences and
/// the values are asset paths. `scripts/build-coach-voice.py` writes the file.
Future<Map<String, String>> loadVoiceClips([AssetBundle? bundle]) async {
  final Object? manifest = jsonDecode(
    await (bundle ?? rootBundle).loadString('$_voiceDirectory/manifest.json'),
  );
  final Map<String, Object?> clips =
      (manifest! as Map<String, Object?>)['clips']! as Map<String, Object?>;
  return clips.map(
    (String sentence, Object? file) =>
        MapEntry<String, String>(sentence, '$_voiceDirectory/$file'),
  );
}

/// Plays one recording at a time. A new one takes the place of the last.
///
/// The players mix with other audio, like the silent guide clips do, so
/// someone's music keeps playing under the coach.
class MotionClipPlayer {
  MotionClipPlayer({this.openAsset = _openAsset});

  final VideoPlayerController Function(String asset) openAsset;
  VideoPlayerController? _current;
  Completer<void>? _ended;

  /// Completes when the clip that plays now ends or something replaces it, and
  /// at once when nothing plays.
  Future<void> get finished async {
    final Duration? length = _current?.value.duration;
    if (length == null) return;
    // A phone call can hold a clip forever, and the coach must go on.
    await _ended?.future.timeout(
      length + const Duration(seconds: 1),
      onTimeout: () {},
    );
  }

  static VideoPlayerController _openAsset(String asset) =>
      VideoPlayerController.asset(
        asset,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );

  /// Opens [asset] without a sound. The first clip after launch takes most of
  /// a second to open, which would put the count behind the numbers on screen.
  Future<void> warmUp(String asset) async {
    final VideoPlayerController clip = openAsset(asset);
    try {
      await clip.initialize();
    } on Object {
      // The clip that is needed first reports the problem.
    }
    await _release(clip);
  }

  /// Starts [asset] and returns once it plays or something has replaced it.
  /// Throws when the phone cannot play it.
  Future<void> play(String asset) async {
    final VideoPlayerController clip = openAsset(asset);
    _replace(clip);
    try {
      await clip.initialize();
    } on Object {
      if (_current == clip) stop();
      unawaited(_release(clip));
      rethrow;
    }
    if (_current != clip) {
      unawaited(_release(clip));
      return;
    }
    clip.addListener(() {
      // A finished player still holds a decoder, and phones have few.
      if (_current == clip && clip.value.isCompleted) stop();
    });
    await clip.play();
  }

  void stop() => _replace(null);

  void _replace(VideoPlayerController? next) {
    final VideoPlayerController? previous = _current;
    _current = next;
    _ended?.complete();
    _ended = next == null ? null : Completer<void>();
    // A controller that is disposed while it opens never completes its
    // initialization, so [play] releases such a clip itself.
    if (previous != null && previous.value.isInitialized) {
      unawaited(_release(previous));
    }
  }

  /// Pauses first, because a pause is silent at once and a release may not be.
  static Future<void> _release(VideoPlayerController clip) async {
    try {
      if (clip.value.isInitialized) await clip.pause();
      await clip.dispose();
    } on Object {
      // A player that failed has nothing left to stop.
    }
  }
}
