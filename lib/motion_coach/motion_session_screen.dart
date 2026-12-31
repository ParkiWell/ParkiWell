import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../services/open_work.dart';
import '../utils/haptic_utils.dart';
import '../utils/orientation_policy.dart';
import '../utils/session_wakelock.dart';
import '../widgets/app_feedback.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'figure/motion_figure.dart' show FigurePhase;
import 'motion_capture_driver.dart';
import 'motion_coach_preferences.dart';
import 'motion_coach_session.dart';
import 'motion_cue_speaker.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_report_launcher.dart';
import 'motion_routine_controller.dart';
import 'motion_routine_results_screen.dart';
import 'motion_routine_save.dart';
import 'motion_session_camera.dart';
import 'motion_session_framing.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart' show singleExerciseRoutine;
import 'motion_session_message.dart';
import 'motion_session_notices.dart';
import 'motion_session_view.dart';
import 'motion_session_voice.dart';
import 'motion_session_words.dart';
import 'motion_simulated_camera.dart';
import 'motion_tutorial_launcher.dart' show openPositioningHelp;
import 'motion_video_analyzer.dart' show MotionVideoSource;

/// Opens the report on a finished recording. Matches [openRecordingReport].
typedef MotionReportOpener =
    Future<void> Function(
      BuildContext context, {
      required MotionExerciseDefinition exercise,
      required String videoPath,
      required MotionVideoSource source,
      bool replaceRoute,
      List<MotionPoseSample>? liveSamples,
      List<RecordingBreak> breaks,
      MotionSessionRecord? count,
      MotionReferenceLibrary? library,
      MotionSessionHistory? history,
    });

/// The live session: get in position, raise a hand to start, move, and see how
/// it went.
///
/// Nothing starts by itself unless the person chose that in the settings. A
/// single exercise and a routine look and work the same. An exercise is also
/// recorded and leads to a report on the recording. A routine has a rest before
/// each next exercise, records nothing, and leads to its own results.
class MotionSessionScreen extends StatefulWidget {
  /// [library] must already hold the template of [exercise].
  MotionSessionScreen.exercise({
    super.key,
    required MotionExerciseDefinition exercise,
    required this.library,
    this.history,
    this.driverFactory,
    this.cueSpeaker,
    this.preferences,
    this.onHandOff,
    this.onSessionLogged,
    this.openReport = openRecordingReport,
    this.openHelp = openPositioningHelp,
  }) : recordedExercise = exercise,
       title = exercise.shortTitle,
       routine = singleExerciseRoutine(exercise);

  /// [library] must already hold every template of [routine].
  const MotionSessionScreen.routine({
    super.key,
    required this.title,
    required this.routine,
    required this.library,
    this.history,
    this.driverFactory,
    this.cueSpeaker,
    this.preferences,
    this.onHandOff,
    this.onSessionLogged,
    this.openHelp = openPositioningHelp,
  }) : recordedExercise = null,
       openReport = openRecordingReport;

  /// The exercise to record, or null for a routine.
  final MotionExerciseDefinition? recordedExercise;
  final String title;
  final RoutineDefinition routine;
  final MotionReferenceLibrary library;
  final MotionSessionHistory? history;

  /// Opens the camera. The default is the front camera of the phone.
  final MotionCaptureDriverFactory? driverFactory;
  final MotionCueSpeaker? cueSpeaker;

  /// Cue delivery preferences. The default is the shared app-wide instance.
  final MotionCoachPreferences? preferences;

  /// Receives the future of the page that takes the place of this one.
  final void Function(Future<void> closed)? onHandOff;

  /// Called whenever a session is stored, so it counts in the app's shared
  /// recovery tracking. A session can be stored more than once under its id.
  /// The default logs it through the app.
  final Future<void> Function(MotionSessionRecord record)? onSessionLogged;
  final MotionReportOpener openReport;

  /// Shows how to get into position for an exercise.
  final Future<void> Function(
    BuildContext context,
    MotionExerciseDefinition exercise,
  )
  openHelp;

  @override
  State<MotionSessionScreen> createState() => _MotionSessionScreenState();
}

class _MotionSessionScreenState extends State<MotionSessionScreen>
    with WidgetsBindingObserver, OpenWorkPage, CameraPage {
  /// Seconds from a sign to the first movement. The engine measures the
  /// starting position during them.
  static const int _countdownFrom = 5;

  /// The same when an exercise starts by itself.
  static const int _automaticFrom = 10;

  /// Seconds in position without a sign before the voice asks once more, and
  /// before the page offers to start by itself.
  static const int _remindAfter = 20;
  static const int _offerAfter = 40;

  /// A camera that takes longer than this gets an explanation.
  static const Duration _slowOpening = Duration(seconds: 5);

  /// The recording goes on this long after the last repetition, so the file
  /// holds its end.
  static const Duration _tail = Duration(milliseconds: 900);

  final AppLogger _logger = AppLogger();
  late final MotionSessionHistory _history =
      widget.history ?? MotionSessionHistory.shared;
  late final MotionRoutineController _controller = MotionRoutineController(
    routine: widget.routine,
    library: widget.library,
    keepsSamples: _isExercise,
    usualRange: (String exerciseId) =>
        usualRangeOf(exerciseId, _history.entries),
  );
  late final MotionSessionCamera _camera = MotionSessionCamera(
    createDriver: widget.driverFactory ?? _createDriver,
    wantsRecording: _isExercise,
  );
  MotionCaptureDriver _createDriver() => SimulatedMotionCamera.isNeeded
      ? SimulatedMotionCamera(currentExercise: () => _exercise)
      : CameraMotionCaptureDriver();

  late final MotionCoachPreferences _preferences =
      widget.preferences ?? MotionCoachPreferences.shared;
  late final MotionSessionVoice _voice = MotionSessionVoice(
    speaker: widget.cueSpeaker ?? PlatformMotionCueSpeaker(),
    preferences: _preferences,
  );
  late final MotionSessionKeeper _keeper = MotionSessionKeeper(
    history: _history,
    onLogged: widget.onSessionLogged,
  );

  MotionSessionStage _currentStage = MotionSessionStage.opening;
  bool _isAsking = false;

  /// Whether the positioning help is open, which has a camera of its own.
  bool _isHelping = false;

  /// Whether the session ended with the last repetition of its goal.
  bool _isCompleted = false;

  MotionSessionStage get _stage => _currentStage;
  set _stage(MotionSessionStage stage) {
    _currentStage = stage;
    _syncCamera();
  }

  /// Whether a question is open. Nobody has to be seen behind it.
  bool get _asking => _isAsking;
  set _asking(bool asking) {
    _isAsking = asking;
    _syncCamera();
  }

  /// The pose model runs only while its answer is used. That includes the wait
  /// for someone who left the picture. An exercise belongs to one person, and
  /// between exercises the camera may choose again.
  void _syncCamera() {
    _camera
      ..setMeasuring(
        isOn: !_isAsking && _currentStage != MotionSessionStage.paused,
      )
      ..keepPerson(
        isOn:
            _currentStage == MotionSessionStage.moving &&
            _controller.phase == MotionRoutinePhase.active,
      );
    _controller.awaitHand(
      isOn:
          !_isAsking &&
          (_currentStage == MotionSessionStage.ready ||
              _currentStage == MotionSessionStage.resting),
    );
    // Nothing is measured behind a question, so nobody can be seen there.
    _absence.isAlone =
        _camera.isOn &&
        (_currentStage == MotionSessionStage.placing ||
            _currentStage == MotionSessionStage.resting) &&
        (_isAsking ||
            _controller.framingStatus == MotionFramingStatus.lookingForPerson);
  }

  /// Changes whenever the camera is opened or turned off, so work that
  /// waited across the change can tell that it is out of date.
  int _generation = 0;
  Timer? _openingTimer;
  bool _isSlowToOpen = false;

  /// Runs once a second while the person is in position.
  Timer? _seconds;
  int? _secondsLeft;
  int _secondsReady = 0;
  int? _askedAtSecond;
  bool _launching = false;

  /// Whether the person tapped "Start". The exercise then begins as soon as
  /// they are back in position, because nobody can tap the phone from there.
  bool _startsWhenPlaced = false;

  /// Whether the person took back a start, which also holds an automatic one.
  bool _wantsToWait = false;
  bool _offersAutoStart = false;

  /// Whether the person ended the rest, and the next exercise is due.
  bool _isRestOver = false;

  int _handledReps = 0;
  int _handledPrompts = 0;
  int _handledHands = 0;
  FigurePhase? _saidHalf;
  String? _saidEnd;
  Timer? _pauseTimer;
  late final MotionAbsenceLimit _absence = MotionAbsenceLimit(_turnOffUnused);

  /// Whether the session paused by itself because nobody was in view.
  bool _isAway = false;

  /// Whether the camera turned off because it had no use for a long time.
  bool _pausedTooLong = false;

  /// Whether a recording was deleted when the camera turned off.
  bool _lostVideo = false;
  MotionProblem? _problem;

  bool get _isExercise => widget.recordedExercise != null;

  /// The exercise the person is doing, or getting ready for during a rest.
  MotionExerciseDefinition get _exercise =>
      _controller.upcomingExercise ?? _controller.currentExercise;

  @override
  void initState() {
    super.initState();
    // Keep the screen awake: the person stands away from the phone and
    // cannot wake it in the middle of a movement.
    unawaited(acquireSessionWakelock());
    // The pose templates only allow portrait capture. Hold the UI to the
    // same orientation so the preview, overlay, and landmarks always agree.
    unawaited(
      SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]),
    );
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_onControllerChanged);
    _preferences.addListener(_onPreferences);
    if (!_preferences.isLoaded) unawaited(_preferences.load());
    unawaited(_voice.initialize());
    unawaited(_openCamera());
  }

  void _onPreferences() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    unawaited(releaseSessionWakelock());
    unawaited(SystemChrome.setPreferredOrientations(appPreferredOrientations));
    WidgetsBinding.instance.removeObserver(this);
    _seconds?.cancel();
    _openingTimer?.cancel();
    _pauseTimer?.cancel();
    _absence.isAlone = false;
    _preferences.removeListener(_onPreferences);
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    _voice.dispose();
    unawaited(_camera.turnOff());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Transient inactive (Control Center, a permission dialog, a call
    // banner) must not tear down the camera pipeline.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _suspend();
      return;
    }
    // Behind another page the camera stays off until that page closes.
    if (state != AppLifecycleState.resumed || !(isInFront || _asking)) return;
    // A trip to the phone's settings can have solved the problem.
    if (_stage == MotionSessionStage.error && _problem!.offersSettings) {
      unawaited(_openCamera());
    } else {
      _reopen();
    }
  }

  @override
  void onCoverChanged({required bool isCovered}) {
    // The questions and the help pause the session themselves.
    if (_asking || _isHelping) return;
    isCovered ? _suspend() : _reopen();
  }

  /// Opens the camera again before the first exercise has started, where there
  /// is nothing to protect. A session under way waits for the person to turn it
  /// back on.
  void _reopen() {
    if (_stage == MotionSessionStage.paused && !_controller.isStarted) {
      unawaited(_openCamera());
    }
  }

  // What the controller reports.

  void _tap(VoidCallback haptic) {
    if (_preferences.hapticsEnabled) haptic();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _syncCamera();
    final bool newRep = _controller.repSerial > _handledReps;
    _handledReps = _controller.repSerial;
    final bool newPrompt = _controller.promptSerial > _handledPrompts;
    _handledPrompts = _controller.promptSerial;
    final bool newHand = _controller.handSerial > _handledHands;
    _handledHands = _controller.handSerial;
    if (newRep) _tap(HapticUtils.selectionClick);
    if (_controller.phase == MotionRoutinePhase.complete) {
      if (_stage == MotionSessionStage.finishing) return;
      unawaited(_isExercise ? _finishExercise() : _finishRoutine());
      return;
    }
    switch (_stage) {
      case MotionSessionStage.placing when !_asking && _controller.isSettled:
        _onSettled();
      case MotionSessionStage.ready || MotionSessionStage.countdown
          when !_launching && !_seesEnough:
        _leavePosition();
      case MotionSessionStage.ready when newHand:
        _tap(HapticUtils.mediumImpact);
        _countDown();
      case MotionSessionStage.resting when newHand:
        _tap(HapticUtils.mediumImpact);
        _endRest();
      case MotionSessionStage.moving:
        if (_controller.isAway) {
          unawaited(_waitForReturn());
          return;
        }
        _speak(newRep: newRep, newPrompt: newPrompt);
        if (_controller.phase == MotionRoutinePhase.rest) _rest();
      case _:
        break;
    }
    _guide();
    setState(() {});
  }

  /// Says the count first, then what the coach adds to it. In the first
  /// repetition the voice also says each half of the movement.
  void _speak({required bool newRep, required bool newPrompt}) {
    if (newRep) {
      _voice.sayNext(
        countLine(_controller.completedRepetitions),
        // A number that comes late would be about an earlier repetition.
        patience: const Duration(seconds: 1),
      );
    }
    if (_controller.phase != MotionRoutinePhase.active) return;
    if (newPrompt) _controller.prompt.forEach(_voice.sayNext);
    final FigurePhase half = _controller.live.half;
    if (half != _saidHalf &&
        !newPrompt &&
        _guidance == null &&
        !_controller.live.isSuggestion) {
      final int done = _controller.completedRepetitions;
      final MotionExerciseDefinition exercise = _controller.currentExercise;
      final bool changesSide =
          done == 1 &&
          half == FigurePhase.goingOut &&
          exercise.goingOutOther != exercise.goingOut;
      if (done == 0 || changesSide) {
        _voice.sayNext(
          _controller.live.instructionFor(half),
          patience: const Duration(milliseconds: 1500),
        );
      }
    }
    _saidHalf = half;
    final String? end = _controller.isNearTimeLimit
        ? (_controller.isAtLongestEnd
              ? SessionLines.endsSoon
              : SessionLines.endsUnlessMoving)
        : null;
    if (end != null && end != _saidEnd) {
      // An unannounced end would surprise a slow mover. Someone who moves again
      // gets more time, and with it a new announcement.
      _tap(HapticUtils.mediumImpact);
      _voice.sayNext(end, patience: const Duration(seconds: 12));
    }
    _saidEnd = end;
  }

  /// Whether the camera sees what it needs, or the person starts without that.
  bool get _seesEnough =>
      _controller.isFramingReady || _controller.startsAnyway;

  /// Whether the hints have not brought the person into view for a long time.
  bool get _isStuck =>
      _stage == MotionSessionStage.placing && _controller.needsPositioningHelp;

  /// The framing problem to talk about now, or null when there is none.
  MotionMessage? get _guidance {
    final bool needed = switch (_stage) {
      MotionSessionStage.placing => !_asking,
      MotionSessionStage.moving => !_controller.startsAnyway,
      _ => false,
    };
    if (!needed || _controller.isFramingReady) return null;
    return framingMessage(
      _controller,
      _exercise,
      midMovement: _stage == MotionSessionStage.moving,
      isAway: _isAway,
    );
  }

  /// Someone who walks into place passes through several problems, and each one
  /// said aloud would only hurry them. In a movement the count has stopped, so
  /// the reason comes sooner.
  void _guide() => _voice.guide(
    () => mounted ? _guidance?.sentence : null,
    after: _stage == MotionSessionStage.placing && !_isAway
        ? const Duration(seconds: 4)
        : const Duration(milliseconds: 700),
  );

  // Opening, pausing, and problems.

  Future<void> _openCamera() async {
    final int generation = ++_generation;
    bool current() => mounted && generation == _generation;
    // The person can end the session while the camera is still opening.
    bool wanted() => current() && _stage != MotionSessionStage.finishing;
    _openingTimer?.cancel();
    _openingTimer = Timer(_slowOpening, () {
      if (wanted() && _stage == MotionSessionStage.opening) {
        setState(() => _isSlowToOpen = true);
      }
    });
    setState(() {
      _stage = MotionSessionStage.opening;
      _isSlowToOpen = false;
    });
    if (!motionCoachAvailable) {
      _show(MotionProblem.turnedOff);
      return;
    }
    try {
      await _camera.open(
        (MotionPoseSample sample) {
          if (current()) _controller.handleSample(sample);
        },
        onPersistentFailure: () {
          if (current()) _onDetectorFailure();
        },
      );
      if (!wanted()) return;
      _returnToSession();
    } on Object catch (error, stackTrace) {
      _logger.warning('Motion camera could not open', error, stackTrace);
      if (wanted()) _show(MotionProblem.fromCamera(error));
    }
  }

  void _show(MotionProblem problem) => setState(() {
    _stage = MotionSessionStage.error;
    _problem = problem;
  });

  /// Pose detection has failed continuously. Without this the person would
  /// wait for a coach that can never see them.
  void _onDetectorFailure() {
    if (_stage == MotionSessionStage.error ||
        _stage == MotionSessionStage.finishing) {
      return;
    }
    _stopForNow();
    _turnCameraOff();
    _show(MotionProblem.trackingStopped);
  }

  /// Freezes the session: no countdown, no speech, and no engine time.
  ///
  /// The repetitions are stored, except behind a question that can still discard
  /// them.
  void _stopForNow({bool saves = true}) {
    _forgetStart();
    _isAway = false;
    _controller.pause();
    _limitPause();
    _voice
      ..forgetGuidance()
      ..stop();
    if (saves) unawaited(_save());
  }

  void _turnCameraOff() {
    _lostVideo = _lostVideo || _camera.isRecording;
    unawaited(_camera.turnOff());
  }

  /// Turns the camera off when the session waits for a long time.
  void _limitPause() {
    _pauseTimer?.cancel();
    if (!_controller.isPaused) return;
    _pauseTimer = Timer(motionCameraIdleLimit, _turnOffUnused);
  }

  void _turnOffUnused() {
    if (!_camera.isOn) return;
    _suspend();
    setState(() => _pausedTooLong = true);
  }

  /// Turns the camera off when the app leaves the screen. A rest goes on
  /// without it.
  void _suspend() {
    // A finish already owns the recording it is closing.
    if (_stage == MotionSessionStage.error ||
        _stage == MotionSessionStage.finishing ||
        (_stage == MotionSessionStage.paused && !_camera.isOn)) {
      return;
    }
    ++_generation;
    _turnCameraOff();
    _stopForNow();
    _pauseTimer?.cancel();
    setState(() {
      _pausedTooLong = false;
      if (_controller.phase == MotionRoutinePhase.rest) {
        _isRestOver = false;
        _stage = MotionSessionStage.resting;
      } else {
        _stage = MotionSessionStage.paused;
      }
    });
  }

  /// Pauses at the person's request. A recording is held, which needs the
  /// camera to stay on. Without a recording the camera turns off.
  Future<void> _pause() async {
    // Before the next exercise has started, the rest is the pause.
    if (_controller.phase == MotionRoutinePhase.rest) {
      _forgetStart();
      _voice
        ..forgetGuidance()
        ..stop();
      setState(() {
        _isRestOver = false;
        _stage = MotionSessionStage.resting;
      });
      return;
    }
    if (_stage == MotionSessionStage.finishing) return;
    _stopForNow();
    setState(() {
      _pausedTooLong = false;
      _stage = MotionSessionStage.paused;
    });
    final bool held = await _camera.hold();
    if (held || !mounted || _stage != MotionSessionStage.paused) return;
    _suspend();
  }

  /// Pauses because nobody has been in view for a while. The camera stays on
  /// to see the person come back, and they decide when to go on.
  Future<void> _waitForReturn() async {
    _stopForNow();
    setState(() {
      _isAway = true;
      _stage = MotionSessionStage.placing;
    });
    _guide();
    if (!_camera.isRecording || await _camera.hold()) return;
    // The recording cannot wait, so it must not go on without the session.
    if (mounted && _isAway) _suspend();
  }

  void _continue() {
    if (!_camera.isOn) {
      unawaited(_openCamera());
      return;
    }
    _limitPause();
    _returnToSession();
  }

  /// Goes on where the session stopped: with the rest, or with the person
  /// getting into position.
  void _returnToSession() {
    if (_controller.phase == MotionRoutinePhase.rest && !_isRestOver) {
      _pauseTimer?.cancel();
      setState(() => _stage = MotionSessionStage.resting);
      return;
    }
    _place(isNew: _controller.phase != MotionRoutinePhase.active);
  }

  /// Stores the repetitions so far, because a session that waits can end with
  /// the app.
  Future<void> _save() async {
    if (_controller.repSerial == 0 ||
        _controller.phase == MotionRoutinePhase.complete ||
        _keeper.hasKept(_controller.repSerial)) {
      return;
    }
    try {
      await _keeper.keep(_recordSoFar());
    } on Object catch (error, stackTrace) {
      // The page then says that the repetitions are only kept while the app
      // stays open, and the end of the session saves them again.
      _logger.warning('Session was not stored so far', error, stackTrace);
    }
    if (mounted) setState(() {});
  }

  MotionRecordBuilder _recordSoFar() {
    if (widget.recordedExercise case final MotionExerciseDefinition exercise) {
      return _countOf(exercise, endedEarly: true);
    }
    final Map<String, Object?> evaluation = _controller.evaluationSoFar();
    return ({required String id, required DateTime completedAt}) =>
        MotionSessionRecord.fromEvaluation(
          evaluation,
          id: id,
          completedAt: completedAt,
          endedEarly: true,
        );
  }

  MotionRecordBuilder _countOf(
    MotionExerciseDefinition exercise, {
    required bool endedEarly,
  }) {
    final int repetitions = _controller.completedRepetitions;
    return ({required String id, required DateTime completedAt}) =>
        countOfExercise(
          exercise,
          repetitions: repetitions,
          endedEarly: endedEarly,
          id: id,
          completedAt: completedAt,
        );
  }

  // Position, sign, and countdown.

  /// Waits for the person to be in position. The voice says how to set up for
  /// an exercise that [isNew].
  void _place({required bool isNew}) {
    _forgetStart();
    _controller.awaitPlace();
    setState(() => _stage = MotionSessionStage.placing);
    _secondsReady = 0;
    _askedAtSecond = null;
    _voice.forgetGuidance();
    if (isNew) _voice.say(_exercise.setupHint);
    _guide();
  }

  /// Drops every start that has not happened yet.
  void _forgetStart() {
    _stopSeconds();
    _launching = false;
    _startsWhenPlaced = false;
    _wantsToWait = false;
    _offersAutoStart = false;
  }

  void _stopSeconds() {
    _seconds?.cancel();
    _seconds = null;
    _secondsLeft = null;
  }

  void _onSettled() {
    if (_startsWhenPlaced) {
      _countDown();
      return;
    }
    _stage = MotionSessionStage.ready;
    _tap(HapticUtils.selectionClick);
    if (!_startsByItself) _askForSign();
    _seconds?.cancel();
    _seconds = Timer.periodic(const Duration(seconds: 1), (_) => _onSecond());
  }

  bool get _startsByItself => _preferences.startsAutomatically && !_wantsToWait;

  /// Says how to start. Someone who sways at the edge of the picture gets into
  /// position again and again, and hears it once in a while only.
  void _askForSign() {
    final int? asked = _askedAtSecond;
    if (asked != null && _secondsReady - asked < _remindAfter / 2) return;
    _askedAtSecond = _secondsReady;
    _voice.sayNext(
      _controller.seesHands
          ? SessionLines.readyForHand
          : SessionLines.readyForTap,
      patience: const Duration(seconds: 15),
    );
  }

  /// One more second in position without a sign.
  void _onSecond() {
    if (_stage != MotionSessionStage.ready || _asking) return;
    _secondsReady += 1;
    if (_startsByItself) {
      final int? left = _secondsLeft;
      if (left == null) {
        // The seconds begin after the sentence in progress, which says how to
        // set up.
        if (_voice.isSpeaking) return;
        _voice.say(SessionLines.startsByItself);
        setState(() => _secondsLeft = _automaticFrom);
      } else if (left - 1 == _countdownFrom) {
        _countDown();
      } else {
        setState(() => _secondsLeft = left - 1);
      }
      return;
    }
    if (_secondsReady == _remindAfter) _askForSign();
    if (_secondsReady == _offerAfter && !_preferences.wasAutoStartOffered) {
      unawaited(_preferences.setAutoStartOffered());
      setState(() => _offersAutoStart = true);
    }
  }

  void _startAutomatically() {
    unawaited(_preferences.setStartsAutomatically(true));
    setState(() => _offersAutoStart = false);
  }

  /// A tap on "Start". From the phone the person first has to go back to their
  /// place. Someone who cannot get into view completely starts without that.
  void _start() {
    if (_isStuck) _controller.startAnyway();
    _startsWhenPlaced = true;
    if (_stage == MotionSessionStage.ready || _isStuck) {
      _countDown();
    } else {
      _voice.sayNext(SessionLines.startsWhenPlaced);
    }
    setState(() {});
  }

  void _wait() {
    _stopSeconds();
    _limitPause();
    _startsWhenPlaced = false;
    _wantsToWait = true;
    _voice.stop();
    if (_stage != MotionSessionStage.placing) _onSettled();
    setState(() {});
  }

  void _countDown() {
    _stopSeconds();
    // The person is here and has given the sign, so the camera has a use.
    _pauseTimer?.cancel();
    _stage = MotionSessionStage.countdown;
    _offersAutoStart = false;
    _secondsLeft = _countdownFrom;
    _tap(HapticUtils.selectionClick);
    _voice
      ..forgetGuidance()
      ..say(SessionLines.countdown);
    _seconds = Timer.periodic(const Duration(seconds: 1), (_) {
      final int next = _secondsLeft! - 1;
      if (next == 0) {
        unawaited(_go());
        return;
      }
      _tap(HapticUtils.selectionClick);
      setState(() => _secondsLeft = next);
    });
    setState(() {});
  }

  /// The person left their position before the exercise began. A tap on "Start"
  /// still counts, and a raised hand has to be given again.
  void _leavePosition() {
    if (_stage == MotionSessionStage.countdown) {
      _voice.stop();
      _limitPause();
    }
    _stopSeconds();
    _stage = MotionSessionStage.placing;
  }

  /// Starts the exercise, or goes on with it.
  Future<void> _go() async {
    _stopSeconds();
    if (!_seesEnough) {
      setState(_leavePosition);
      return;
    }
    final int generation = _generation;
    setState(() => _launching = true);
    final bool ready = await _camera.record();
    // A pause or a question that came up meanwhile has ended the launch.
    if (!mounted || generation != _generation || !_launching) return;
    _launching = false;
    if (!ready) {
      unawaited(_openCamera());
      return;
    }
    // The controller reports the start while it happens, and the stage has to
    // fit by then.
    _stage = MotionSessionStage.moving;
    final bool continues = _controller.phase == MotionRoutinePhase.active;
    _saidHalf = continues ? FigurePhase.goingOut : null;
    if (!_controller.isStarted) {
      _controller.start();
    } else if (_controller.phase == MotionRoutinePhase.rest) {
      _controller.startNextStep();
    } else if (!_controller.resume()) {
      setState(() => _stage = MotionSessionStage.placing);
      return;
    }
    _forgetStart();
    _isAway = false;
    _isRestOver = false;
    _pauseTimer?.cancel();
    _tap(HapticUtils.mediumImpact);
    if (continues) _voice.say(SessionLines.goOn);
    setState(() {});
  }

  // The rest between two exercises.

  void _rest() {
    _pauseTimer?.cancel();
    _isRestOver = false;
    _stage = MotionSessionStage.resting;
    _voice
      ..forgetGuidance()
      ..sayNext(restLine(_exercise), patience: const Duration(seconds: 12));
    unawaited(_save());
  }

  void _endRest() {
    _isRestOver = true;
    if (_camera.isOn) {
      _place(isNew: true);
    } else {
      unawaited(_openCamera());
    }
  }

  Future<void> _help() async {
    ++_generation;
    _stopForNow();
    _pauseTimer?.cancel();
    setState(() => _stage = MotionSessionStage.opening);
    _isHelping = true;
    await _camera.turnOff();
    if (!mounted) return;
    await widget.openHelp(context, _exercise);
    _isHelping = false;
    if (mounted) unawaited(_openCamera());
  }

  // The end of a session.

  void _enterFinishing() {
    _isCompleted =
        !_controller.endedEarly &&
        _controller.phase == MotionRoutinePhase.complete &&
        _controller.completedRepetitions >= _controller.targetRepetitions;
    setState(() => _stage = MotionSessionStage.finishing);
    _pauseTimer?.cancel();
    _forgetStart();
    _voice.forgetGuidance();
    final int last = _controller.completedRepetitions;
    if (!_isCompleted) {
      _voice.say(SessionLines.ended);
    } else if (_isExercise) {
      _voice.sayNext(completedLine(last));
    } else {
      _voice
        ..sayNext(countLine(last), patience: const Duration(seconds: 1))
        ..sayNext(SessionLines.routineDone);
    }
    _tap(HapticUtils.success);
    // A session can finish by itself while a question is open, and a route
    // pushed then would replace the question.
    final ModalRoute<Object?>? ownRoute = ModalRoute.of(context);
    if (ownRoute != null && !ownRoute.isCurrent) {
      Navigator.of(
        context,
      ).popUntil((Route<Object?> route) => route == ownRoute);
    }
  }

  Future<void> _finishExercise() async {
    if (_stage == MotionSessionStage.finishing) return;
    final bool completed = _controller.phase == MotionRoutinePhase.complete;
    _enterFinishing();
    // The practice is saved first. The camera can take seconds to close, and
    // the device can close the app during that time.
    final Future<({MotionSessionRecord record, bool saved})> saving = _keeper
        .finish(_countOf(widget.recordedExercise!, endedEarly: !completed));
    final String videoPath = await _camera.finish(
      tail: completed ? _tail : Duration.zero,
    );
    final MotionSessionRecord count = (await saving).record;
    if (!mounted) {
      await MotionSessionCamera.deleteRecording(videoPath);
      return;
    }
    final Future<void> closed = widget.openReport(
      context,
      exercise: widget.recordedExercise!,
      videoPath: videoPath,
      source: MotionVideoSource.inAppFrontCamera,
      replaceRoute: true,
      liveSamples: _controller.takeSamples(),
      breaks: _controller.breaks,
      count: count,
      library: widget.library,
      history: widget.history,
    );
    widget.onHandOff?.call(closed);
    await closed;
  }

  Future<void> _finishRoutine() async {
    if (_stage == MotionSessionStage.finishing) return;
    _enterFinishing();
    final Map<String, Object?>? evaluation = _controller.evaluation;
    // The results are saved first. They do not depend on the camera.
    final Future<void> cameraOff = _camera.turnOff();
    if (evaluation == null) return;

    // If the document itself cannot be parsed there is nothing to show. A
    // failure to save must not cost the person their results.
    final MotionSessionRecord record;
    final bool saved;
    try {
      (record: record, saved: saved) = await _keeper.finish(
        ({required String id, required DateTime completedAt}) =>
            MotionSessionRecord.fromEvaluation(
              evaluation,
              id: id,
              completedAt: completedAt,
              endedEarly: _controller.endedEarly,
            ),
        evaluation: evaluation,
      );
    } on Object catch (error, stackTrace) {
      _logger.error(
        'Session evaluation could not be parsed',
        error,
        stackTrace,
      );
      if (mounted) {
        showAppMessage(
          context,
          "Couldn't prepare your results, so this session wasn't saved.",
        );
        Navigator.of(context).pop();
      }
      return;
    }
    await cameraOff;
    if (!mounted) return;
    final Future<void> closed = Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => MotionRoutineResultsScreen(
          title: widget.title,
          record: record,
          saved: saved,
          history: widget.history,
        ),
      ),
    );
    widget.onHandOff?.call(closed);
    await closed;
  }

  void _finishEarly() {
    if (_isExercise) {
      unawaited(_finishExercise());
    } else {
      _controller.finishEarly();
    }
  }

  // Questions.

  /// Shows [question] while the session waits, so nobody moves behind it.
  Future<T> _ask<T>(Future<T> Function() question) async {
    _asking = true;
    if (_stage != MotionSessionStage.paused &&
        _stage != MotionSessionStage.error &&
        _stage != MotionSessionStage.resting &&
        _stage != MotionSessionStage.opening) {
      _stopForNow(saves: false);
      unawaited(_camera.hold());
      setState(() => _stage = MotionSessionStage.placing);
    }
    final T answer = await question();
    _asking = false;
    return answer;
  }

  /// Goes on after a question, unless the session was not running before it or
  /// the camera turned off meanwhile.
  void _afterQuestion() {
    if (_stage == MotionSessionStage.placing) {
      _limitPause();
      _place(isNew: false);
    } else {
      setState(() {});
    }
  }

  /// Asks before a started session is left or ended before its target.
  Future<void> _confirmExit() async {
    // Completion navigation is already in flight. A pop here would race it.
    if (_stage == MotionSessionStage.finishing || _asking) return;
    if (!_controller.isStarted) {
      Navigator.of(context).pop();
      return;
    }
    final bool wasPaused =
        _stage == MotionSessionStage.paused ||
        _stage == MotionSessionStage.error;
    final MotionExit? answer = await _ask(
      () => askHowToLeave(
        context,
        repetitions: _controller.repSerial,
        isRecorded: _isExercise,
        wasPaused: wasPaused,
      ),
    );
    if (!mounted || _stage == MotionSessionStage.finishing) return;
    switch (answer) {
      case MotionExit.finish:
        _finishEarly();
      case MotionExit.discard:
        await _keeper.discard();
        if (mounted) Navigator.of(context).pop();
      case MotionExit.resume || null:
        _afterQuestion();
    }
  }

  /// Asks before an exercise of a routine is left out, whether it is under way
  /// or has not started. The rest before the one after it follows.
  Future<void> _confirmSkip() async {
    if (_asking || _stage == MotionSessionStage.finishing) return;
    final bool isUnderWay = _controller.phase == MotionRoutinePhase.active;
    final int index =
        _controller.stepIndex +
        (_controller.phase == MotionRoutinePhase.rest ? 1 : 0);
    final bool skips = await _ask(
      () => askToSkip(
        context,
        exercise: _exercise,
        next: index + 1 < _controller.stepCount
            ? motionExerciseById(
                _controller.routine.steps[index + 1].exerciseId,
              )
            : null,
        repetitions: isUnderWay ? _controller.completedRepetitions : null,
      ),
    );
    if (!mounted || _stage == MotionSessionStage.finishing) return;
    if (!skips) {
      _afterQuestion();
      return;
    }
    isUnderWay ? _controller.skipCurrentStep() : _controller.skipUpcomingStep();
    if (_controller.phase == MotionRoutinePhase.complete) return;
    _forgetStart();
    _rest();
    setState(() {});
  }

  void _setSpeech({required bool isOn}) {
    unawaited(_preferences.setSpeechEnabled(isOn));
    if (!isOn) _voice.stop();
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_controller.isStarted && _stage != MotionSessionStage.finishing,
    onPopInvokedWithResult: (bool didPop, Object? result) {
      if (!didPop) unawaited(_confirmExit());
    },
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: MotionSessionView(
        controller: _controller,
        exercise: _exercise,
        facts: MotionSessionFacts(
          stage: _stage,
          isExercise: _isExercise,
          driver: _camera.live,
          isRecording: _camera.isRecording,
          guidance: _guidance,
          secondsLeft: _secondsLeft,
          startsByItself: _startsByItself,
          startsWhenPlaced:
              _startsWhenPlaced && _stage == MotionSessionStage.placing,
          offersAutoStart: _offersAutoStart,
          isStuck: _isStuck,
          offersHelp: _isStuck && !_camera.isRecording,
          isSlowToOpen: _isSlowToOpen,
          isAway: _isAway,
          isSaved: _keeper.hasKept(_controller.repSerial),
          lostVideo: _lostVideo,
          pausedTooLong: _pausedTooLong,
          isCompleted: _isCompleted,
          problem: _problem,
          isSpeechOn: _preferences.speechEnabled,
        ),
        actions: MotionSessionActions(
          close: () => unawaited(_confirmExit()),
          start: _start,
          wait: _wait,
          startAutomatically: _startAutomatically,
          help: () => unawaited(_help()),
          pause: () => unawaited(_pause()),
          resume: _continue,
          ready: _endRest,
          skip: () => unawaited(_confirmSkip()),
          finish: () => unawaited(_confirmExit()),
          end: _finishEarly,
          toggleSpeech: () => _setSpeech(isOn: !_preferences.speechEnabled),
        ),
      ),
    ),
  );
}
