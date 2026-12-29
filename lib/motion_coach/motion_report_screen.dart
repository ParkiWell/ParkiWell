import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_reference_library.dart';
import 'motion_report_actions.dart';
import 'motion_report_analyzing.dart';
import 'motion_report_controller.dart';
import 'motion_report_page.dart';
import 'motion_report_playback.dart';
import 'motion_report_player.dart';
import 'motion_report_problem.dart';
import 'motion_report_tools.dart';
import 'motion_report_track.dart';
import 'motion_session_history.dart';
import 'motion_video_analyzer.dart';

/// What the person asked for when the report closed.
enum MotionReportExit { chooseAnother }

/// Checks one video and shows the report on it.
///
/// Leaving the screen stops the check and deletes a recording that belongs
/// to the app.
class MotionReportScreen extends StatefulWidget {
  const MotionReportScreen({
    super.key,
    required this.request,
    this.tools,
    this.library,
    this.history,
    this.onSessionLogged,
  });

  final MotionReportRequest request;
  final MotionReportTools? tools;
  final MotionReferenceLibrary? library;
  final MotionSessionHistory? history;

  /// Replaces the weekly goal entry and account backup in tests.
  final Future<void> Function(MotionSessionRecord record)? onSessionLogged;

  @override
  State<MotionReportScreen> createState() => _MotionReportScreenState();
}

class _MotionReportScreenState extends State<MotionReportScreen>
    with TickerProviderStateMixin {
  /// How often the still picture moves on while the video is read. A seek
  /// decodes a frame, and the pose model needs the phone more.
  static const Duration _stillInterval = Duration(milliseconds: 1500);

  late final MotionReportTools _tools =
      widget.tools ?? MotionReportTools.shared;
  late final MotionReportController _controller = MotionReportController(
    request: widget.request,
    tools: _tools,
    library: widget.library,
    history: widget.history,
    onSessionLogged: widget.onSessionLogged,
  );
  MotionReportPlayer? _player;
  bool _playerFailed = false;
  MotionReportPlayback? _playback;
  MotionReportReady? _playbackFor;
  final Stopwatch _sinceStill = Stopwatch();
  bool _seeking = false;

  @override
  void initState() {
    super.initState();
    _controller
      ..addListener(_onState)
      ..progress.addListener(_moveStill)
      ..start();
    if (widget.request.hasVideo) unawaited(_openPlayer());
  }

  @override
  void dispose() {
    _controller.progress.removeListener(_moveStill);
    _playback?.dispose();
    _player?.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openPlayer() async {
    final MotionReportPlayer player = _tools.openPlayer(
      widget.request.videoPath,
      isAsset: false,
    );
    try {
      await player.open();
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Report video did not open', error, stackTrace);
      player.dispose();
      if (mounted) setState(() => _playerFailed = true);
      return;
    }
    if (!mounted) {
      player.dispose();
      return;
    }
    setState(() => _player = player);
    _preparePlayback();
  }

  void _onState() {
    final MotionReportState state = _controller.state;
    if (state is MotionReportReady && state != _playbackFor) {
      if (state.report.hasMeasurements) HapticUtils.success();
      _preparePlayback();
    }
    setState(() {});
  }

  /// Build the side-by-side player once the report and the video are ready.
  void _preparePlayback() {
    final MotionReportState state = _controller.state;
    final MotionReportPlayer? player = _player;
    if (state is! MotionReportReady ||
        state == _playbackFor ||
        player == null ||
        state.video == null ||
        !state.report.hasMeasurements) {
      return;
    }
    _playback?.dispose();
    _playbackFor = state;
    final MotionReportPlayback playback = _playback = MotionReportPlayback(
      vsync: this,
      exercise: state.exercise,
      player: player,
      track: MotionReportTrack(state.video!.samples),
      repetitions: state.report.repetitions,
    );
    unawaited(playback.prepare());
    unawaited(playback.loadGuide(_controller.library, _tools.openPlayer));
  }

  Future<void> _moveStill() async {
    final MotionReportPlayer? player = _player;
    if (player == null ||
        _seeking ||
        (_sinceStill.isRunning && _sinceStill.elapsed < _stillInterval)) {
      return;
    }
    _seeking = true;
    _sinceStill
      ..reset()
      ..start();
    final Duration read = player.duration < MotionVideoAnalyzer.maximumDuration
        ? player.duration
        : MotionVideoAnalyzer.maximumDuration;
    try {
      await player.seek(read * _controller.progress.value);
    } on Object {
      // The picture only illustrates the progress, so the check goes on.
    } finally {
      _seeking = false;
    }
  }

  /// Leaving a check loses a recording that exists nowhere else, so that
  /// case asks first.
  bool get _asksBeforeLeaving =>
      widget.request.deleteWhenDone &&
      widget.request.recordedNow &&
      _controller.state is MotionReportWorking;

  Future<void> _cancel() async {
    if (_asksBeforeLeaving) {
      final bool? leave = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Stop checking?'),
          content: const Text(
            'Your recording will be deleted, and there will be no report.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep checking'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: context.colors.error,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Stop and delete'),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _share(Rect? origin) async {
    await _playback?.pause();
    try {
      await _tools.shareVideo(widget.request.videoPath, origin);
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Video could not be shared', error, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('The video could not be shared. Try again.'),
        ),
      );
    }
  }

  Future<void> _delete() async {
    final MotionSessionRecord? record = _controller.record;
    if (record == null) return;
    final bool deleted = await confirmDeleteReport(
      context,
      record,
      _controller.history,
    );
    if (deleted && mounted) Navigator.of(context).pop();
  }

  Future<void> _saveAgain() async {
    final bool saved = await _controller.retrySave();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved ? 'Report saved.' : 'It still could not be saved. Try again.',
        ),
      ),
    );
  }

  void _practice(MotionExerciseDefinition exercise) => practiceAgain(
    context,
    exercise,
    library: widget.library,
    history: widget.history,
  );

  @override
  Widget build(BuildContext context) {
    final MotionReportState state = _controller.state;
    final bool instant = MediaQuery.disableAnimationsOf(context);
    return PopScope<MotionReportExit>(
      canPop: !_asksBeforeLeaving,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) unawaited(_cancel());
      },
      child: AnimatedSwitcher(
        duration: instant ? Duration.zero : const Duration(milliseconds: 420),
        switchInCurve: Curves.easeOutCubic,
        child: KeyedSubtree(
          key: ValueKey<Type>(state.runtimeType),
          child: switch (state) {
            MotionReportWorking(:final bool comparing) => MotionReportAnalyzing(
              progress: _controller.progress,
              comparing: comparing,
              player: _player,
              onCancel: () => unawaited(_cancel()),
            ),
            MotionReportFailed(:final MotionVideoFailure failure) => _failed(
              failure,
            ),
            MotionReportReady() =>
              state.report.hasMeasurements
                  ? _report(state)
                  : _unmeasured(state),
          },
        ),
      ),
    );
  }

  /// The way forward after a video that gave no feedback: another video for
  /// someone who chose one, and another try for someone who recorded.
  MotionReportAction get _another => widget.request.fromCoach
      ? (
          label: 'Practice again',
          onPressed: () => _practice(widget.request.exercise),
        )
      : (
          label: 'Choose another video',
          onPressed: () =>
              Navigator.of(context).pop(MotionReportExit.chooseAnother),
        );

  Widget _failed(MotionVideoFailure failure) {
    final bool canRetry =
        failure == MotionVideoFailure.modelFailed && widget.request.hasVideo;
    final (:String title, :String body) = videoFailureCopy(
      failure,
      recorded: widget.request.fromCoach,
    );
    return MotionReportProblem(
      exercise: widget.request.exercise,
      library: widget.library,
      title: title,
      explanation: body,
      showFraming: failure == MotionVideoFailure.noPersonFound,
      primary: canRetry
          ? (label: 'Try again', onPressed: _controller.start)
          : _another,
      secondary: canRetry ? _another : null,
    );
  }

  Widget _unmeasured(MotionReportReady state) {
    final SessionReport report = state.report;
    final bool different = report.match == ExerciseMatch.different;
    final MotionExerciseDefinition? likely = _exercise(report.likelyExerciseId);
    return MotionReportProblem(
      exercise: state.exercise,
      library: widget.library,
      title: report.headline,
      explanation: report.overview.text,
      advice: <String>[
        if (!different) ?framingAdvice(state.framingProblem),
        for (final ReportSection section in report.sections) section.text,
      ],
      notes: _notes(state, framing: false),
      showFraming: !different,
      primary: likely == null
          ? _another
          : (
              label: 'Compare with ${wordingFor(likely.exerciseId).plural}',
              onPressed: () => unawaited(_controller.compareWith(likely)),
            ),
      secondary: likely == null ? null : _another,
    );
  }

  static MotionExerciseDefinition? _exercise(String? id) {
    for (final MotionExerciseDefinition exercise in motionExerciseCatalog) {
      if (exercise.exerciseId == id) return exercise;
    }
    return null;
  }

  Widget _report(MotionReportReady state) {
    final bool ownsFile = widget.request.deleteWhenDone;
    final bool canShare =
        ownsFile && widget.request.recordedNow && _player != null;
    final MotionSessionRecord? record = _controller.record;
    return MotionReportPage(
      title: state.exercise.shortTitle,
      report: state.report,
      comparison: state.result.comparison,
      playback: _playback,
      exercise: state.exercise,
      guidePose: _controller.library.guidePoses?[state.exercise.exerciseId],
      poseAt: _controller.poseAt,
      notes: _notes(state, framing: true),
      actions: MotionReportActions(
        onPractice: () => _practice(state.exercise),
        onShare: canShare ? (Rect? at) => unawaited(_share(at)) : null,
        onSave: record != null && !_controller.isSaved
            ? () => unawaited(_saveAgain())
            : null,
        onDelete: _controller.isSaved ? () => unawaited(_delete()) : null,
        caption: canShare
            ? 'The video is deleted when you leave this page. Your report '
                  'stays in Movement progress.'
            : 'Your report stays in Movement progress.',
      ),
    );
  }

  List<String> _notes(MotionReportReady state, {required bool framing}) =>
      <String>[
        if (state.video == null)
          'There is no video for this session. The report uses what the '
              'camera measured while you moved.'
        else if (_playerFailed)
          'This phone cannot play the video, so the report has no pictures.',
        if (state.video?.otherPeopleVisible ?? false)
          'Someone else was in the picture. The coach followed the person who '
              'was largest and in view the longest.',
        if (state.video?.trimmed ?? false)
          'The video is long, so only the first '
              '${MotionVideoAnalyzer.maximumDuration.inMinutes} minutes were '
              'checked.',
        if (framing) ?framingAdvice(state.framingProblem),
      ];
}

/// An earlier report, opened from the history.
class StoredMotionReportScreen extends StatelessWidget {
  const StoredMotionReportScreen({
    super.key,
    required this.record,
    required this.history,
  });

  /// A record that has a report.
  final MotionSessionRecord record;
  final MotionSessionHistory history;

  @override
  Widget build(BuildContext context) {
    final SessionReport report = record.report!;
    final MotionExerciseDefinition? exercise =
        _MotionReportScreenState._exercise(report.exerciseId);
    return MotionReportPage(
      title: exercise?.shortTitle ?? record.routineName,
      report: report,
      date: record.completedAt,
      actions: MotionReportActions(
        onPractice: exercise == null
            ? null
            : () => practiceAgain(context, exercise, history: history),
        caption: 'Videos are never kept, so an earlier report has only text.',
        onDelete: () async {
          final bool deleted = await confirmDeleteReport(
            context,
            record,
            history,
          );
          if (deleted && context.mounted) Navigator.of(context).pop();
        },
      ),
    );
  }
}
