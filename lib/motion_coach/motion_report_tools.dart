import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'motion_analysis.dart';
import 'motion_report_player.dart';
import 'motion_video_analyzer.dart';

/// Everything the report needs from the platform.
///
/// Screens take an instance, so a test can supply a video, its analysis, and
/// a player without a device.
class MotionReportTools {
  const MotionReportTools({
    this.pickVideo = _pickVideo,
    this.readVideo = _readVideo,
    this.measure = const MotionCoachAnalyzer(),
    this.openPlayer = VideoFilePlayer.new,
    this.shareVideo = _shareVideo,
  });

  /// The instance that the launchers use.
  static MotionReportTools shared = const MotionReportTools();

  @visibleForTesting
  static void resetShared() => shared = const MotionReportTools();

  /// Returns null when the person closes the picker without a video.
  final Future<String?> Function(ImageSource source) pickVideo;

  final Stream<MotionVideoAnalysisEvent> Function(
    String path,
    MotionVideoSource source,
  )
  readVideo;

  final MotionCoachAnalyzer measure;

  final MotionReportPlayer Function(String path, {required bool isAsset})
  openPlayer;

  /// Opens the system share sheet, which also offers to save the video.
  /// Returns whether the person completed it.
  final Future<bool> Function(String path, Rect? origin) shareVideo;
}

final MotionVideoAnalyzer _analyzer = MotionVideoAnalyzer();

Future<String?> _pickVideo(ImageSource source) async =>
    (await ImagePicker().pickVideo(
      source: source,
      maxDuration: MotionVideoAnalyzer.maximumDuration,
    ))?.path;

Stream<MotionVideoAnalysisEvent> _readVideo(
  String path,
  MotionVideoSource source,
) => _analyzer.analyze(path, source: source);

Future<bool> _shareVideo(String path, Rect? origin) async {
  final ShareResult result = await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[XFile(path, mimeType: _mimeTypeOf(path))],
      sharePositionOrigin: origin,
    ),
  );
  return result.status == ShareResultStatus.success;
}

String _mimeTypeOf(String path) =>
    path.toLowerCase().endsWith('.mov') ? 'video/quicktime' : 'video/mp4';
