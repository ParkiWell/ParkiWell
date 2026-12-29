import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../motion_coach/motion_analysis.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_session_launcher.dart';
import '../services/tutorial_targets.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../utils/session_wakelock.dart';
import '../utils/webview_policy.dart';
import 'exercise_practice_sections.dart';
import 'recovery_data.dart';
import 'session_player.dart';

/// Plays the movement session in [Singleton.currentURL], with the motion
/// check and a private practice recording.
class ExerciseVideo extends StatefulWidget {
  const ExerciseVideo({super.key});

  @override
  State<ExerciseVideo> createState() => _ExerciseVideoState();
}

class _ExerciseVideoState extends State<ExerciseVideo> {
  final singleton = Singleton();
  final ImagePicker _picker = ImagePicker();

  VideoPlayerController? _recordingController;
  WebViewController? _webViewController;
  late final String _catalogId = singleton.currentURL;
  String? _videoId;
  MotionExerciseDefinition? _motionExercise;
  bool _isVideoLoading = true;
  bool _isShowingMotionDemo = false;

  String? _recordedVideoPath;
  bool _isRecordingVideo = false;
  bool _isMotionCoachOpening = false;

  bool get _hasRecording => _recordedVideoPath != null;

  @override
  void initState() {
    super.initState();
    // The screen stays awake during a guided session. A user with impaired
    // fine motor control cannot quickly wake a locked device during a set.
    unawaited(acquireSessionWakelock());
    _videoId = singleton.normalizeYouTubeVideoId(_catalogId);
    _motionExercise = motionExerciseForVideo(_videoId);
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
              if (error.isForMainFrame != true) return;
              if (!mounted) return;
              setState(() => _webViewController = null);
            },
          ),
        )
        ..loadRequest(
          _fullSessionEmbedUri(_videoId!),
          headers: youTubeEmbeddedPlayerHeaders,
        );
    } else {
      _isVideoLoading = false;
    }
  }

  Uri _fullSessionEmbedUri(String videoId) {
    // youtube-nocookie serves the same embed player without tracking
    // cookies. Installing this app already discloses a diagnosis, so the
    // viewing signal stays out of ad profiles.
    return Uri.https('www.youtube-nocookie.com', '/embed/$videoId', {
      'playsinline': '1',
      'controls': '1',
      'rel': '0',
    });
  }

  Future<void> _loadGuidedVideo({required bool demoOnly}) async {
    final String? videoId = _videoId;
    if (videoId == null) return;
    final MotionExerciseDefinition? exercise = _motionExercise;
    if (demoOnly && exercise == null) return;
    HapticUtils.lightImpact();
    final WebViewController? controller = _webViewController;
    if (controller == null) {
      if (!demoOnly) return;
      await launchUrl(
        exercise!.videoSegment!.youtubeWatchUri(demoOnly: true),
        mode: LaunchMode.inAppBrowserView,
      );
      return;
    }

    setState(() {
      _isShowingMotionDemo = demoOnly;
      _isVideoLoading = true;
    });
    final Uri uri = demoOnly
        ? exercise!.videoSegment!.youtubeEmbedUri(demoOnly: true)
        : _fullSessionEmbedUri(videoId);
    await controller.loadRequest(uri, headers: youTubeEmbeddedPlayerHeaders);
    if (!mounted) return;
    final BuildContext? playerContext =
        TutorialTargets.exerciseVideoPlayerKey.currentContext;
    if (playerContext != null && playerContext.mounted) {
      await Scrollable.ensureVisible(
        playerContext,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    }
  }

  @override
  void dispose() {
    unawaited(releaseSessionWakelock());
    _recordingController?.dispose();
    unawaited(_deleteRecordingFile(_recordedVideoPath));
    super.dispose();
  }

  Future<void> _setRecording(String path) async {
    final previous = _recordingController;
    final previousPath = _recordedVideoPath;
    final next = VideoPlayerController.file(File(path));
    await next.initialize();
    await next.setLooping(true);

    if (!mounted) {
      await next.dispose();
      if (previousPath != path) {
        await _deleteRecordingFile(path);
      }
      return;
    }

    await previous?.dispose();
    if (previousPath != path) {
      await _deleteRecordingFile(previousPath);
    }
    if (!mounted) {
      await next.dispose();
      await _deleteRecordingFile(path);
      return;
    }
    setState(() {
      _recordedVideoPath = path;
      _recordingController = next;
    });
  }

  Future<void> _recordVideo() async {
    if (_isRecordingVideo) return;

    if (kIsWeb) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Recording preview is available in the iOS and Android app.',
          ),
        ),
      );
      return;
    }

    HapticUtils.mediumImpact();
    setState(() => _isRecordingVideo = true);

    try {
      final video = await _picker.pickVideo(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxDuration: const Duration(minutes: 3),
      );

      if (video == null) return;

      await _setRecording(video.path);
      if (!mounted) return;

      HapticUtils.success();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recording captured successfully.')),
      );
    } catch (e) {
      if (!mounted) return;
      HapticUtils.error();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recording failed. Please try again.')),
      );
    } finally {
      if (mounted) {
        setState(() => _isRecordingVideo = false);
      }
    }
  }

  Future<void> _clearRecording() async {
    HapticUtils.lightImpact();
    final controller = _recordingController;
    final path = _recordedVideoPath;
    setState(() {
      _recordingController = null;
      _recordedVideoPath = null;
    });
    await controller?.dispose();
    await _deleteRecordingFile(path);
  }

  Future<void> _deleteRecordingFile(String? path) async {
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> _openMotionCoach() async {
    final MotionExerciseDefinition? exercise = _motionExercise;
    if (_isMotionCoachOpening || exercise == null) return;
    HapticUtils.mediumImpact();
    setState(() => _isMotionCoachOpening = true);
    try {
      await startMotionExercise(context, exercise);
    } finally {
      if (mounted) setState(() => _isMotionCoachOpening = false);
    }
  }

  Future<int> _recordSession(DateTime completedAt) async {
    final videoId = _videoId;
    if (videoId == null) throw StateError('Invalid exercise link');
    return singleton.recordPhysicalExerciseSession(
      videoId,
      completedAt: completedAt,
    );
  }

  void _toggleRecording() {
    final controller = _recordingController;
    if (controller == null) return;
    controller.value.isPlaying ? controller.pause() : controller.play();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final data = singleton.exercises[_catalogId];
    if (data == null) {
      return const SessionUnavailablePage(kind: PracticeKind.movement);
    }
    final videoId = _videoId;
    final exercise = _motionExercise;
    final segment = exercise?.videoSegment;

    return SessionPlayerPage(
      session: GuidedSession.fromCatalog(
        _catalogId,
        PracticeKind.movement,
        data,
      ),
      controller: _webViewController,
      isLoading: _isVideoLoading,
      youtubeUrl: videoId == null
          ? null
          : 'https://www.youtube.com/watch?v=$videoId',
      onLog: _recordSession,
      playerKey: TutorialTargets.exerciseVideoPlayerKey,
      belowPlayer: _isShowingMotionDemo && segment != null
          ? DemoNotice(
              segment: segment,
              onShowFull: () => unawaited(_loadGuidedVideo(demoOnly: false)),
            )
          : null,
      extras: [
        if (!kIsWeb) ...[
          if (motionCoachAvailable && exercise != null && segment != null)
            MotionCheckSection(
              exercise: exercise,
              segment: segment,
              isOpening: _isMotionCoachOpening,
              isShowingDemo: _isShowingMotionDemo,
              onTry: _openMotionCoach,
              onWatchDemo: () => unawaited(_loadGuidedVideo(demoOnly: true)),
            ),
          PracticeRecordingSection(
            recording: _recordingController,
            hasRecording: _hasRecording,
            isRecording: _isRecordingVideo,
            onRecord: _recordVideo,
            onDelete: () => unawaited(_clearRecording()),
            onTogglePlayback: _toggleRecording,
          ),
        ],
      ],
    );
  }
}
