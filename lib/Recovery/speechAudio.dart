import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../motion_coach/motion_exercise_catalog.dart'
    show youTubeEmbeddedPlayerHeaders;
import '../singleton.dart';
import '../utils/session_wakelock.dart';
import '../utils/webview_policy.dart';
import 'recovery_data.dart';
import 'session_player.dart';

/// Plays the speech session in [Singleton.currentURL].
class SpeechAudio extends StatefulWidget {
  const SpeechAudio({super.key});

  @override
  State<SpeechAudio> createState() => _SpeechAudioState();
}

class _SpeechAudioState extends State<SpeechAudio> {
  final singleton = Singleton();
  WebViewController? _webViewController;
  late final String _catalogId = singleton.currentURL;
  String? _videoId;
  bool _isVideoLoading = true;

  @override
  void initState() {
    super.initState();
    // The screen stays awake during a guided session. A user with impaired
    // fine motor control cannot quickly wake a locked device during a set.
    unawaited(acquireSessionWakelock());
    _videoId = singleton.normalizeYouTubeVideoId(_catalogId);
    if (_videoId != null && !kIsWeb) {
      _webViewController = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: decideEmbedNavigation,
            onPageStarted: (_) {
              if (!mounted) return;
              setState(() => _isVideoLoading = true);
            },
            onPageFinished: (_) {
              if (!mounted) return;
              setState(() => _isVideoLoading = false);
            },
            onWebResourceError: (WebResourceError error) {
              // A failed image or script inside the embed does not mean the
              // player failed. Only a main frame error drops the player.
              if (error.isForMainFrame != true) return;
              if (!mounted) return;
              setState(() => _webViewController = null);
            },
          ),
        )
        // The nocookie embed player avoids YouTube tracking cookies inside
        // a disease-specific app. The player answers a request that has no
        // Referer header with "Error 153", so the headers are required.
        ..loadRequest(
          Uri.https('www.youtube-nocookie.com', '/embed/$_videoId', {
            'playsinline': '1',
            'controls': '1',
            'rel': '0',
          }),
          headers: youTubeEmbeddedPlayerHeaders,
        );
    } else {
      _isVideoLoading = false;
    }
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
      youtubeUrl: videoId == null
          ? null
          : 'https://www.youtube.com/watch?v=$videoId',
      onLog: (completedAt) {
        if (videoId == null) throw StateError('Invalid speech session link');
        return singleton.recordSpeechExerciseSession(
          videoId,
          completedAt: completedAt,
        );
      },
    );
  }
}
