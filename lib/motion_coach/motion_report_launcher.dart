import 'dart:async';
import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:motion_engine/motion_engine.dart' show RecordingBreak;

import '../services/app_logger.dart';
import '../utils/orphaned_recording_sweep.dart';
import '../utils/temporary_folders.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_modal.dart';
import 'motion_coach_consent.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_report_controller.dart';
import 'motion_report_screen.dart';
import 'motion_report_source_sheet.dart';
import 'motion_report_tools.dart';
import 'motion_routine_results_screen.dart';
import 'motion_session_history.dart';
import 'motion_video_analyzer.dart';

/// Analyze a recording and show the report. Completes when the person leaves
/// the report.
///
/// The call takes ownership of a recording made by the coach: the file is
/// deleted when the report closes. An empty [videoPath] means that nothing
/// was recorded, and the report then comes from [liveSamples].
/// [breaks] says where the session stopped, on their clock. [count] is what the
/// live session counted and saved, and the report takes its place.
Future<void> openRecordingReport(
  BuildContext context, {
  required MotionExerciseDefinition exercise,
  required String videoPath,
  required MotionVideoSource source,
  bool replaceRoute = false,
  List<MotionPoseSample>? liveSamples,
  List<RecordingBreak> breaks = const <RecordingBreak>[],
  MotionSessionRecord? count,
  MotionReferenceLibrary? library,
  MotionSessionHistory? history,
}) => _open(
  context,
  MotionReportRequest(
    exercise: exercise,
    videoPath: videoPath,
    source: source,
    deleteWhenDone: source == MotionVideoSource.inAppFrontCamera,
    liveSamples: liveSamples,
    breaks: breaks,
    count: count,
  ),
  replaceRoute: replaceRoute,
  library: library,
  history: history,
);

/// Let the person choose or film a video of [exercise], then show the report
/// on it.
Future<void> pickVideoForReport(
  BuildContext context,
  MotionExerciseDefinition exercise, {
  MotionReferenceLibrary? library,
  MotionSessionHistory? history,
}) async {
  if (!await ensureMotionCoachConsent(context)) return;
  MotionReportExit? exit = MotionReportExit.chooseAnother;
  while (exit == MotionReportExit.chooseAnother) {
    if (!context.mounted) return;
    final ImageSource? from = await showVideoSourceSheet(context, exercise);
    if (from == null || !context.mounted) return;
    final String? path;
    try {
      path = await MotionReportTools.shared.pickVideo(from);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('No video could be picked', error, stackTrace);
      if (context.mounted) await _explainPickerError(context, from, error);
      return;
    }
    if (from == ImageSource.camera) {
      // The system camera keeps its own file, also after "Cancel".
      unawaited(
        sweepOrphanedRecordings(keeping: path).catchError((Object _) => 0),
      );
    }
    // Closing the picker leads back to the page the person came from.
    if (path == null) return;
    final bool copied = await isAppCopy(path);
    if (!context.mounted) {
      if (copied) await deleteReportVideo(path);
      return;
    }
    exit = await _open(
      context,
      MotionReportRequest(
        exercise: exercise,
        videoPath: path,
        source: MotionVideoSource.other,
        recordedNow: from == ImageSource.camera,
        deleteWhenDone: copied,
      ),
      library: library,
      history: history,
    );
  }
}

/// Show an earlier session: its written report, or its scores when it was a
/// routine or was stored before reports were kept. Completes when the person
/// leaves, and the session may be deleted by then.
Future<void> openStoredSession(
  BuildContext context,
  MotionSessionRecord record, {
  MotionSessionHistory? history,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => record.report == null
        ? MotionRoutineResultsScreen(
            title: record.routineName,
            record: record,
            history: history,
            isEarlier: true,
          )
        : StoredMotionReportScreen(
            record: record,
            history: history ?? MotionSessionHistory.shared,
          ),
  ),
);

Future<MotionReportExit?> _open(
  BuildContext context,
  MotionReportRequest request, {
  bool replaceRoute = false,
  MotionReferenceLibrary? library,
  MotionSessionHistory? history,
}) {
  final Route<MotionReportExit> route = MaterialPageRoute<MotionReportExit>(
    builder: (_) => MotionReportScreen(
      request: request,
      library: library,
      history: history,
    ),
  );
  final NavigatorState navigator = Navigator.of(context);
  return replaceRoute
      ? navigator.pushReplacement<MotionReportExit, void>(route)
      : navigator.push(route);
}

/// Whether [path] is a temporary copy that the app made.
///
/// The system pickers hand over a copy in the app's temporary folder, and
/// the original stays in the library. Anything outside those folders could
/// be the original, so it is never deleted.
Future<bool> isAppCopy(String path) async {
  try {
    final String file = await File(path).resolveSymbolicLinks();
    for (final Directory folder in await temporaryFolders()) {
      if (!await folder.exists()) continue;
      final String root = await folder.resolveSymbolicLinks();
      if (file.startsWith('$root${Platform.pathSeparator}')) return true;
    }
  } on Object {
    // An address that is no local file is not the app's to delete.
  }
  return false;
}

Future<void> _explainPickerError(
  BuildContext context,
  ImageSource from,
  Object error,
) async {
  final String code = error is PlatformException ? error.code : '';
  final bool restricted = code.contains('access_restricted');
  final bool denied = restricted || code.contains('access_denied');
  final bool camera = from == ImageSource.camera;
  final bool missing = code == 'no_available_camera';
  if (!denied) {
    final (String title, String body) = missing
        ? (
            'No camera found',
            "This device doesn't have a camera that ParkiWell can use. You can "
                'choose a video you already have.',
          )
        : camera
        ? (
            "Couldn't open the camera",
            'Try again, or choose a video you already have.',
          )
        : ("Couldn't open the video", 'Try again, or choose another video.');
    await showAppDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }
  final bool? settings = await showChoiceDialog<bool>(
    context,
    title: camera
        ? 'Camera access is turned off'
        : 'Photo access is turned off',
    message: restricted
        ? 'A restriction on this device, such as Screen Time, blocks access. '
              'Change it in your device settings, or ask the person who manages '
              'the device.'
        : 'Allow ${camera ? 'camera' : 'photo'} access for ParkiWell in '
              'your device settings, then try again.',
    primary: const DialogChoice<bool>('Open device settings', true),
    cancelLabel: 'Not now',
  );
  if (settings == true) await AppSettings.openAppSettings();
}
