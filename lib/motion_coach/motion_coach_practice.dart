import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_logger.dart';
import '../theme/app_icons.dart';
import '../utils/haptic_utils.dart';
import 'motion_body_painter.dart';
import 'motion_coach_layout.dart';
import 'motion_demonstration_view.dart' show GuideFigureTones;
import 'motion_exercise_catalog.dart';
import 'motion_pose_compare.dart';
import 'motion_reference_library.dart';
import 'motion_session_cue.dart';
import 'motion_session_gauge.dart';
import 'motion_session_outline.dart';
import 'motion_session_stage.dart';
import 'motion_session_panel.dart';

/// Set once someone has finished or skipped the practice.
const String motionPracticeDoneKey = 'parkiwell_motion_coach_practice_v1';

/// Offer the practice before the first session with the camera.
///
/// Completes when the person may go on. A failure to load the practice never
/// keeps anyone from the coach.
Future<void> showFirstMotionPractice(
  BuildContext context,
  MotionReferenceLibrary library,
) async {
  final SharedPreferences preferences = await SharedPreferences.getInstance();
  if (preferences.getBool(motionPracticeDoneKey) ?? false) return;
  if (!context.mounted) return;
  await openMotionPractice(context, library: library, leadsToSession: true);
}

/// Open the practice, which needs neither the camera nor a consent.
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

/// A session with a drawn figure that the person moves with a finger.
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
  /// distance from the phone, from 0 too close to 1 in place.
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

  /// Changes with every lesson, so a demonstration that is still running can
  /// tell that it is out of date.
  int _run = 0;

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
    super.dispose();
  }

  // ---------------------------------------------------------------- lessons

  void _open(_Lesson lesson) {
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
        _complete('Yes, that was bigger.');
      }
    }
    if (lift <= 0.12 && _reached) {
      _reached = false;
      if (_lesson == _Lesson.ring) {
        _complete('That counts as one');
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
    if (_followed >= _togetherSeconds) _complete('Nice and steady');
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

  /// A movement that is too small, and the picture the coach answers with.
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
    _Lesson.place => 'Drag down to step back until you fit the outline',
    _Lesson.ring => 'Drag up to raise the arms, then let go',
    _Lesson.pace => 'Drag up and down with the Guide marker',
    _Lesson.correction => 'Watch a movement that is too small',
  };

  String get _explanation => switch (_lesson) {
    _Lesson.place =>
      'The coach has to see your whole body. Stand your phone up about two '
          'big steps away.',
    _Lesson.ring =>
      'The ring fills as you move. Reach the check for a full movement.',
    _Lesson.pace =>
      'The white marker is the guide. Staying close to it keeps a calm pace.',
    _Lesson.correction when _done =>
      'Fix one thing at a time. The coach tells you when it is better.',
    _Lesson.correction =>
      _smallPose == null
          ? 'After a movement, the coach shows the most useful thing to change.'
          : 'Orange is you, and blue is the guide. Drag up until the ring '
                'closes.',
  };

  /// The panel of a session, with room for a sentence that explains.
  Widget _buildPanel(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final TextScaler scaler = media.textScaler.clamp(maxScaleFactor: 1.3);
    final bool isLast = _lesson == _Lesson.values.last;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: motionContentMaxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            14,
            16,
            math.max(media.viewPadding.bottom, 16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                height: motionHeadlineSize(context) * 2.24 + 16,
                child: switch (_message) {
                  null => MotionPlainHeadline(text: _headline),
                  final MotionMessage message => MotionMessageBand(
                    message: message,
                  ),
                },
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: scaler.scale(76)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    _explanation,
                    textScaler: scaler,
                    style: Theme.of(context).textTheme.titleMedium!.copyWith(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  const SizedBox(width: 6),
                  _LessonDots(current: _lesson.index),
                  const SizedBox(width: 12),
                  // A long label shrinks before it leaves a narrow phone.
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: _done
                          ? MotionCapsuleButton(
                              label: !isLast
                                  ? 'Next'
                                  : widget.leadsToSession
                                  ? 'Open the camera'
                                  : 'Done',
                              onPressed: _next,
                            )
                          : MotionCapsuleButton(
                              label: 'Show me',
                              isPrimary: false,
                              onPressed: _demonstrating ? null : _demonstrate,
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: motionNight,
        body: Column(
          children: <Widget>[
            Expanded(child: _buildPicture(context)),
            _buildPanel(context),
          ],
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
        label: _isPlacing ? 'Distance from the phone' : 'Height of the arms',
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
                    ? MotionCapsuleButton(
                        label: 'Skip',
                        isPrimary: false,
                        onPressed: () => Navigator.of(context).pop(),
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

class _LessonDots extends StatelessWidget {
  const _LessonDots({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Lesson ${current + 1} of ${_Lesson.values.length}',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int index = 0; index < _Lesson.values.length; index += 1)
          Padding(
            padding: const EdgeInsets.only(right: 9),
            child: AnimatedContainer(
              duration: Duration(
                milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 240,
              ),
              width: index == current ? 30 : 11,
              height: 11,
              decoration: BoxDecoration(
                color: index <= current ? motionFollow : motionRaised,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
      ],
    ),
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
