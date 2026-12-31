import 'dart:async';

import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../services/open_work.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';
import 'motion_coach_session.dart' show MotionBodyPart;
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

/// Analyzes one video and shows the report on it.
///
/// Leaving the screen stops the analysis and deletes a recording that belongs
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
    with TickerProviderStateMixin, OpenWorkPage {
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

  /// True while the question about leaving is open.
  bool _asking = false;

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
    if (_asking && state is! MotionReportWorking) {
      // The analysis ended by itself, so there is nothing left to cancel.
      final ModalRoute<Object?>? own = ModalRoute.of(context);
      Navigator.of(context).popUntil((Route<Object?> route) => route == own);
    }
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
      // The picture only illustrates the progress, so the analysis goes on.
    } finally {
      _seeking = false;
    }
  }

  bool get _deletesRecording =>
      widget.request.deleteWhenDone && widget.request.recordedNow;

  /// Leaving the analysis loses a recording that exists nowhere else, so that
  /// case asks first.
  bool get _asksBeforeLeaving =>
      _deletesRecording && _controller.state is MotionReportWorking;

  /// Opens the share sheet for a recording that is deleted with this page, or
  /// null when there is none that plays.
  ValueChanged<Rect?>? get _onShare => _deletesRecording && _player != null
      ? (Rect? at) => unawaited(_share(at))
      : null;

  Future<void> _cancel() async {
    if (_asking) return;
    if (_asksBeforeLeaving) {
      _asking = true;
      final bool? leave = await showChoiceDialog<bool>(
        context,
        title: 'Cancel movement analysis?',
        message: widget.request.countedRepetitions == 0
            ? "Your recording will be deleted, and you won't get a report."
            : "Your recording will be deleted, and you won't get a report. "
                  'The session will stay in your practice history.',
        primary: const DialogChoice<bool>(
          'Cancel and delete',
          true,
          isDestructive: true,
        ),
        cancelLabel: 'Continue analysis',
      );
      _asking = false;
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
      showAppMessage(context, "Couldn't share the video. Try again.");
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
    showAppMessage(
      context,
      saved ? 'Report saved' : "Couldn't save the report. Try again.",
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

  /// The same exercise with the figure and the voice, for someone whom the
  /// camera could not count.
  MotionReportAction? get _withoutCamera => widget.request.fromCoach
      ? (
          label: 'Practice without the camera',
          onPressed: () => practiceWithoutCamera(
            context,
            widget.request.exercise,
            library: widget.library,
          ),
        )
      : null;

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
        widget.request.hasVideo &&
        (failure == MotionVideoFailure.modelFailed ||
            failure == MotionVideoFailure.cancelled);
    final (:String title, :String body) = videoFailureCopy(
      failure,
      exercise: widget.request.exercise,
      recorded: widget.request.fromCoach,
      deletesVideo: _deletesRecording,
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
      secondary: canRetry ? _another : _withoutCamera,
      countedRepetitions: _controller.isSaved
          ? widget.request.countedRepetitions
          : 0,
      onShare: _onShare,
    );
  }

  Widget _unmeasured(MotionReportReady state) {
    final SessionReport report = state.report;
    final bool different = report.match == ExerciseMatch.different;
    final MotionExerciseDefinition? likely = findMotionExercise(
      report.likelyExerciseId,
    );
    final String? framing = different
        ? null
        : framingAdvice(state.framingProblem, state.exercise);
    return MotionReportProblem(
      exercise: state.exercise,
      library: widget.library,
      title: report.headline,
      explanation: switch (state.hiddenPart) {
        final MotionBodyPart part
            when report.confidence == ConfidenceLevel.insufficient =>
          "Motion Coach couldn't see ${missedPart(part)} well enough to count.",
        _ => report.overview.text,
      },
      advice: <String>[
        ?framing,
        // The report's own advice about the camera is the general one.
        if (framing == null ||
            report.confidence != ConfidenceLevel.insufficient)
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
      secondary: likely == null ? _withoutCamera : _another,
      countedRepetitions: _controller.isSaved
          ? widget.request.countedRepetitions
          : 0,
      onShare: _onShare,
    );
  }

  Widget _report(MotionReportReady state) {
    // A report with measurements always comes with its record.
    final MotionSessionRecord record = _controller.record!;
    return MotionReportPage(
      title: state.exercise.shortTitle,
      report: state.report,
      record: record,
      history: _controller.history,
      comparison: state.result.comparison,
      playback: _playback,
      exercise: state.exercise,
      poseAt: _controller.poseAt,
      notes: _notes(state, framing: true),
      onShare: _onShare,
      actions: MotionReportActions(
        onPractice: () => _practice(state.exercise),
        onSave: !_controller.isSaved ? () => unawaited(_saveAgain()) : null,
        onDelete: _controller.isSaved ? () => unawaited(_delete()) : null,
        caption: _controller.isSaved
            ? 'Your report is saved in Motion Coach results.'
            : null,
      ),
    );
  }

  List<String> _notes(MotionReportReady state, {required bool framing}) =>
      <String>[
        if (state.video == null)
          "There's no video for this session, so this report is based on "
              'measurements from the live session.'
        else if (_playerFailed)
          "This device can't play the video, so there's no side-by-side "
              'comparison.',
        if (state.video?.otherPeopleVisible ?? false)
          'Someone else appeared in the video. Motion Coach followed the '
              'person who was most visible for the longest time.',
        if (state.video?.trimmed ?? false)
          'Motion Coach analyzed only the first '
              '${MotionVideoAnalyzer.maximumDuration.inMinutes} minutes of the '
              'video.',
        if (_countNote(state) case final String note) note,
        // Advice about the camera helps only when it saw too little.
        if (framing &&
            state.result.reasonCodes.contains(
              ReasonCode.lowRequiredLandmarkCoverage.serialized,
            ))
          ?framingAdvice(state.framingProblem, state.exercise),
      ];

  /// Explains a count that is higher than the one the person saw while moving.
  String? _countNote(MotionReportReady state) {
    final int live = widget.request.countedRepetitions;
    final int measured = state.report.repetitions.length;
    return live == 0 || measured <= live
        ? null
        : 'Your recording shows $measured repetitions. The live count was '
              '$live.';
  }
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
    final MotionExerciseDefinition? exercise = findMotionExercise(
      report.exerciseId,
    );
    return MotionReportPage(
      title: exercise?.shortTitle ?? record.routineName,
      report: report,
      record: record,
      history: history,
      actions: MotionReportActions(
        onPractice: exercise == null
            ? null
            : () => practiceAgain(context, exercise, history: history),
        caption: "Recordings aren't kept, so this report has no video.",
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
