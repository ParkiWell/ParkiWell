import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';
import '../services/open_work.dart';
import '../utils/haptic_utils.dart';
import '../utils/orientation_policy.dart';
import '../utils/session_wakelock.dart';
import '../widgets/app_feedback.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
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
import 'motion_session_clock.dart';
import 'motion_session_cue.dart';
import 'motion_session_framing.dart';
import 'motion_session_history.dart';
import 'motion_session_launcher.dart' show singleExerciseRoutine;
import 'motion_session_notices.dart';
import 'motion_session_view.dart';
import 'motion_session_voice.dart';
import 'motion_simulated_camera.dart';
import 'motion_video_analyzer.dart' show MotionVideoSource;
import 'motion_voice_lines.dart' show countLine, restLine;

/// Opens the report on a finished recording. Matches [openRecordingReport].
typedef MotionReportOpener =
    Future<void> Function(
      BuildContext context, {
      required MotionExerciseDefinition exercise,
      required String videoPath,
      required MotionVideoSource source,
      bool replaceRoute,
      List<MotionPoseSample>? liveSamples,
      MotionSessionRecord? count,
      MotionReferenceLibrary? library,
      MotionSessionHistory? history,
    });

/// Set once a session has explained the ring and its marker. Someone who saw
/// the tutorial of an earlier version has it as well.
const String motionTipsGivenKey = 'parkiwell_motion_coach_practice_v1';

/// The live session: get in place, move with the guide, see how it went.
///
/// A single exercise and a routine look and work the same. An exercise is
/// also recorded and leads to a report on the recording. A routine has a
/// rest before each next exercise, records nothing, and leads to its own
/// results.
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

  /// Called once when a session completes, so it counts in the app's shared
  /// recovery tracking. The default logs it through the app.
  final Future<void> Function(MotionSessionRecord record)? onSessionLogged;
  final MotionReportOpener openReport;

  @override
  State<MotionSessionScreen> createState() => _MotionSessionScreenState();
}

class _MotionSessionScreenState extends State<MotionSessionScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin, OpenWorkPage {
  static const int _countdownFrom = 3;

  /// The recording goes on this long after the last repetition, so the file
  /// holds its end.
  static const Duration _tail = Duration(milliseconds: 900);

  final AppLogger _logger = AppLogger();
  late final MotionRoutineController _controller = MotionRoutineController(
    routine: widget.routine,
    library: widget.library,
    keepsSamples: _isExercise,
    usualRange: (String exerciseId) => usualRangeOf(
      exerciseId,
      (widget.history ?? MotionSessionHistory.shared).entries,
    ),
  );
  late final MotionSessionCamera _camera = MotionSessionCamera(
    createDriver: widget.driverFactory ?? _createDriver,
    wantsRecording: _isExercise,
  );
  MotionCaptureDriver _createDriver() => SimulatedMotionCamera.isNeeded
      ? SimulatedMotionCamera(
          currentExercise: () =>
              _controller.upcomingExercise ?? _controller.currentExercise,
        )
      : CameraMotionCaptureDriver();

  late final MotionCoachPreferences _preferences =
      widget.preferences ?? MotionCoachPreferences.shared;
  late final MotionSessionVoice _voice = MotionSessionVoice(
    speaker: widget.cueSpeaker ?? PlatformMotionCueSpeaker(),
    preferences: _preferences,
    onQuiet: _onQuiet,
  );

  late final MotionSessionClock _clock = MotionSessionClock(this);

  MotionSessionStage _currentStage = MotionSessionStage.opening;
  bool _isAsking = false;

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
    _absence.isAlone =
        _currentStage == MotionSessionStage.placing &&
        _controller.framingStatus == MotionFramingStatus.lookingForPerson;
  }

  /// Changes whenever the camera is opened or turned off, so work that
  /// waited across the change can tell that it is out of date.
  int _generation = 0;
  int? _countdown;
  Timer? _countdownTimer;
  bool _launching = false;
  bool _showsInstructions = false;
  int _handledReps = 0;
  int _handledCues = 0;
  int _announcedStep = -1;
  int _warnedStep = -1;
  Timer? _pauseTimer;
  late final MotionAbsenceLimit _absence = MotionAbsenceLimit(_turnOffUnused);

  /// Whether the session paused by itself because nobody was in view.
  bool _isAway = false;

  /// Whether the camera turned off because it had no use for a long time.
  bool _pausedTooLong = false;

  /// How many of [motionPictureTips] are still to come. None after the first
  /// session.
  int _tipsLeft = 0;

  /// Stays until the next repetition or correction.
  MotionMessage? _tip;
  MotionRoutinePhase _lastPhase = MotionRoutinePhase.framing;
  MotionProblem? _problem;

  bool get _isExercise => widget.recordedExercise != null;
  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);
  bool get _isResting =>
      _controller.phase == MotionRoutinePhase.rest && !_controller.isRestOver;

  bool get _isWaitingForNext => _controller.phase == MotionRoutinePhase.rest;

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
    unawaited(_loadGuidePoses());
    unawaited(_loadTips());
    unawaited(_openCamera());
  }

  void _onPreferences() {
    if (mounted) setState(() {});
  }

  Future<void> _loadTips() async {
    final SharedPreferences stored = await SharedPreferences.getInstance();
    if (stored.getBool(motionTipsGivenKey) ?? false) return;
    _tipsLeft = motionPictureTips.length;
  }

  /// The corrections show these. Without them the words still appear.
  Future<void> _loadGuidePoses() async {
    try {
      await widget.library.loadGuidePoses();
    } on Object catch (error, stackTrace) {
      _logger.warning('Guide poses failed to load', error, stackTrace);
    }
  }

  @override
  void dispose() {
    unawaited(releaseSessionWakelock());
    unawaited(SystemChrome.setPreferredOrientations(appPreferredOrientations));
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _pauseTimer?.cancel();
    _absence.isAlone = false;
    _preferences.removeListener(_onPreferences);
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    _clock.dispose();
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
    if (state != AppLifecycleState.resumed) return;
    // A session under way waits for the person to turn the camera back on.
    // Before it has started, or after a trip to the phone's settings, there
    // is nothing to protect and one tap less is needed.
    if ((_stage == MotionSessionStage.paused && !_controller.isStarted) ||
        (_stage == MotionSessionStage.error && _problem!.offersSettings)) {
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
    final bool newCue = _controller.cueSerial > _handledCues;
    _handledCues = _controller.cueSerial;
    if (newRep) _tap(HapticUtils.selectionClick);
    if (_stage == MotionSessionStage.moving) {
      if (_controller.isAway) {
        unawaited(_waitForReturn());
        return;
      }
      // A correction takes the place of the number, because both would run into
      // the next repetition.
      final bool isCorrected =
          newCue && (_controller.cue?.isCorrective ?? false);
      if (isCorrected) {
        _tip = null;
      } else if (newRep) {
        _tip = _nextTip();
        _sayCount();
      }
      _announce(newCue: newCue);
      if (_isResting) {
        _clock.drain(
          _controller.restRemainingSeconds,
          _controller.currentStep.restDurationS,
          still: _reduceMotion,
        );
      }
    }
    _lastPhase = _controller.phase;
    if (_controller.phase == MotionRoutinePhase.complete) {
      if (_stage == MotionSessionStage.finishing) return;
      unawaited(_isExercise ? _finishExercise() : _finishRoutine());
      return;
    }
    if (_stage == MotionSessionStage.moving && _controller.isRestOver) {
      _setUpNextExercise();
    }
    _syncCountdown();
    _voice.guide(_readGuidance);
    setState(() {});
  }

  /// What to say after this repetition in place of its number, or null.
  MotionMessage? _nextTip() {
    final MotionExerciseDefinition? recorded = widget.recordedExercise;
    if (recorded != null &&
        _controller.completedRepetitions ==
            recorded.minimumRecordingRepetitions &&
        _controller.completedRepetitions < _controller.targetRepetitions) {
      return motionMayStop;
    }
    if (_tipsLeft == 0) return null;
    _tipsLeft -= 1;
    if (_tipsLeft == 0) unawaited(_storeTipsGiven());
    return motionPictureTips[motionPictureTips.length - 1 - _tipsLeft];
  }

  Future<void> _storeTipsGiven() async =>
      (await SharedPreferences.getInstance()).setBool(motionTipsGivenKey, true);

  void _sayCount() {
    if (_tip case final MotionMessage tip) {
      _voice.sayNext(tip.sentence);
      return;
    }
    _voice.sayNext(
      countLine(_controller.completedRepetitions),
      // A number that comes late would be about an earlier repetition.
      patience: const Duration(seconds: 1),
    );
  }

  void _announce({required bool newCue}) {
    final MotionRoutinePhase phase = _controller.phase;
    if (phase == MotionRoutinePhase.rest) {
      if (_lastPhase == phase) return;
      _voice
        ..forgetGuidance()
        ..sayNext(restLine(_exercise), patience: const Duration(seconds: 12));
      return;
    }
    if (phase != MotionRoutinePhase.active) return;
    if (_controller.stepIndex != _announcedStep) {
      _announcedStep = _controller.stepIndex;
      _showsInstructions = false;
      _tip = null;
      _voice
        ..forgetGuidance()
        ..say(_exercise.instructions);
      return;
    }
    if (_warnedStep != _announcedStep && _controller.isNearTimeLimit) {
      // An unannounced end would surprise a slow mover mid-repetition.
      _warnedStep = _announcedStep;
      // The panel shows the same once nothing newer is there.
      _tip = null;
      _tap(HapticUtils.mediumImpact);
      _voice.sayNext(
        _controller.timeWarningSeconds == 30
            ? 'Thirty seconds left. The exercise will end automatically.'
            : 'Fifteen seconds left. The exercise will end automatically.',
        patience: const Duration(seconds: 12),
      );
      return;
    }
    final LiveExerciseCue? cue = _controller.cue;
    if (!newCue || cue == null) return;
    // The number already says that a repetition was counted.
    if (cue.text == _exercise.engineSpec.cues.positive) return;
    _voice.sayNext(cue.text);
  }

  /// The rest is over: the person gets into place for the next exercise, and
  /// the countdown starts it.
  void _setUpNextExercise() {
    _stage = MotionSessionStage.placing;
    _clock.clear();
    _voice
      ..forgetGuidance()
      ..say(_exercise.setupHint);
  }

  /// The framing problem to talk about now, or null when there is none.
  MotionMessage? get _guidance {
    final bool needed = switch (_stage) {
      MotionSessionStage.placing =>
        _countdown == null && !_launching && !_asking,
      MotionSessionStage.moving => !_isResting,
      _ => false,
    };
    // Hysteresis can leave isFramingReady false for a few frames after the
    // status itself recovers, so both have to agree that something is wrong.
    if (!needed ||
        _controller.isFramingReady ||
        _controller.framingStatus == MotionFramingStatus.ready) {
      return null;
    }
    return framingMessage(
      _controller,
      _exercise,
      midMovement: _stage == MotionSessionStage.moving,
      isAway: _isAway,
    );
  }

  String? _readGuidance() => mounted ? _guidance?.sentence : null;

  // Opening, pausing, and problems.

  Future<void> _openCamera() async {
    final int generation = ++_generation;
    bool current() => mounted && generation == _generation;
    // The person can end the session while the camera is still opening.
    bool wanted() => current() && _stage != MotionSessionStage.finishing;
    setState(() => _stage = MotionSessionStage.opening);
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
    unawaited(_camera.turnOff());
    _show(MotionProblem.trackingStopped);
  }

  /// Freezes the session: no countdown, no speech, and no engine time.
  void _stopForNow() {
    _cancelCountdown();
    _launching = false;
    _isAway = false;
    _controller.pause();
    _limitPause();
    _voice
      ..forgetGuidance()
      ..stop();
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

  /// Turns the camera off when the app leaves the screen.
  void _suspend() {
    // A finish already owns the recording it is closing.
    if (_stage == MotionSessionStage.error ||
        _stage == MotionSessionStage.finishing ||
        (_stage == MotionSessionStage.paused && !_camera.isOn)) {
      return;
    }
    ++_generation;
    unawaited(_camera.turnOff());
    _stopForNow();
    _pauseTimer?.cancel();
    setState(() {
      _stage = MotionSessionStage.paused;
      _pausedTooLong = false;
    });
  }

  /// Pauses at the person's request. A recording is held, which needs the
  /// camera to stay on. Without a recording the camera turns off.
  Future<void> _pause() async {
    if (_stage != MotionSessionStage.moving &&
        _stage != MotionSessionStage.placing) {
      return;
    }
    _stopForNow();
    setState(() => _stage = MotionSessionStage.paused);
    final bool held = await _camera.hold();
    if (held || !mounted || _stage != MotionSessionStage.paused) return;
    _suspend();
  }

  /// Pauses because nobody has been in view for a while. The camera stays on
  /// to see the person come back, and the countdown then goes on by itself.
  Future<void> _waitForReturn() async {
    _stopForNow();
    setState(() {
      _stage = MotionSessionStage.placing;
      _isAway = true;
    });
    _voice.guide(_readGuidance);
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

  /// Goes on from a pause. A rest simply runs on. An exercise first needs the
  /// person in place.
  void _returnToSession() {
    if (_isResting) {
      _pauseTimer?.cancel();
      _stage = MotionSessionStage.moving;
      _controller.resume();
      setState(() {});
      return;
    }
    setState(() => _stage = MotionSessionStage.placing);
    _syncCountdown();
    _voice.guide(_readGuidance);
  }

  // Countdown and start.

  /// Starts the countdown once the person has settled, and drops it when
  /// they leave the picture.
  void _syncCountdown() {
    if (_stage != MotionSessionStage.placing || _asking || _launching) return;
    if (_countdown != null) {
      if (!_controller.isFramingReady) _cancelCountdown();
      return;
    }
    // The count starts after the sentence in progress, which it would cut off.
    if (!_controller.isSettled || _voice.isSpeaking) return;
    _countdown = _countdownFrom;
    _tap(HapticUtils.selectionClick);
    // One recording says all three numbers, a second apart like the timer.
    _voice.say('Three. Two. One.');
    _clock.close(const Duration(seconds: _countdownFrom), still: _reduceMotion);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_stage != MotionSessionStage.placing) {
        setState(_cancelCountdown);
        return;
      }
      final int next = _countdown! - 1;
      if (next == 0) {
        unawaited(_go());
        return;
      }
      _tap(HapticUtils.selectionClick);
      setState(() => _countdown = next);
    });
  }

  /// A countdown that waited for the end of a sentence starts now.
  void _onQuiet() {
    if (!mounted || _countdown != null) return;
    _syncCountdown();
    if (_countdown != null) setState(() {});
  }

  void _cancelCountdown() {
    if (_countdown != null) _voice.stop();
    _countdownTimer?.cancel();
    _countdown = null;
    _clock.clear();
  }

  /// Starts the session, or goes on with it.
  Future<void> _go() async {
    if (_stage != MotionSessionStage.placing ||
        _launching ||
        !_controller.isFramingReady) {
      return;
    }
    _countdownTimer?.cancel();
    final int generation = _generation;
    setState(() {
      _launching = true;
      _countdown = null;
    });
    final bool ready = await _camera.record();
    // A pause or a question that came up meanwhile has ended the launch.
    if (!mounted || generation != _generation || !_launching) return;
    setState(() => _launching = false);
    _clock.clear();
    if (!ready) {
      unawaited(_openCamera());
      return;
    }
    // The controller reports the start while it happens. A session that was
    // still in the placing stage then would begin a second countdown.
    _stage = MotionSessionStage.moving;
    if (!_controller.isStarted) {
      _controller.start();
    } else if (_controller.isRestOver) {
      _controller.startNextStep();
    } else if (_controller.resume()) {
      _voice.say("Continue when you're ready.");
    } else {
      setState(() => _stage = MotionSessionStage.placing);
      return;
    }
    _isAway = false;
    _pauseTimer?.cancel();
    _tap(HapticUtils.mediumImpact);
    setState(() {});
  }

  // The end of a session.

  void _enterFinishing() {
    setState(() => _stage = MotionSessionStage.finishing);
    _pauseTimer?.cancel();
    _cancelCountdown();
    _clock.close(const Duration(milliseconds: 700), still: _reduceMotion);
    _voice.forgetGuidance();
    if (_controller.endedEarly ||
        _controller.phase != MotionRoutinePhase.complete) {
      _voice.say('Your session has ended.');
    } else {
      // The number of the last repetition comes first.
      _voice.sayNext('Your session has ended.');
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
    final MotionSessionRecord count = countOfExercise(
      widget.recordedExercise!,
      repetitions: _controller.completedRepetitions,
      endedEarly: !completed,
    );
    // The practice is saved first. The camera can take seconds to close, and
    // the device can close the app during that time.
    final Future<bool> saved = saveMotionRoutine(
      count,
      const <String, Object?>{},
      history: widget.history ?? MotionSessionHistory.shared,
      onLogged: widget.onSessionLogged,
    );
    final String videoPath = await _camera.finish(
      tail: completed ? _tail : Duration.zero,
    );
    await saved;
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

    // The evaluation is parsed exactly once. If the document itself cannot
    // be parsed there is nothing to show. Anything downstream of a
    // successful parse (saving) failing must not cost the person their
    // results.
    final MotionSessionRecord record;
    try {
      record = MotionSessionRecord.fromEvaluation(
        evaluation,
        completedAt: DateTime.now(),
        endedEarly: _controller.endedEarly,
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
          "Couldn't prepare your results, so this session was not saved.",
        );
        Navigator.of(context).pop();
      }
      return;
    }
    final bool saved = await saveMotionRoutine(
      record,
      evaluation,
      history: widget.history ?? MotionSessionHistory.shared,
      onLogged: widget.onSessionLogged,
    );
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
  Future<T?> _ask<T>(Future<T?> Function() question) async {
    _asking = true;
    if (_stage == MotionSessionStage.moving ||
        _stage == MotionSessionStage.placing) {
      _stopForNow();
      unawaited(_camera.hold());
      setState(() => _stage = MotionSessionStage.placing);
    }
    final T? answer = await question();
    _asking = false;
    return answer;
  }

  /// Goes on after a question, unless the session was not running before it or
  /// the camera turned off meanwhile.
  void _afterQuestion() {
    if (_stage == MotionSessionStage.placing) {
      _limitPause();
      _returnToSession();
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
        canFinish: _controller.canFinishEarly,
        isRecorded: _isExercise,
        wasPaused: wasPaused,
      ),
    );
    if (!mounted || _stage == MotionSessionStage.finishing) return;
    switch (answer) {
      case MotionExit.finish:
        _finishEarly();
      case MotionExit.discard:
        Navigator.of(context).pop();
      case MotionExit.resume || null:
        _afterQuestion();
    }
  }

  /// Asks before an exercise of a routine is left out, whether it is under way
  /// or still waits for the person to be in view.
  Future<void> _confirmSkip() async {
    if (_asking ||
        (_stage != MotionSessionStage.moving &&
            _stage != MotionSessionStage.placing)) {
      return;
    }
    final bool isUnderWay = _controller.phase == MotionRoutinePhase.active;
    final bool isLast =
        _controller.stepIndex + (_isWaitingForNext ? 2 : 1) ==
        _controller.stepCount;
    final bool? skip = await _ask(
      () => showMotionChoice<bool>(
        context,
        title: 'Skip ${_exercise.shortTitle.toLowerCase()}?',
        body: isUnderWay && _controller.completedRepetitions > 0
            ? 'The repetitions you completed in this exercise still count.'
            : isLast
            ? 'This is the last exercise, so the routine ends.'
            : 'The routine goes on with the next exercise.',
        choices: const <MotionChoice<bool>>[
          MotionChoice<bool>('Continue exercise', false, isPrimary: true),
          MotionChoice<bool>('Skip exercise', true),
        ],
      ),
    );
    if (!mounted || _stage == MotionSessionStage.finishing) return;
    if (skip != true) {
      _afterQuestion();
      return;
    }
    if (isUnderWay) {
      final bool waits = _stage == MotionSessionStage.paused;
      _stage = MotionSessionStage.moving;
      _controller.skipCurrentStep();
      if (_controller.phase == MotionRoutinePhase.complete) return;
      waits
          ? setState(() => _stage = MotionSessionStage.paused)
          : _returnToSession();
      return;
    }
    _controller.skipUpcomingStep();
    if (_controller.phase == MotionRoutinePhase.complete ||
        _stage == MotionSessionStage.paused) {
      return;
    }
    _setUpNextExercise();
    setState(() {});
  }

  void _setSpeech({required bool isOn}) {
    unawaited(_preferences.setSpeechEnabled(isOn));
    if (isOn) return;
    _voice.stop();
    // A countdown may have waited for the sentence that was cut off.
    _onQuiet();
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
        stage: _stage,
        controller: _controller,
        exercise: _exercise,
        library: widget.library,
        isExercise: _isExercise,
        driver: _camera.live,
        isRecording: _camera.isRecording,
        clock: _clock.gauge,
        countdown: _countdown,
        isLaunching: _launching,
        guidance: _guidance,
        tip: _tip,
        problem: _problem,
        showsInstructions: _showsInstructions,
        onGuide: () {
          _tap(HapticUtils.selectionClick);
          setState(() => _showsInstructions = !_showsInstructions);
        },
        onClose: () => unawaited(_confirmExit()),
        onStart: () => unawaited(_go()),
        onPause: () => unawaited(_pause()),
        onContinue: _continue,
        onSkip: () => unawaited(_confirmSkip()),
        onSkipRest: () {
          _tap(HapticUtils.lightImpact);
          _controller.skipRest();
        },
        onFinish: () => unawaited(_confirmExit()),
        onEnd: _finishEarly,
        isAway: _isAway,
        pausedTooLong: _pausedTooLong,
        isSpeechOn: _preferences.speechEnabled,
        onSpeech: () => _setSpeech(isOn: !_preferences.speechEnabled),
      ),
    ),
  );
}
