import 'dart:async';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../singleton.dart';
import '../utils/session_wakelock.dart';
import 'motion_pose_bridge.dart';
import 'motion_analysis.dart';
import 'motion_coach_session.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_report_tools.dart';
import 'motion_session_history.dart';
import 'motion_video_analyzer.dart';

/// One video to report on, and what may happen to its file.
class MotionReportRequest {
  const MotionReportRequest({
    required this.exercise,
    required this.videoPath,
    required this.source,
    this.recordedNow = true,
    this.deleteWhenDone = false,
    this.liveSamples,
  });

  final MotionExerciseDefinition exercise;

  /// Empty when the session could not record. The report then comes from
  /// [liveSamples].
  final String videoPath;
  final MotionVideoSource source;

  /// Whether the video was filmed just now. Such a session counts toward the
  /// weekly goal, and an older video from the library does not.
  final bool recordedNow;

  /// Whether the file belongs to the app and goes away with the report.
  final bool deleteWhenDone;

  /// Poses measured while recording, for a file that cannot be analysed.
  final List<MotionPoseSample>? liveSamples;

  bool get hasVideo => videoPath.isNotEmpty;

  /// Whether the live session made this recording.
  bool get fromCoach => source == MotionVideoSource.inAppFrontCamera;
}

sealed class MotionReportState {
  const MotionReportState();
}

class MotionReportWorking extends MotionReportState {
  const MotionReportWorking({required this.comparing});

  /// False while the video is read, and true while the movement is compared.
  final bool comparing;
}

class MotionReportFailed extends MotionReportState {
  const MotionReportFailed(this.failure);

  final MotionVideoFailure failure;
}

class MotionReportReady extends MotionReportState {
  const MotionReportReady({
    required this.exercise,
    required this.result,
    required this.report,
    required this.video,
    required this.framingProblem,
  });

  /// The exercise the movement was compared with.
  final MotionExerciseDefinition exercise;
  final MotionAnalysisResult result;
  final SessionReport report;

  /// Null when the file could not be read and live poses were used instead.
  final MotionVideoAnalysis? video;
  final MotionFramingStatus? framingProblem;
}

/// Turns one video into a report, saves the result once, and removes the
/// file at the end when the app owns it.
class MotionReportController extends ChangeNotifier {
  MotionReportController({
    required this.request,
    required MotionReportTools tools,
    MotionReferenceLibrary? library,
    MotionSessionHistory? history,
    this.onSessionLogged,
  }) : _tools = tools,
       library = library ?? MotionReferenceLibrary.shared,
       history = history ?? MotionSessionHistory.shared;

  final MotionReportRequest request;
  final MotionReportTools _tools;
  final MotionReferenceLibrary library;
  final MotionSessionHistory history;

  /// Replaces the weekly goal entry and account backup in tests.
  final Future<void> Function(MotionSessionRecord record)? onSessionLogged;

  /// Share of the video that has been read, from 0 to 1.
  final ValueNotifier<double> progress = ValueNotifier<double>(0);

  MotionReportState _state = const MotionReportWorking(comparing: false);
  MotionReportState get state => _state;

  /// The stored result, or null when nothing was measured.
  MotionSessionRecord? get record => _record;
  MotionSessionRecord? _record;

  /// Whether [record] is in the history on this device.
  bool get isSaved => _saved;
  bool _saved = false;

  List<MotionPoseSample> _samples = const <MotionPoseSample>[];
  MotionVideoAnalysis? _video;
  StreamSubscription<MotionVideoAnalysisEvent>? _reading;
  bool _awake = false;
  bool _disposed = false;

  void start() {
    if (!request.hasVideo) {
      _useLiveSamples(MotionVideoFailure.unreadableFile);
      return;
    }
    _setAwake(true);
    progress.value = 0;
    _emit(const MotionReportWorking(comparing: false));
    unawaited(_reading?.cancel());
    _reading = _tools
        .readVideo(request.videoPath, request.source)
        .listen(_onEvent, onError: _onReadError);
  }

  void _onEvent(MotionVideoAnalysisEvent event) {
    switch (event) {
      case MotionVideoAnalysisProgress(:final double fraction):
        progress.value = fraction;
      case MotionVideoAnalysisCompleted(:final MotionVideoAnalysis analysis):
        _video = analysis;
        _samples = analysis.samples;
        unawaited(compareWith(request.exercise));
    }
  }

  void _onReadError(Object error, StackTrace stackTrace) {
    if (_disposed) return;
    AppLogger().warning('Video could not be analysed', error, stackTrace);
    _useLiveSamples(
      error is MotionVideoAnalysisException
          ? error.failure
          : MotionVideoFailure.modelFailed,
    );
  }

  /// Report on the poses measured during the session, or show [failure] when
  /// there are none.
  void _useLiveSamples(MotionVideoFailure failure) {
    final List<MotionPoseSample>? live = request.liveSamples;
    if (live != null && live.isNotEmpty) {
      _samples = live;
      unawaited(compareWith(request.exercise));
      return;
    }
    _setAwake(false);
    _emit(MotionReportFailed(failure));
  }

  /// The body at [atMs] of the recording: 33 landmarks in pixels, or null
  /// when nobody was found around that moment.
  List<Offset>? poseAt(int atMs) {
    MotionPoseSample? nearest;
    int distance = 250;
    for (final MotionPoseSample sample in _samples) {
      final int gap = (sample.detection.timestampMs - atMs).abs();
      if (gap < distance &&
          sample.detection.normalizedLandmarks?.length == 33) {
        nearest = sample;
        distance = gap;
      }
    }
    final MotionPoseSample? found = nearest;
    return found == null
        ? null
        : <Offset>[
            for (final MotionPoseLandmark mark
                in found.detection.normalizedLandmarks!)
              Offset(mark.x * found.frameWidth, mark.y * found.frameHeight),
          ];
  }

  /// Compare the movement that was read with [exercise].
  Future<void> compareWith(MotionExerciseDefinition exercise) async {
    _setAwake(true);
    _emit(const MotionReportWorking(comparing: true));
    try {
      final MotionVideoAnalysis measured = _video ?? _liveAnalysis();
      final MotionAnalysisResult result = await _tools.measure.analyze(
        frames: measured.framesFor(exercise.engineSpec),
        width: measured.width,
        height: measured.height,
        template: await library.templateFor(exercise.exerciseId),
      );
      await _loadGuidePoses();
      if (_disposed) return;
      await _save(exercise, result);
      if (_disposed) return;
      _emit(
        MotionReportReady(
          exercise: exercise,
          result: result,
          report: result.report!,
          video: _video,
          framingProblem: measured.framingProblemFor(exercise.engineSpec),
        ),
      );
    } on Object catch (error, stackTrace) {
      if (_disposed) return;
      AppLogger().error('Movement comparison failed', error, stackTrace);
      _emit(const MotionReportFailed(MotionVideoFailure.modelFailed));
    } finally {
      _setAwake(false);
    }
  }

  /// The guide poses only add a picture, so the report is complete without
  /// them.
  Future<void> _loadGuidePoses() async {
    try {
      await library.loadGuidePoses();
    } on Object catch (error, stackTrace) {
      AppLogger().error('Guide poses did not load', error, stackTrace);
    }
  }

  MotionVideoAnalysis _liveAnalysis() {
    final Duration length = Duration(
      milliseconds:
          _samples.last.detection.timestampMs -
          _samples.first.detection.timestampMs,
    );
    return MotionVideoAnalysis(
      samples: _samples,
      width: _samples.last.frameWidth,
      height: _samples.last.frameHeight,
      duration: length,
      sourceDuration: length,
      trimmed: false,
      otherPeopleVisible: false,
    );
  }

  /// Store a measured result. A result that supports no feedback is shown and
  /// not kept, and a second comparison of the same video adds no session.
  Future<void> _save(
    MotionExerciseDefinition exercise,
    MotionAnalysisResult result,
  ) async {
    final SessionReport report = result.report!;
    if (_record != null || !report.hasMeasurements) return;
    final MotionSessionRecord record = _record =
        MotionSessionRecord.fromMotionCheck(
          exerciseId: exercise.exerciseId,
          exerciseTitle: exercise.shortTitle,
          completedAt: DateTime.now(),
          assessed: true,
          coverage: result.coverage,
          targetRepetitions: exercise.minimumRecordingRepetitions,
          engineVersion: motionCoachEngineVersion,
          report: report,
          repetitions: <MotionSessionRep>[
            for (final RepetitionComparison rep
                in result.comparison!.repetitions)
              MotionSessionRep(
                index: rep.index,
                side: rep.side,
                romDeg: rep.romDeg,
                romPctOfReference: 100 * rep.rangeRatio,
                tempoSeconds: rep.durationS,
                overallScore: rep.score.overall,
              ),
          ],
        );
    await _write(record);
    if (!_disposed) unawaited(_log(record));
  }

  Future<void> _write(MotionSessionRecord record) async {
    try {
      await history.add(record);
      if (_disposed && _state is MotionReportWorking) {
        // The person canceled while the result was being written, and was told
        // that there would be no report.
        await history.removeById(record.id);
        return;
      }
      _saved = true;
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Report could not be saved', error, stackTrace);
      return;
    }
    // Backup runs in the background and honors the person's backup setting.
    if (onSessionLogged == null) {
      unawaited(
        Singleton().queueMotionSessionSync(
          record: record,
          evaluation: const <String, Object?>{},
        ),
      );
    }
  }

  /// Count the session toward the weekly goal. The report does not wait for
  /// this, because the write can be slow.
  Future<void> _log(MotionSessionRecord record) async {
    try {
      if (onSessionLogged case final log?) {
        await log(record);
      } else if (request.recordedNow) {
        await Singleton().recordMotionCoachSession(
          recordId: record.id,
          routineId: record.routineId,
          title: 'Motion coach: ${record.routineName}',
          completedAt: record.completedAt,
        );
      }
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Recovery tracking log failed', error, stackTrace);
    }
  }

  /// Save again after the first attempt failed. Returns whether it worked.
  Future<bool> retrySave() async {
    final MotionSessionRecord? record = _record;
    if (record == null) return false;
    if (!_saved) await _write(record);
    if (!_disposed) notifyListeners();
    return _saved;
  }

  void _setAwake(bool value) {
    if (_awake == value) return;
    _awake = value;
    unawaited(value ? acquireSessionWakelock() : releaseSessionWakelock());
  }

  void _emit(MotionReportState state) {
    if (_disposed) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _setAwake(false);
    unawaited(_reading?.cancel());
    if (request.deleteWhenDone && request.hasVideo) {
      unawaited(deleteReportVideo(request.videoPath));
    }
    progress.dispose();
    super.dispose();
  }
}

/// Remove one of the app's own video files.
Future<void> deleteReportVideo(String path) async {
  try {
    final File file = File(path);
    if (await file.exists()) await file.delete();
  } on Object catch (error, stackTrace) {
    // The startup sweep removes what is left behind.
    AppLogger().warning('Recording could not be deleted', error, stackTrace);
  }
}

/// Remove a stored result from this device and from account backup.
Future<void> deleteStoredReport(
  MotionSessionRecord record,
  MotionSessionHistory history,
) async {
  if (!identical(history, MotionSessionHistory.shared)) {
    await history.removeById(record.id);
    return;
  }
  await Singleton().deleteMotionSession(record.id);
}
