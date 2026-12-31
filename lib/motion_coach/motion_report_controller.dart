import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:uuid/uuid.dart';

import '../services/app_logger.dart';
import '../singleton.dart';
import '../utils/orphaned_recording_sweep.dart';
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
    this.breaks = const <RecordingBreak>[],
    this.count,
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

  /// Where the session stopped, on the clock of [liveSamples].
  final List<RecordingBreak> breaks;

  /// What the live session counted, or null for a video. The session has saved
  /// it already, unless it is without a repetition. The report takes its place,
  /// and it stays when the report cannot measure anything.
  final MotionSessionRecord? count;

  int get countedRepetitions => count?.completedRepetitions ?? 0;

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
    required this.hiddenPart,
  });

  /// The exercise the movement was compared with.
  final MotionExerciseDefinition exercise;
  final MotionAnalysisResult result;
  final SessionReport report;

  /// Null when the file could not be read and live poses were used instead.
  final MotionVideoAnalysis? video;
  final MotionFramingStatus? framingProblem;

  /// The part of the body that was out of view most often, when framing was the
  /// problem.
  final MotionBodyPart? hiddenPart;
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
       history = history ?? MotionSessionHistory.shared {
    if (_ownsVideo) holdRecording(request.videoPath);
  }

  final MotionReportRequest request;
  bool get _ownsVideo => request.deleteWhenDone && request.hasVideo;
  final MotionReportTools _tools;
  final MotionReferenceLibrary library;
  final MotionSessionHistory history;

  /// Replaces the weekly goal entry and account backup in tests.
  final Future<void> Function(MotionSessionRecord record)? onSessionLogged;

  /// Share of the video that has been read, from 0 to 1.
  final ValueNotifier<double> progress = ValueNotifier<double>(0);

  MotionReportState _state = const MotionReportWorking(comparing: false);
  MotionReportState get state => _state;

  /// The stored session, or null when nothing was counted or measured.
  MotionSessionRecord? get record => _record;
  late MotionSessionRecord? _record = _keptCount;

  /// The count that the session saved.
  MotionSessionRecord? get _keptCount =>
      request.countedRepetitions == 0 ? null : request.count;

  /// A report takes the place of the count that was stored before it.
  late final String _id = request.count?.id ?? const Uuid().v4();
  late final DateTime _completedAt =
      request.count?.completedAt ?? DateTime.now();

  /// Whether [record] is in the history on this device. A report is not while
  /// the history still has the count before it.
  bool get isSaved {
    final MotionSessionRecord? stored = history.byId(_id);
    return stored != null &&
        (stored.report == null) == (_record?.report == null);
  }

  late bool _logged = _keptCount != null;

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

  /// The body [ms] after the first frame, which is how the engine counts time:
  /// 33 landmarks in pixels, or null when nobody was found around that moment.
  List<Offset>? poseAt(int ms) {
    if (_samples.isEmpty) return null;
    final int atMs = _samples.first.detection.timestampMs + ms;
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
        frames: measured.frames,
        template: await library.templateFor(exercise.exerciseId),
        usualRomDeg: await _usualRange(exercise.exerciseId),
        breaks: _breaks,
      );
      await _save(exercise, result);
      if (_disposed) return;
      final MotionFramingStatus? framing = measured.framingProblemFor(
        exercise.engineSpec,
      );
      _emit(
        MotionReportReady(
          exercise: exercise,
          result: result,
          report: result.report,
          video: _video,
          framingProblem: framing,
          hiddenPart:
              framing == MotionFramingStatus.showMoreBody ||
                  framing == MotionFramingStatus.showLowerBody
              ? measured.hiddenPartFor(exercise.engineSpec)
              : null,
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

  /// The range from earlier sessions. The report is complete without it.
  Future<double?> _usualRange(String exerciseId) async {
    try {
      if (!history.isLoaded) await history.load();
      return usualRangeOf(exerciseId, history.entries);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Earlier sessions did not load', error, stackTrace);
      return null;
    }
  }

  /// How far a place in the video can be from the same place in the live
  /// samples. Holding a recording and going on with it takes the phone a
  /// moment that the live session does not see.
  static const int _driftMs = 400;

  /// The breaks of the session on the clock of what was measured. Without them
  /// a movement that a pause cut short would count here and not on the screen.
  List<RecordingBreak> get _breaks {
    final MotionVideoAnalysis? video = _video;
    final List<MotionPoseSample>? live = request.liveSamples;
    if (video == null || live == null || live.isEmpty) return request.breaks;
    final int offsetMs =
        (video.samples.firstOrNull?.detection.timestampMs ?? 0) -
        live.first.detection.timestampMs;
    return <RecordingBreak>[
      for (final (int index, RecordingBreak stop) in request.breaks.indexed)
        (
          afterMs: stop.afterMs + offsetMs - _driftMs,
          // Every earlier break has added its own moment.
          untilMs: stop.untilMs + offsetMs + _driftMs * (index + 1),
        ),
    ];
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

  /// Store the session once. A second comparison of the same video adds
  /// nothing, unless the first one could measure nothing.
  Future<void> _save(
    MotionExerciseDefinition exercise,
    MotionAnalysisResult result,
  ) async {
    final SessionReport report = result.report;
    if (!report.hasMeasurements) {
      await _explainCount(result);
      return;
    }
    if (_record?.report != null) return;
    final List<MotionSessionRep> repetitions = <MotionSessionRep>[
      for (final RepetitionComparison rep in result.comparison.repetitions)
        MotionSessionRep(
          index: rep.index,
          side: rep.side,
          romDeg: rep.romDeg,
          romPctOfReference: 100 * rep.rangeRatio,
          tempoSeconds: rep.durationS,
          overallScore: rep.score.overall,
        ),
    ];
    final MotionSessionRecord record = _recordOf(
      exercise,
      report: report,
      repetitions: repetitions,
      counted: result.comparison.countedRepetitions,
      reasonCodes: result.reasonCodes,
      coverage: result.coverage,
    );
    _record = record;
    await _write(record);
    if (_disposed && _state is MotionReportWorking) {
      // The person canceled while the result was being written, and was told
      // that there would be no report.
      await _withdraw(record);
      return;
    }
    if (!_disposed) unawaited(_log(record));
  }

  /// Puts the count back in place of [record], or leaves nothing without one.
  Future<void> _withdraw(MotionSessionRecord record) async {
    _record = _keptCount;
    if (_record case final MotionSessionRecord count) {
      await _write(count);
      return;
    }
    try {
      await history.removeById(record.id);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Report could not be removed', error, stackTrace);
    }
  }

  /// Adds to a count without a report why the first analysis measured nothing.
  Future<void> _explainCount(MotionAnalysisResult result) async {
    final MotionSessionRecord? count = _record;
    if (count == null ||
        count.report != null ||
        result.reasonCodes.isEmpty ||
        count.steps.single.reasonCodes.isNotEmpty) {
      return;
    }
    await _write(
      _record = _recordOf(
        request.exercise,
        reasonCodes: result.reasonCodes,
        coverage: result.coverage,
      ),
    );
  }

  MotionSessionRecord _recordOf(
    MotionExerciseDefinition exercise, {
    required List<String> reasonCodes,
    required double coverage,
    SessionReport? report,
    List<MotionSessionRep> repetitions = const <MotionSessionRep>[],
    int counted = 0,
  }) {
    // The recording can show a repetition that the live session missed.
    final int completed = math.max(request.countedRepetitions, counted);
    return MotionSessionRecord.fromMotionCheck(
      id: _id,
      exerciseId: exercise.exerciseId,
      exerciseTitle: exercise.shortTitle,
      completedAt: _completedAt,
      isDateKnown: request.recordedNow,
      assessed: repetitions.isNotEmpty,
      coverage: coverage,
      completedRepetitions: completed,
      targetRepetitions: request.fromCoach
          ? exercise.maximumRecordingRepetitions
          : exercise.minimumRecordingRepetitions,
      // A video has no plan that could be left early.
      status:
          !request.fromCoach ||
              completed >= exercise.minimumRecordingRepetitions
          ? MotionStepStatus.completed
          : request.count?.steps.single.status ?? MotionStepStatus.timeLimit,
      engineVersion: motionCoachEngineVersion,
      reasonCodes: reasonCodes,
      report: report,
      repetitions: repetitions,
    );
  }

  Future<void> _write(MotionSessionRecord record) async {
    try {
      await history.put(record);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Report could not be saved', error, stackTrace);
      return;
    }
    // Backup runs in the background and honors the person's backup setting.
    // A canceled report is withdrawn, so it is not sent.
    if (onSessionLogged == null && !(_disposed && record.report != null)) {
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
    if (_logged) return;
    _logged = true;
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
    if (!isSaved) await _write(record);
    if (!_disposed) notifyListeners();
    return isSaved;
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
    if (_ownsVideo) {
      releaseRecording(request.videoPath);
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
