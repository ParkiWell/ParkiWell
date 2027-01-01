import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../singleton.dart';
import '../utils/session_wakelock.dart';
import 'recovery_data.dart';
import 'session_player.dart';

/// Plays the speech video [videoId].
class SpeechAudio extends StatefulWidget {
  const SpeechAudio({super.key, required this.videoId});

  /// A key of the speech catalog.
  final String videoId;

  @override
  State<SpeechAudio> createState() => _SpeechAudioState();
}

class _SpeechAudioState extends State<SpeechAudio> {
  final singleton = Singleton();
  WebViewController? _webViewController;
  late final String _catalogId = widget.videoId;
  String? _videoId;
  bool _isVideoLoading = false;

  @override
  void initState() {
    super.initState();
    // The screen stays awake during a guided session. A user with impaired
    // fine motor control cannot quickly wake a locked device during a set.
    unawaited(acquireSessionWakelock());
    _videoId = singleton.normalizeYouTubeVideoId(_catalogId);
    _loadPlayer();
  }

  void _loadPlayer() {
    final videoId = _videoId;
    if (videoId == null || kIsWeb) return;
    _isVideoLoading = true;
    _webViewController = createSessionPlayer(
      videoId,
      onLoading: (isLoading) {
        if (mounted) setState(() => _isVideoLoading = isLoading);
      },
      onFailed: () {
        if (mounted) setState(() => _webViewController = null);
      },
    );
  }

  @override
  void dispose() {
    unawaited(releaseSessionWakelock());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = singleton.speeches[_catalogId];
    if (data == null) {
      return const SessionUnavailablePage(kind: PracticeKind.speech);
    }
    final videoId = _videoId;
    return SessionPlayerPage(
      session: GuidedSession.fromCatalog(_catalogId, PracticeKind.speech, data),
      controller: _webViewController,
      isLoading: _isVideoLoading,
      onRetry: () => setState(_loadPlayer),
      youtubeUrl: videoId == null
          ? null
          : 'https://www.youtube.com/watch?v=$videoId',
      onLog: (completedAt) async {
        if (videoId == null) throw StateError('Invalid speech session link');
        final saved = await singleton.recordSpeechExerciseSession(
          videoId,
          completedAt: completedAt,
        );
        return saved?.count ?? 0;
      },
    );
  }
}
