import 'dart:async';
import 'dart:math' as math;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:motion_engine/motion_engine.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../utils/haptic_utils.dart';
import '../utils/orientation_policy.dart';
import '../utils/session_wakelock.dart';
import 'motion_analysis.dart' show motionCoachAvailable;
import 'motion_capture_driver.dart';
import 'motion_coach_consent.dart';
import 'motion_coach_layout.dart';
import 'motion_coach_practice.dart';
import 'motion_coach_preferences.dart';
import 'motion_coach_session.dart';
import 'motion_cue_speaker.dart';
import 'motion_exercise_catalog.dart';
import 'motion_pose_bridge.dart';
import 'motion_pose_compare.dart';
import 'motion_reference_library.dart';
import 'motion_routine_controller.dart';
import 'motion_session_camera.dart';
import 'motion_session_cue.dart';
import 'motion_session_framing.dart';
import 'motion_session_gauge.dart';
import 'motion_session_notices.dart';
import 'motion_session_outline.dart';
import 'motion_session_panel.dart';
import 'motion_session_panels.dart' show MotionExerciseName;
import 'motion_session_stage.dart';
import 'motion_session_voice.dart';
import 'motion_simulated_camera.dart';
import 'motion_tutorial_instructor.dart';

/// The steps, one for each of [motionTutorialTopics].
enum _Step { place, raise, pace, suggestion }

/// What is happening inside a step.
enum _Moment {
  /// The instructor fills the screen and does the movement.
  watch,

  /// The person does it. The step ends when they have.
  act,

  /// The result stays on screen for a moment before the next step.
  done,
}

enum _Page { welcome, opening, live, cameraOff, problem, practice, finished }

/// Teaches a session by doing one.
///
/// A real instructor shows each step, and the person then does it in front of
/// the camera. Nobody has to come back to the phone in between: a step ends
/// when the coach has seen the movement, and the words are spoken as well.
/// The camera, the ring, and the correction are those of a session. Nothing is
/// recorded or saved.
class MotionTutorialScreen extends StatefulWidget {
  /// The screen disposes [instructor].
  ///
  /// [library] must already hold the template and the demonstration of the
  /// arm raise, and the guide poses.
  const MotionTutorialScreen({
    super.key,
    required this.instructor,
    required this.library,
    required this.loop,
    this.driverFactory,
    this.cueSpeaker,
    this.preferences,
  });

  final TutorialInstructor instructor;
  final MotionReferenceLibrary library;
  final MotionDemonstrationLoop loop;

  final MotionCaptureDriverFactory? driverFactory;
  final MotionCueSpeaker? cueSpeaker;
  final MotionCoachPreferences? preferences;

  @override
  State<MotionTutorialScreen> createState() => _MotionTutorialScreenState();
}

class _MotionTutorialScreenState extends State<MotionTutorialScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const MotionExerciseDefinition _exercise = seatedArmRaiseExercise;

  /// One repetition of the instructor.
  static const Duration _repetition = Duration(milliseconds: 5200);

  /// How far the instructor raises the arms to show a small movement.
  static const double _half = 0.5;

  /// A movement below this share of the full range counts as a small one.
  static const double _smallBelow = 0.8;

  final AppLogger _logger = AppLogger();
  late final MotionRoutineController _controller = MotionRoutineController(
    // The tutorial ends by its own steps. These limits only protect against
    // one that is left running.
    routine: RoutineDefinition(
      routineId: 'tutorial',
      routineVersion: 1,
      displayName: 'Tutorial',
      steps: <RoutineStepDefinition>[
        RoutineStepDefinition(
          exerciseId: _exercise.exerciseId,
          targetRepetitions: 100,
          maximumDurationS: 1800,
          restDurationS: 0,
        ),
      ],
    ),
    library: widget.library,
  );
  late final MotionSessionCamera _camera = MotionSessionCamera(
    createDriver:
        widget.driverFactory ??
        () => SimulatedMotionCamera.isNeeded
            ? SimulatedMotionCamera(
                currentExercise: () => _exercise,
                movementSize: () =>
                    _step == _Step.suggestion && _smallPose == null ? 0.5 : 1,
              )
            : CameraMotionCaptureDriver(),
    wantsRecording: false,
  );
  late final MotionCoachPreferences _preferences =
      widget.preferences ?? MotionCoachPreferences.shared;
  late final MotionSessionVoice _voice = MotionSessionVoice(
    speaker: widget.cueSpeaker ?? PlatformMotionCueSpeaker(),
    preferences: _preferences,
  );

  /// Runs once per repetition of the instructor.
  late final AnimationController _show = AnimationController(
    vsync: this,
    duration: _repetition,
  )..addListener(_onShow);

  /// Height of the instructor's arms.
  final ValueNotifier<double> _lift = ValueNotifier<double>(0);
  final ValueNotifier<MotionGauge> _showGauge = ValueNotifier<MotionGauge>(
    MotionGauge.idle,
  );

  _Page _currentPage = _Page.welcome;

  _Page get _page => _currentPage;
  set _page(_Page page) {
    _currentPage = page;
    _limitAbsence();
  }

  _Step _step = _Step.place;
  _Moment _moment = _Moment.act;
  MotionProblem? _problem;
  MotionMessage? _message;

  /// Changes with every step and every camera, so work that waited can tell
  /// that it is out of date.
  int _run = 0;
  int _cameraRun = 0;

  /// Repetitions counted before this step.
  int _countedBefore = 0;

  /// The furthest point of the movement under way.
  double _peak = 0;
  List<Offset>? _peakPose;

  /// The small movement that the suggestion is about.
  List<Offset>? _smallPose;
  double _smallPeak = 0;

  late final MotionAbsenceLimit _absence = MotionAbsenceLimit(_showCameraOff);

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    unawaited(acquireSessionWakelock());
    unawaited(
      SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]),
    );
    WidgetsBinding.instance.addObserver(this);
    _controller
      ..addListener(_onController)
      ..gauge.addListener(_onGauge);
    if (!_preferences.isLoaded) unawaited(_preferences.load());
    unawaited(_voice.initialize());
  }

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_reduceMotion) {
      _lift.value = 1;
    } else {
      unawaited(_show.repeat());
    }
  }

  @override
  void dispose() {
    _run += 1;
    _absence.isAlone = false;
    unawaited(releaseSessionWakelock());
    unawaited(SystemChrome.setPreferredOrientations(appPreferredOrientations));
    WidgetsBinding.instance.removeObserver(this);
    _show.dispose();
    _controller
      ..removeListener(_onController)
      ..gauge.removeListener(_onGauge)
      ..dispose();
    _voice.dispose();
    _lift.dispose();
    _showGauge.dispose();
    widget.instructor.dispose();
    unawaited(_camera.turnOff());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (_page == _Page.live || _page == _Page.opening) _showCameraOff();
    } else if (state == AppLifecycleState.resumed &&
        _page == _Page.problem &&
        _problem!.offersSettings) {
      unawaited(_openCamera());
    }
  }

  void _tap(VoidCallback haptic) {
    if (_preferences.hapticsEnabled) haptic();
  }

  // The camera.

  void _showCameraOff() {
    _stop();
    setState(() => _page = _Page.cameraOff);
  }

  /// The camera is on only while the page is live.
  void _limitAbsence() => _absence.isAlone =
      _page == _Page.live &&
      _controller.framingStatus == MotionFramingStatus.lookingForPerson;

  Future<void> _begin() async {
    if (!await ensureMotionCoachConsent(context) || !mounted) return;
    await _openCamera();
  }

  Future<void> _openCamera() async {
    final int camera = ++_cameraRun;
    bool current() => mounted && camera == _cameraRun;
    _show.stop();
    setState(() => _page = _Page.opening);
    try {
      await _camera.open(
        (MotionPoseSample sample) {
          if (current()) _onSample(sample);
        },
        onPersistentFailure: () {
          if (current()) _fail(MotionProblem.trackingStopped);
        },
      );
      if (!current()) return;
      setState(() => _page = _Page.live);
      // After a break the person has to get into view again. The step they
      // were on starts over from there.
      _enter(_step);
    } on Object catch (error, stackTrace) {
      _logger.warning('Tutorial camera could not open', error, stackTrace);
      if (current()) _fail(MotionProblem.fromCamera(error));
    }
  }

  void _fail(MotionProblem problem) {
    _stop();
    setState(() {
      _page = _Page.problem;
      _problem = problem;
    });
  }

  /// Turns the camera, the voice, and every timer off.
  void _stop() {
    _run += 1;
    _cameraRun += 1;
    _show.stop();
    _controller.reset();
    _voice
      ..forgetGuidance()
      ..stop();
    unawaited(_camera.turnOff());
  }

  // Steps.

  void _enter(_Step step) {
    final int run = ++_run;
    _voice.forgetGuidance();
    setState(() {
      _step = step;
      _moment = step == _Step.place ? _Moment.act : _Moment.watch;
      _message = null;
      _smallPose = null;
      _smallPeak = 0;
      _forgetMovement();
    });
    if (step == _Step.place) {
      _voice.guide(_readGuidance);
      _onController();
      return;
    }
    unawaited(_watch(run));
  }

  /// The instructor shows the movement, and then it is the person's turn.
  Future<void> _watch(int run) async {
    final Future<void> spoken = _say(switch (_step) {
      _Step.place || _Step.raise =>
        'Watch the instructor. The ring fills as the arms go up, and the '
            'check mark shows the full range.',
      _Step.pace =>
        "Now move with the instructor. The white marker shows the "
            "instructor's pace.",
      _Step.suggestion =>
        'Next, see how a suggestion works. The instructor raises both arms '
            'only halfway.',
    });
    if (_reduceMotion) {
      _lift.value = _step == _Step.suggestion ? _half : 1;
      _publishShow();
      await Future<void>.delayed(const Duration(seconds: 3));
    } else {
      try {
        await _show.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    await spoken;
    if (!mounted || run != _run) return;
    if (!_controller.isStarted) _controller.start();
    _countedBefore = _controller.repSerial;
    setState(() {
      _moment = _Moment.act;
      _forgetMovement();
    });
    _tap(HapticUtils.mediumImpact);
    if (_step == _Step.raise && !_reduceMotion) unawaited(_show.repeat());
    if (_step == _Step.pace) _lift.value = 0;
    unawaited(
      _say(switch (_step) {
        _Step.place ||
        _Step.raise => 'Your turn. Raise both arms, then lower them.',
        _Step.pace =>
          'Your turn. Raise your arms, and the instructor moves with you. Do two '
              'repetitions.',
        _Step.suggestion =>
          'Your turn. Raise your arms only halfway, then lower them.',
      }),
    );
  }

  /// Shows [praise] and goes on once it has been read and heard.
  Future<void> _complete(String praise, {String? spoken}) async {
    if (_moment == _Moment.done) return;
    final int run = ++_run;
    _show.stop();
    _voice.forgetGuidance();
    _tap(HapticUtils.success);
    setState(() {
      _moment = _Moment.done;
      _smallPose = null;
      _message = MotionMessage(
        tone: MotionMessageTone.praise,
        text: praise,
        icon: AppIcons.check,
      );
    });
    await Future.wait(<Future<void>>[
      _say(spoken ?? '$praise.'),
      Future<void>.delayed(const Duration(milliseconds: 2200)),
    ]);
    if (mounted && run == _run) await _next();
  }

  Future<void> _next() async {
    if (_step.index + 1 < _Step.values.length) {
      _enter(_Step.values[_step.index + 1]);
      return;
    }
    _run += 1;
    _cameraRun += 1;
    _show.stop();
    unawaited(_camera.turnOff());
    _lift.value = 1;
    setState(() => _page = _Page.finished);
    await _say(
      'The tutorial is complete. During a session, tap the pause button '
      'whenever you need a break.',
    );
  }

  Future<void> _chooseTopic() async {
    final int? topic = await showMotionChoice<int>(
      context,
      title: 'Choose a topic',
      body: 'The tutorial continues from there.',
      choices: <MotionChoice<int>>[
        for (final (int index, String topic) in motionTutorialTopics.indexed)
          MotionChoice<int>(topic, index, isPrimary: index == _step.index),
      ],
    );
    if (topic == null || !mounted) return;
    setState(() => _step = _Step.values[topic]);
  }

  void _skipStep() {
    _voice.stop();
    _tap(HapticUtils.selectionClick);
    unawaited(_next());
  }

  Future<void> _close() async {
    _run += 1;
    _cameraRun += 1;
    _voice.stop();
    final NavigatorState navigator = Navigator.of(context);
    await _camera.turnOff();
    if (mounted) navigator.pop();
  }

  /// The same steps for someone who does not want the camera.
  void _goWithoutCamera() {
    _stop();
    setState(() => _page = _Page.practice);
  }

  /// Says [text] and completes when it has ended.
  Future<void> _say(String text) async {
    _voice.say(text);
    // A phone call can hold a sentence, and the tutorial must go on.
    for (int i = 0; i < 120 && mounted && _voice.isSpeaking; i += 1) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  // What the person does.

  void _onSample(MotionPoseSample sample) {
    _controller.handleSample(sample);
    final MotionGauge gauge = _controller.gauge.value;
    if (_moment != _Moment.act || !gauge.isTracking) return;
    if (gauge.progress > _peak) {
      _peak = gauge.progress;
      _peakPose = _bodyIn(sample) ?? _peakPose;
    }
    if (_step == _Step.suggestion && _smallPose != null) {
      // Farther than before is what was asked for. The full range is not a
      // goal that everyone can reach.
      if (_peak >= math.min(0.97, _smallPeak + 0.2)) {
        unawaited(_complete('Your range of motion increased'));
      }
      return;
    }
    if (gauge.progress < 0.12 && _peak > 0.14) _endMovement();
  }

  /// The body in pixels, mirrored like the preview.
  static List<Offset>? _bodyIn(MotionPoseSample sample) {
    final List<MotionPoseLandmark>? marks =
        sample.detection.normalizedLandmarks;
    if (marks == null || marks.length != 33) return null;
    return <Offset>[
      for (final MotionPoseLandmark mark in marks)
        Offset((1 - mark.x) * sample.frameWidth, mark.y * sample.frameHeight),
    ];
  }

  void _forgetMovement() {
    _peak = 0;
    _peakPose = null;
  }

  void _endMovement() {
    final double peak = _peak;
    final List<Offset>? pose = _peakPose;
    _forgetMovement();
    if (_step == _Step.suggestion) {
      if (peak >= _smallBelow) {
        _tell(
          'Raise your arms only halfway',
          spoken:
              'That was a full movement. Try raising your arms only halfway.',
        );
        return;
      }
      _tap(HapticUtils.selectionClick);
      setState(() {
        _smallPose = pose;
        _smallPeak = peak;
        _message = const MotionMessage(
          tone: MotionMessageTone.adjust,
          text: 'Raise your arms a little higher',
          detail: 'Only if comfortable.',
          icon: AppIcons.add,
        );
      });
      unawaited(
        _say(
          'Orange shows your movement, and blue shows the guide. Raise your '
          'arms a little higher, if comfortable.',
        ),
      );
      return;
    }
    // The count follows the end of a movement by a moment.
    final int run = _run;
    final int counted = _controller.repSerial;
    Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || run != _run || _moment != _Moment.act) return;
      if (_controller.repSerial > counted || peak >= _smallBelow) return;
      _tell(
        'Raise your arms a little higher',
        detail: 'Only if comfortable.',
        spoken:
            'That movement was too small to count. Raise your arms a little '
            'higher, if comfortable.',
      );
    });
  }

  void _tell(String text, {required String spoken, String? detail}) {
    setState(
      () => _message = MotionMessage(
        tone: MotionMessageTone.notice,
        text: text,
        detail: detail,
      ),
    );
    unawaited(_say(spoken));
  }

  int get _counted => _controller.repSerial - _countedBefore;

  void _onController() {
    if (!mounted) return;
    _limitAbsence();
    if (_page != _Page.live) return;
    if (_moment == _Moment.act) {
      switch (_step) {
        case _Step.place:
          if (_controller.isSettled) {
            unawaited(_complete("You're in view", spoken: _inPlace));
          }
        case _Step.raise:
          if (_counted >= 1) {
            unawaited(
              _complete(
                '1 repetition counted',
                spoken: 'One repetition counted.',
              ),
            );
          }
        case _Step.pace:
          if (_counted >= 2) {
            unawaited(
              _complete(
                '2 repetitions counted',
                spoken: 'Two repetitions counted.',
              ),
            );
          } else if (_counted == 1) {
            _tap(HapticUtils.selectionClick);
          }
        case _Step.suggestion:
          break;
      }
      _voice.guide(_readGuidance);
    }
    setState(() {});
  }

  static const String _inPlace = "You're in view.";

  /// The framing problem to talk about now, or null when there is none.
  MotionMessage? get _guidance =>
      _page != _Page.live ||
          _moment != _Moment.act ||
          _controller.isFramingReady ||
          _controller.framingStatus == MotionFramingStatus.ready
      ? null
      : framingMessage(
          _controller,
          _exercise,
          midMovement: _step != _Step.place,
        );

  String? _readGuidance() => mounted ? _guidance?.voiced : null;

  // The instructor.

  void _onShow() {
    final double wave = (1 - math.cos(_show.value * 2 * math.pi)) / 2;
    final bool small =
        _page == _Page.live &&
        _step == _Step.suggestion &&
        _moment == _Moment.watch;
    _lift.value = wave * (small ? _half : 1);
    _publishShow();
  }

  void _publishShow() => _showGauge.value = MotionGauge(
    progress: _lift.value,
    guide: _lift.value,
    reached: _lift.value > 0.97,
    isTracking: true,
  );

  /// During the pace step the instructor follows the guide of the engine, as
  /// the white marker does. The guide returns to rest at once when a movement
  /// ends early, and the arms take a few frames for it.
  void _onGauge() {
    if (_page == _Page.live &&
        _step == _Step.pace &&
        _moment != _Moment.watch) {
      final double change = _controller.gauge.value.guide - _lift.value;
      _lift.value += change.clamp(-0.12, 0.12);
    }
  }

  // Pictures and words.

  @override
  Widget build(BuildContext context) => PopScope<void>(
    // The next screen may open the camera, so this one lets go of it before it
    // leaves.
    canPop: _camera.live == null,
    onPopInvokedWithResult: (bool didPop, _) {
      if (!didPop) unawaited(_close());
    },
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: MotionSpokenAloud(
        isOn: _speaksAloud,
        child: Scaffold(
          backgroundColor: motionNight,
          body: switch (_page) {
            _Page.welcome => _buildWelcome(),
            _Page.finished => _buildFinished(),
            _Page.practice => MotionCoachPractice(
              instructor: widget.instructor,
              loop: widget.loop,
              guidePose: widget.library.guidePoses?[_exercise.exerciseId],
              firstTopic: _step.index,
            ),
            _Page.cameraOff || _Page.problem => _buildNotice(),
            _Page.opening || _Page.live => Column(
              children: <Widget>[
                Expanded(child: _buildPicture()),
                _buildPanel(),
              ],
            ),
          },
        ),
      ),
    ),
  );

  /// The practice without the camera has no voice of its own.
  bool get _speaksAloud =>
      _preferences.speechEnabled && _page != _Page.practice;

  Widget _instructorPage({
    required String title,
    required String body,
    required List<Widget> actions,
  }) => MotionNoticePage(
    onClose: () => unawaited(_close()),
    picture: ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: TutorialInstructorView(instructor: widget.instructor, lift: _lift),
    ),
    title: title,
    body: body,
    actions: actions,
  );

  Widget _buildWelcome() => _instructorPage(
    title: _step == _Step.place
        ? 'Learn with an instructor'
        : motionTutorialTopics[_step.index],
    body:
        'The instructor shows each step, and then you do it in front of the '
        'camera.\n\n'
        'Sit in a stable chair with room to raise your arms. Nothing is '
        'recorded.',
    actions: <Widget>[
      if (motionCoachAvailable)
        MotionCapsuleButton(
          label: 'Start with the camera',
          onPressed: () => unawaited(_begin()),
        ),
      MotionCapsuleButton(
        label: 'Practice without the camera',
        isPrimary: !motionCoachAvailable,
        onPressed: _goWithoutCamera,
      ),
      MotionCapsuleButton(
        label: 'Choose a topic',
        isPrimary: false,
        onPressed: () => unawaited(_chooseTopic()),
      ),
    ],
  );

  Widget _buildFinished() => _instructorPage(
    title: 'Tutorial complete',
    body:
        'During a session, tap the pause button whenever you need a break. You '
        'can then resume or end the session.',
    actions: <Widget>[
      MotionCapsuleButton(label: 'Done', onPressed: () => unawaited(_close())),
    ],
  );

  Widget _buildNotice() {
    final MotionProblem? problem = _page == _Page.problem ? _problem : null;
    return MotionNoticePage(
      onClose: () => unawaited(_close()),
      picture: const Icon(AppIcons.camera, size: 96, color: motionFollow),
      title: problem?.title ?? 'The camera is off',
      body:
          problem?.body ??
          "Open the camera when you're ready to get into position.",
      actions: <Widget>[
        if (problem?.offersSettings ?? false)
          MotionCapsuleButton(
            label: 'Open device settings',
            onPressed: () => unawaited(AppSettings.openAppSettings()),
          )
        else if (problem?.remedy != MotionRemedy.none)
          MotionCapsuleButton(
            label: problem == null ? 'Open the camera' : 'Try again',
            onPressed: () => unawaited(_openCamera()),
          ),
        MotionCapsuleButton(
          label: 'Practice without the camera',
          isPrimary: problem?.remedy == MotionRemedy.none,
          onPressed: _goWithoutCamera,
        ),
      ],
    );
  }

  Widget _buildPicture() {
    final MotionCaptureDriver? driver = _camera.live;
    final bool watching = _moment == _Moment.watch;
    final double top = MotionGaugeRing.topInset(context);
    return MotionPictureFrame(
      aspectRatio: driver?.aspectRatio ?? 4 / 3,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final double tile = (box.maxHeight * 0.3).clamp(120.0, 210.0);
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (driver != null)
                MotionCameraView(
                  driver: driver,
                  controller: _controller,
                  exercise: _exercise,
                ),
              if (driver != null &&
                  _moment == _Moment.act &&
                  !_controller.isFramingReady)
                Padding(
                  padding: EdgeInsets.only(top: top),
                  child: MotionBodyOutline(posture: _exercise.posture),
                ),
              // The lower corner is beside the chair, where it covers neither
              // raised arms nor the face. The correction needs that place.
              if (_page == _Page.live &&
                  _step != _Step.place &&
                  _smallPose == null)
                AnimatedPositioned(
                  duration: Duration(milliseconds: _reduceMotion ? 0 : 420),
                  curve: Curves.easeInOutCubic,
                  top: watching
                      ? 0
                      : box.maxHeight - tile - MotionGaugeRing.inset - 18,
                  right: watching ? 0 : MotionGaugeRing.inset + 18,
                  width: watching ? box.maxWidth : tile * 1.12,
                  height: watching ? box.maxHeight : tile,
                  child: _InstructorTile(
                    instructor: widget.instructor,
                    lift: _lift,
                    isLarge: watching,
                  ),
                ),
              MotionGaugeRing(
                gauge: watching ? _showGauge : _controller.gauge,
                showGuide:
                    _step == _Step.pace && _page == _Page.live && !watching,
                showGoal: _step != _Step.place,
              ),
              if (_step == _Step.suggestion) _buildCorrection(top),
              Positioned(
                left: MotionGaugeRing.inset + 18,
                top: top + 26,
                // These lie over the picture and must not cover it.
                width: 190,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      MotionCloseButton(onPressed: () => unawaited(_close())),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: 124,
                        child: MotionRoutineProgress(
                          current: _step.index + 1,
                          total: _Step.values.length,
                          part: 'Step',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCorrection(double top) => Padding(
    padding: EdgeInsets.fromLTRB(
      MotionGaugeRing.inset + 16,
      top + 40,
      MotionGaugeRing.inset + 16,
      MotionGaugeRing.inset + 16,
    ),
    child: MotionWhileStill(
      gauge: _controller.gauge,
      builder: (BuildContext context, {required bool isStill}) =>
          MotionCorrectionCard(
            // It steps aside while the arms are moving.
            you: isStill ? _smallPose : null,
            guide: widget.library.guidePoses?[_exercise.exerciseId],
            exercise: _exercise,
          ),
    ),
  );

  String get _headline => switch ((_step, _moment)) {
    (_Step.place, _) => 'Sit where the camera can see you',
    (_Step.raise, _Moment.watch) => 'Watch the instructor',
    (_Step.raise, _) => 'Raise both arms, then lower them',
    (_Step.pace, _Moment.watch) => 'Next, move with the instructor',
    (_Step.pace, _) => 'Raise your arms with the instructor',
    (_Step.suggestion, _Moment.watch) => 'See how a suggestion works',
    (_Step.suggestion, _) => 'Raise your arms only halfway',
  };

  /// The spoken explanation in writing, for a session without speech.
  String? get _help => switch ((_step, _moment)) {
    (_Step.place, _) => framingHelp(_controller),
    (_Step.raise, _Moment.watch) =>
      'The ring fills up to the check mark at full range.',
    (_Step.pace, _Moment.watch) =>
      "The white marker shows the instructor's pace.",
    (_Step.suggestion, _Moment.watch) =>
      'The instructor raises both arms only halfway.',
    _ => null,
  };

  Widget _buildPanel() {
    if (_page == _Page.opening) {
      return const MotionSessionPanel(
        headline: MotionPlainHeadline(text: 'Starting the camera'),
        status: MotionExerciseName(exercise: _exercise),
      );
    }
    final MotionMessage? message = _guidance ?? _message;
    final int goal = _step == _Step.pace ? 2 : 1;
    final bool counts =
        (_step == _Step.raise || _step == _Step.pace) &&
        _moment != _Moment.watch;
    return MotionSessionPanel(
      headline: message == null
          ? MotionPlainHeadline(text: _headline, isSpoken: true)
          : MotionMessageBand(message: message),
      status: counts
          ? MotionBigNumber(
              value: math.min(_counted, goal),
              target: goal,
              label: '${math.min(_counted, goal)} of $goal repetitions',
            )
          : MotionExerciseName(exercise: _exercise, help: _help),
      side: MotionCapsuleButton(
        label: 'Skip step',
        isPrimary: false,
        onPressed: _skipStep,
      ),
    );
  }
}

/// The instructor over the camera: the whole picture during a demonstration,
/// and a corner of it while the person moves.
class _InstructorTile extends StatelessWidget {
  const _InstructorTile({
    required this.instructor,
    required this.lift,
    required this.isLarge,
  });

  final TutorialInstructor instructor;
  final ValueNotifier<double> lift;
  final bool isLarge;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Instructor',
    image: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(isLarge ? 0 : 22),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          TutorialInstructorView(
            instructor: instructor,
            lift: lift,
            showJoints: isLarge,
            showCredit: isLarge,
          ),
          if (!isLarge)
            Align(
              alignment: Alignment.bottomCenter,
              child: ColoredBox(
                color: motionNight.withValues(alpha: 0.72),
                child: SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    // The tile keeps one size, so its label does too.
                    child: Text(
                      'Instructor',
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: Theme.of(
                        context,
                      ).textTheme.labelMedium!.copyWith(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
