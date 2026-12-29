import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import 'motion_body_painter.dart';
import 'motion_coach_layout.dart';
import 'motion_demonstration_view.dart' show GuideFigureTones;
import 'motion_exercise_catalog.dart';
import 'motion_pose_compare.dart';
import 'motion_reference_library.dart';
import 'motion_session_cue.dart';
import 'motion_session_gauge.dart';
import 'motion_session_notices.dart' show MotionButtonStack;
import 'motion_session_outline.dart';
import 'motion_session_stage.dart';
import 'motion_session_panel.dart';

/// Set once someone has finished or skipped the practice.
const String motionPracticeDoneKey = 'parkiwell_motion_coach_practice_v1';

/// Offer the practice before the first session with the camera.
///
/// Completes when the person may go on. A failure to load the practice never
/// keeps anyone from a session.
Future<void> showFirstMotionPractice(
  BuildContext context,
  MotionReferenceLibrary library,
) async {
  final SharedPreferences preferences = await SharedPreferences.getInstance();
  if (preferences.getBool(motionPracticeDoneKey) ?? false) return;
  if (!context.mounted) return;
  await openMotionPractice(context, library: library, leadsToSession: true);
}

/// Open the practice, which needs neither the camera nor a consent. Says so
/// when it cannot load, unless a session follows either way.
Future<void> openMotionPractice(
  BuildContext context, {
  MotionReferenceLibrary? library,
  bool leadsToSession = false,
}) async {
  final MotionReferenceLibrary source =
      library ?? MotionReferenceLibrary.shared;
  final MotionDemonstrationLoop loop;
  try {
    loop = await source.loadDemonstration(seatedArmRaiseExercise.exerciseId);
    await source.loadGuidePoses();
  } on Object catch (error, stackTrace) {
    AppLogger().warning('Coach practice failed to load', error, stackTrace);
    if (!leadsToSession && context.mounted) {
      showAppMessage(
        context,
        'Couldn’t open the practice without the camera. Try again.',
      );
    }
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => MotionCoachPractice(
        loop: loop,
        guidePose: source.guidePoses?[seatedArmRaiseExercise.exerciseId],
        leadsToSession: leadsToSession,
      ),
    ),
  );
  await (await SharedPreferences.getInstance()).setBool(
    motionPracticeDoneKey,
    true,
  );
}

/// The lessons, in the order in which a session shows the same things.
enum _Lesson { place, ring, pace, correction }

/// A session with a drawn figure that the person moves.
///
/// Every lesson has a button for its movement and one that plays it, so
/// nobody has to drag. A finger on the figure works as well.
///
/// It uses the ring, the messages, and the comparison of a real session, so
/// what someone learns here looks the same with the camera on.
class MotionCoachPractice extends StatefulWidget {
  const MotionCoachPractice({
    super.key,
    required this.loop,
    required this.guidePose,
    this.leadsToSession = false,
  });

  /// The seated arm raise.
  final MotionDemonstrationLoop loop;
  final List<Offset>? guidePose;

  /// Whether the camera opens after the last lesson.
  final bool leadsToSession;

  @override
  State<MotionCoachPractice> createState() => _MotionCoachPracticeState();
}

class _MotionCoachPracticeState extends State<MotionCoachPractice>
    with TickerProviderStateMixin {
  static const Duration _guideCycle = Duration(milliseconds: 5200);

  /// How far the arms may be from the guide while still counting as together.
  static const double _together = 0.3;
  static const double _togetherSeconds = 3.5;

  late final _LiftedFigure _figure = _LiftedFigure(widget.loop);

  /// The arms from 0 at rest to 1 at the top. In the first lesson it is the
  /// distance from the camera, from 0 too close to 1 in place.
  late final AnimationController _lift = AnimationController(vsync: this)
    ..addListener(_onLift);
  late final AnimationController _guide = AnimationController(
    vsync: this,
    duration: _guideCycle,
  )..addListener(_onGuide);
  final ValueNotifier<MotionGauge> _gauge = ValueNotifier<MotionGauge>(
    const MotionGauge(progress: 0, guide: 0, reached: false, isTracking: true),
  );

  _Lesson _lesson = _Lesson.place;
  bool _done = false;
  bool _reached = false;
  double _followed = 0;
  Duration _lastGuide = Duration.zero;
  MotionMessage? _message;
  List<Offset>? _smallPose;
  bool _demonstrating = false;

  /// Where the movement button is taking the arms, or null.
  double? _heading;

  /// Changes with every lesson, so a demonstration that is still running can
  /// tell that it is out of date.
  int _run = 0;

  /// Shorter screens scroll the words under the picture at every text size.
  static const double _shortScreen = 640;
  final ScrollController _scroll = ScrollController();

  /// Brings the picture back into view when something moves in it.
  void _showPicture() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  bool get _isPlacing => _lesson == _Lesson.place;

  @override
  void initState() {
    super.initState();
    unawaited(
      SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]),
    );
  }

  @override
  void dispose() {
    _run += 1;
    _lift.dispose();
    _guide.dispose();
    _gauge.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- lessons

  void _open(_Lesson lesson) {
    _showPicture();
    _run += 1;
    _lift.stop();
    _guide.stop();
    setState(() {
      _lesson = lesson;
      _done = false;
      _reached = false;
      _followed = 0;
      _message = null;
      _smallPose = null;
      _demonstrating = false;
      _heading = null;
    });
    _lift.value = 0;
    _guide.value = 0;
    _publish();
    if (lesson == _Lesson.pace) {
      _lastGuide = Duration.zero;
      unawaited(_guide.repeat());
    }
    if (lesson == _Lesson.correction) unawaited(_showSmallMovement());
  }

  void _next() {
    HapticUtils.selectionClick();
    final int next = _lesson.index + 1;
    if (next < _Lesson.values.length) {
      _open(_Lesson.values[next]);
    } else {
      Navigator.of(context).pop();
    }
  }

  void _complete(String praise) {
    if (_done) return;
    HapticUtils.success();
    setState(() {
      _done = true;
      _smallPose = null;
      _message = MotionMessage(
        tone: MotionMessageTone.praise,
        text: praise,
        icon: AppIcons.check,
      );
    });
  }

  void _onLift() {
    if (_isPlacing) {
      _publish();
      setState(() {});
      if (_lift.value >= 0.97) _complete('Good. Stay right there');
      return;
    }
    final double lift = _lift.value;
    if (lift >= 0.985 && !_reached) {
      _reached = true;
      HapticUtils.mediumImpact();
      if (_lesson == _Lesson.correction && !_demonstrating) {
        _complete('Good, you moved farther');
      }
    }
    if (lift <= 0.12 && _reached) {
      _reached = false;
      if (_lesson == _Lesson.ring) {
        _complete('1 repetition counted');
      }
    }
    _publish();
  }

  void _onGuide() {
    final Duration at = _guide.lastElapsedDuration ?? Duration.zero;
    final double passed = (at - _lastGuide).inMicroseconds / 1e6;
    _lastGuide = at;
    _publish();
    if (_done || passed <= 0 || passed > 0.5) return;
    // Standing still at the bottom is not following.
    if (_lift.value > 0.08 &&
        (_lift.value - _gauge.value.guide).abs() < _together) {
      _followed += passed;
    }
    if (_followed >= _togetherSeconds) _complete('Close to the guide’s pace');
  }

  void _publish() {
    _gauge.value = MotionGauge(
      progress: _lift.value,
      guide: _lesson == _Lesson.pace
          ? (1 - math.cos(_guide.value * 2 * math.pi)) / 2
          : 0,
      reached: _reached || (_isPlacing && _done),
      isTracking: true,
    );
  }

  /// A repetition with a small range, and the picture that follows it.
  Future<void> _showSmallMovement() async {
    final int run = _run;
    bool stale() => !mounted || run != _run;
    _demonstrating = true;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (stale()) return;
    await _moveTo(0.45, const Duration(milliseconds: 1100));
    if (stale()) return;
    final List<Offset> small = _figure.at(0.45);
    await _moveTo(0, const Duration(milliseconds: 900));
    if (stale()) return;
    HapticUtils.selectionClick();
    setState(() {
      _demonstrating = false;
      _smallPose = small;
      _message = const MotionMessage(
        tone: MotionMessageTone.adjust,
        text: 'Raise your arms a little higher',
        icon: AppIcons.add,
      );
    });
  }

  /// Do the lesson for someone who would rather watch.
  Future<void> _demonstrate() async {
    _showPicture();
    HapticUtils.selectionClick();
    final int run = _run;
    bool stale() => !mounted || run != _run;
    switch (_lesson) {
      case _Lesson.place:
        await _moveTo(1, const Duration(milliseconds: 1600));
      case _Lesson.ring || _Lesson.correction:
        await _moveTo(1, const Duration(milliseconds: 1700));
        if (stale()) return;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (stale()) return;
        await _moveTo(0, const Duration(milliseconds: 1500));
      case _Lesson.pace:
        void follow() => _lift.value = _gauge.value.guide;
        _guide.addListener(follow);
        while (!stale() && !_done) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        if (mounted) _guide.removeListener(follow);
    }
  }

  Future<void> _moveTo(double target, Duration duration) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _lift.value = target;
      return;
    }
    try {
      await _lift
          .animateTo(target, duration: duration, curve: Curves.easeInOut)
          .orCancel;
    } on TickerCanceled {
      // A finger took over or the lesson changed.
    }
  }

  // ------------------------------------------------------------------ touch

  void _onDrag(DragUpdateDetails details, double height) {
    if (_demonstrating || (_isPlacing && _done)) return;
    final double change = details.delta.dy / (height * 0.42);
    _lift.value = (_lift.value + (_isPlacing ? change : -change)).clamp(0, 1);
  }

  /// The movement of this lesson for someone who taps: a step into the
  /// outline, or the arms up and then down.
  Future<void> _move() async {
    _showPicture();
    HapticUtils.selectionClick();
    if (_isPlacing) {
      await _moveTo(
        math.min(1, _lift.value + 0.34),
        const Duration(milliseconds: 500),
      );
      return;
    }
    final double target = _isRaised ? 0 : 1;
    setState(() => _heading = target);
    // Half a cycle of the guide, so a tap at each turn keeps its pace.
    await _moveTo(target, _guideCycle ~/ 2);
    if (mounted && _heading == target) setState(() => _heading = null);
  }

  /// Whether the arms are up, or on their way up.
  bool get _isRaised => (_heading ?? _lift.value) > 0.5;

  void _onDragEnd() {
    if (_demonstrating || _isPlacing) return;
    unawaited(
      _moveTo(0, Duration(milliseconds: 300 + (_lift.value * 900).round())),
    );
  }

  void _step(double change) {
    if (_demonstrating) return;
    _lift.value = (_lift.value + change).clamp(0, 1);
  }

  // ----------------------------------------------------------------- layout

  String get _headline => switch (_lesson) {
    _Lesson.place => 'Fit the figure inside the outline',
    _Lesson.ring => 'Raise and lower the figure’s arms',
    _Lesson.pace => 'Move in time with the guide',
    _Lesson.correction => 'Watch a repetition with a smaller range',
  };

  /// What to look for in the picture, and what it means in a session.
  String get _explanation => switch (_lesson) {
    _Lesson.place =>
      'Tap “Move figure back” or drag the figure down. In a session, move '
          'back until your body fits the outline, so the camera can see the '
          'areas it measures.',
    _Lesson.ring =>
      'The ring shows how far the arms have moved. The check mark at the top '
          'is the guide’s full range. A repetition counts when the arms come '
          'back down.',
    _Lesson.pace =>
      'The white marker on the ring shows the guide’s pace. Raise and lower '
          'the arms to stay close to it.',
    _Lesson.correction when _done =>
      'Motion Coach shows one suggestion at a time. Every suggestion is '
          'optional, so stay within a comfortable range.',
    _Lesson.correction =>
      _smallPose == null
          ? 'After a repetition, Motion Coach may show a suggestion.'
          : 'Orange shows your movement, and blue shows the guide. Raise the '
                'arms until the ring reaches the check mark.',
  };

  String get _moveLabel => _isPlacing
      ? 'Move figure back'
      : _isRaised
      ? 'Lower arms'
      : 'Raise arms';

  /// A part of the panel under the picture, held to the readable width.
  Widget _inPanel(BuildContext context, Widget child, {bool isLast = false}) =>
      Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: motionContentMaxWidth),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpace.s4,
              AppSpace.s3,
              AppSpace.s4,
              isLast
                  ? math.max(
                      MediaQuery.viewPaddingOf(context).bottom,
                      AppSpace.s4,
                    )
                  : 0,
            ),
            child: child,
          ),
        ),
      );

  Widget _buildWords(BuildContext context) {
    final TextTheme theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Step ${_lesson.index + 1} of ${_Lesson.values.length}',
            style: theme.labelMedium!.copyWith(color: motionFollow),
          ),
        ),
        const SizedBox(height: AppSpace.s1),
        // The message takes the place of the headline as it does in a
        // session. Its size is set for reading from a distance and already
        // includes the text size setting.
        SizedBox(
          height: motionHeadlineSize(context) * 2.24 + AppSpace.s4,
          child: switch (_message) {
            null => MotionPlainHeadline(text: _headline),
            final MotionMessage message => MotionMessageBand(message: message),
          },
        ),
        const SizedBox(height: AppSpace.s3),
        ConstrainedBox(
          // The longest explanation at the default text size, so that the
          // picture keeps its height from step to step.
          constraints: const BoxConstraints(minHeight: 100),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              _explanation,
              style: theme.bodyLarge!.copyWith(
                color: Colors.white.withValues(alpha: 0.9),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildButtons(BuildContext context) {
    final bool isLast = _lesson == _Lesson.values.last;
    if (_done) {
      return MotionButtonStack(
        buttons: <Widget>[
          MotionCapsuleButton(
            label: !isLast
                ? 'Next'
                : widget.leadsToSession
                ? 'Open the camera'
                : 'Done',
            onPressed: _next,
          ),
        ],
      );
    }
    // The last lesson first plays a small repetition by itself.
    final bool waits =
        _demonstrating || (_lesson == _Lesson.correction && _smallPose == null);
    final Widget move = MotionCapsuleButton(
      label: _moveLabel,
      onPressed: waits ? null : _move,
    );
    final Widget show = MotionCapsuleButton(
      label: 'Show me',
      isPrimary: false,
      onPressed: waits ? null : _demonstrate,
    );
    // A label stays on one line on a narrow phone as well.
    if (usesLargeText(context) || MediaQuery.sizeOf(context).width < 360) {
      return MotionButtonStack(buttons: <Widget>[move, show]);
    }
    return Row(
      children: <Widget>[
        show,
        const SizedBox(width: AppSpace.s3),
        Expanded(child: move),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: motionNight,
        body: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            // Large text scrolls under the picture, which keeps its size.
            // The buttons stay in view either way.
            final bool scrolls =
                usesLargeText(context) || box.maxHeight < _shortScreen;
            return Column(
              children: <Widget>[
                Expanded(
                  child: scrolls
                      ? SingleChildScrollView(
                          controller: _scroll,
                          child: Column(
                            children: <Widget>[
                              SizedBox(
                                height: box.maxHeight * 0.42,
                                child: _buildPicture(context),
                              ),
                              _inPanel(context, _buildWords(context)),
                            ],
                          ),
                        )
                      : _buildPicture(context),
                ),
                if (!scrolls) _inPanel(context, _buildWords(context)),
                _inPanel(context, _buildButtons(context), isLast: true),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPicture(BuildContext context) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints box) {
      final double top = MotionGaugeRing.topInset(context);
      return Semantics(
        container: true,
        explicitChildNodes: true,
        slider: true,
        label: _isPlacing ? 'Distance from the camera' : 'Height of the arms',
        value: '${(_lift.value * 100).round()} percent',
        increasedValue: '${math.min(100, (_lift.value * 100).round() + 25)}',
        decreasedValue: '${math.max(0, (_lift.value * 100).round() - 25)}',
        onIncrease: () => _step(0.25),
        onDecrease: () => _step(-0.25),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => _demonstrating ? null : _lift.stop(),
          onVerticalDragUpdate: (DragUpdateDetails details) =>
              _onDrag(details, box.maxHeight),
          onVerticalDragEnd: (_) => _onDragEnd(),
          onVerticalDragCancel: _onDragEnd,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ClipRect(
                child: Padding(
                  padding: EdgeInsets.only(top: top),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _FigurePainter(
                        figure: _figure,
                        lift: _lift,
                        placing: _isPlacing,
                      ),
                    ),
                  ),
                ),
              ),
              if (_isPlacing && !_done)
                Padding(
                  padding: EdgeInsets.only(top: top),
                  child: const MotionBodyOutline(
                    posture: MotionExercisePosture.seated,
                  ),
                ),
              MotionGaugeRing(
                gauge: _gauge,
                showGuide: _lesson == _Lesson.pace,
                showGoal: !_isPlacing,
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  MotionGaugeRing.inset + 16,
                  top + 40,
                  MotionGaugeRing.inset + 16,
                  MotionGaugeRing.inset + 16,
                ),
                child: MotionCorrectionCard(
                  // The picture steps aside while the arms are moving.
                  you: _lift.value > 0.05 ? null : _smallPose,
                  guide: widget.guidePose,
                  exercise: seatedArmRaiseExercise,
                ),
              ),
              Positioned(
                left: MotionGaugeRing.inset + 18,
                top: top + 26,
                child: widget.leadsToSession
                    // The button lies over the figure and must not cover it.
                    ? MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.2,
                        child: MotionCapsuleButton(
                          label: 'Skip',
                          isPrimary: false,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      )
                    : MotionCloseButton(
                        onPressed: () => Navigator.of(context).pop(),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The arm raise of the demonstration, read by how high the arms are.
class _LiftedFigure {
  _LiftedFigure(this.loop) {
    final List<Offset> rest = loop.frame(0);
    double height(int frame) {
      final List<Offset> pose = loop.frame(frame);
      return (rest[15] - pose[15]).dy + (rest[16] - pose[16]).dy;
    }

    int top = 0;
    for (int frame = 1; frame < loop.frameCount; frame += 1) {
      if (height(frame) > height(top)) top = frame;
    }
    _heights = <double>[
      for (int frame = 0; frame <= top; frame += 1)
        (height(frame) / height(top)).clamp(0.0, 1.0),
    ];
    Rect box = rest.first & Size.zero;
    for (int frame = 0; frame <= top; frame += 1) {
      for (final Offset point in loop.frame(frame)) {
        box = box.expandToInclude(point & Size.zero);
      }
    }
    bounds = box;
  }

  final MotionDemonstrationLoop loop;
  late final List<double> _heights;
  late final Rect bounds;

  /// The body with the hands at [lift] of their full height.
  List<Offset> at(double lift) {
    int upper = _heights.indexWhere((double height) => height >= lift);
    if (upper < 0) upper = _heights.length - 1;
    final int lower = math.max(0, upper - 1);
    final double span = _heights[upper] - _heights[lower];
    final double mix = span <= 0
        ? 0
        : ((lift - _heights[lower]) / span).clamp(0.0, 1.0);
    final List<Offset> from = loop.frame(lower);
    final List<Offset> to = loop.frame(upper);
    return <Offset>[
      for (int i = 0; i < 33; i += 1) Offset.lerp(from[i], to[i], mix)!,
    ];
  }
}

class _FigurePainter extends CustomPainter {
  _FigurePainter({
    required this.figure,
    required this.lift,
    required this.placing,
  }) : super(repaint: lift);

  final _LiftedFigure figure;
  final Animation<double> lift;
  final bool placing;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = figure.bounds;
    if (size.isEmpty || bounds.isEmpty) return;
    if (placing) {
      canvas.drawPath(
        motionBodyPath(
          MotionExercisePosture.seated,
          size,
          zoom: 1 + 1.3 * (1 - lift.value),
        ),
        Paint()..color = const Color(0xFF8FB2F5),
      );
      return;
    }
    final List<Offset> pose = figure.at(lift.value);
    final Rect box = (Offset.zero & size).deflate(size.width * 0.13);
    final double scale = math.min(
      box.width / bounds.width,
      box.height / bounds.height,
    );
    final Offset origin = box.center - bounds.center * scale;
    const GuideFigureTones tones = GuideFigureTones(
      body: Color(0xFF8FB2F5),
      highlight: Colors.white,
      stool: Color(0xFF284B9B),
    );
    paintGuideFigure(
      canvas,
      <Offset>[for (final Offset point in pose) origin + point * scale],
      body: tones.body,
      highlight: tones.highlight,
      stool: tones.stool,
      active: placing ? const <int>{} : seatedArmRaiseExercise.activeLandmarks,
      seated: true,
    );
  }

  @override
  bool shouldRepaint(_FigurePainter oldDelegate) =>
      oldDelegate.placing != placing || oldDelegate.figure != figure;
}
