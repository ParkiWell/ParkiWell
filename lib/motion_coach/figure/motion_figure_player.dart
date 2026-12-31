import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../../theme/app_theme.dart';
import '../../utils/haptic_utils.dart';
import '../../widgets/adaptive_layout.dart';
import '../../widgets/app_page.dart' show scaledIconSize;
import '../../widgets/modern_button.dart' show buttonTextScaler;
import '../../widgets/on_screen.dart';
import '../motion_coach_layout.dart';
import '../motion_exercise_catalog.dart';
import 'figure_painter.dart';
import 'figure_specs.dart';
import 'figure_timing.dart';
import 'motion_figure.dart';

/// The demonstration of an exercise, with the words for each part of the
/// movement, a pause, and half speed.
///
/// It repeats until the person leaves, and it never leads to another page. It
/// stops while it is off screen, while another page covers it, and while
/// [playing] is false. With Reduce Motion it shows two still pictures, and
/// "Play" runs the movement once.
///
/// It has no ground of its own and belongs on [motionStageBlue].
class MotionFigurePlayer extends StatefulWidget {
  const MotionFigurePlayer({
    super.key,
    required this.exercise,
    required this.maxHeight,
    this.playing = true,
    this.coveredCorner = 0,
  });

  final MotionExerciseDefinition exercise;

  /// The figure is as tall as it needs to be for the width, up to this height.
  /// The words and the buttons are below it.
  final double maxHeight;
  final bool playing;

  /// Width at the upper left that a button covers. A figure with a circle beside
  /// it fills the whole width and moves away from there.
  final double coveredCorner;

  @override
  State<MotionFigurePlayer> createState() => _MotionFigurePlayerState();
}

class _MotionFigurePlayerState extends State<MotionFigurePlayer>
    with OnScreen<MotionFigurePlayer> {
  late FigureClock _clock = _newClock();

  /// What the person chose. The movement starts by itself, except with Reduce
  /// Motion.
  bool _isPlaying = true;
  bool _isSlow = false;
  bool? _isReduced;

  FigureClock _newClock() => FigureClock(
    alternates: widget.exercise.goingOutOther != widget.exercise.goingOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool isReduced = MediaQuery.disableAnimationsOf(context);
    if (isReduced != _isReduced) {
      _isReduced = isReduced;
      _isPlaying = !isReduced;
      _clock
        ..rewind()
        ..onEnd = isReduced ? () => setState(() => _isPlaying = false) : null;
    }
    _sync();
  }

  @override
  void didUpdateWidget(MotionFigurePlayer old) {
    super.didUpdateWidget(old);
    if (old.exercise.exerciseId != widget.exercise.exerciseId) {
      final VoidCallback? onEnd = _clock.onEnd;
      _clock.dispose();
      _clock = _newClock()
        ..onEnd = onEnd
        ..isSlow = _isSlow;
    }
    _sync();
  }

  @override
  void onScreenChanged() => _sync();

  void _sync() => _clock.run(
    _isPlaying &&
        widget.playing &&
        isOnScreen &&
        TickerMode.valuesOf(context).enabled,
  );

  void _toggle() {
    // Between the still pictures, the movement always begins at the start.
    if (_isReduced! && !_isPlaying) _clock.rewind();
    setState(() => _isPlaying = !_isPlaying);
    _sync();
  }

  void _toggleSpeed() {
    HapticUtils.lightImpact();
    setState(() => _clock.isSlow = _isSlow = !_isSlow);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MotionExerciseDefinition exercise = widget.exercise;
    // The still pictures give way to the movement once it was started.
    final bool isStill = _isReduced! && !_isPlaying;
    final String back = exercise.comingBack;
    return LayoutBuilder(
      builder: (context, box) {
        final double height = math.min(
          widget.maxHeight,
          _scene.heightFor(
            _isReduced! ? box.maxWidth / 2 : box.maxWidth - _leftOfFigure,
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Semantics(
              image: true,
              label:
                  'Demonstration of ${exercise.shortTitle}. ${exercise.goingOut}, '
                  'then ${back[0].toLowerCase()}${back.substring(1)}.',
              child: _isReduced!
                  ? Stack(
                      children: <Widget>[
                        // The pictures keep their room while the figure moves, so
                        // the button stays under the finger.
                        Visibility.maintain(
                          visible: isStill,
                          child: _StillPictures(
                            exercise: exercise,
                            height: height,
                          ),
                        ),
                        if (!isStill) Positioned.fill(child: _movingFigure()),
                      ],
                    )
                  : SizedBox(height: height, child: _movingFigure()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s4,
                AppSpace.s2,
                AppSpace.s4,
                AppSpace.s4,
              ),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  // On a tablet the buttons stay close to the words.
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: _controls(context, isStill: isStill),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  FigureScene get _scene =>
      FigureScene.of(figureSpecs[widget.exercise.exerciseId]!);

  double get _leftOfFigure =>
      _scene.spec.inset == FigureInset.none ? 0 : widget.coveredCorner;

  Widget _movingFigure() => Padding(
    padding: EdgeInsets.only(left: _leftOfFigure),
    child: MotionFigure(exercise: widget.exercise, moment: _clock.moment),
  );

  Widget _controls(BuildContext context, {required bool isStill}) {
    final Widget play = MotionRoundButton(
      icon: _isPlaying ? AppIcons.pause : AppIcons.play,
      label: _isPlaying ? 'Pause' : 'Play',
      color: motionAction,
      dimension: AppSpace.control,
      onPressed: _toggle,
    );
    final Widget slower = _SlowerButton(isOn: _isSlow, onPressed: _toggleSpeed);
    // The still pictures have their own words.
    final Widget words = isStill
        ? const SizedBox.shrink()
        : _PhaseWords(exercise: widget.exercise, moment: _clock.moment);
    if (!usesLargeText(context)) {
      return Row(
        children: <Widget>[
          play,
          const SizedBox(width: AppSpace.s2),
          Expanded(child: words),
          const SizedBox(width: AppSpace.s2),
          slower,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        words,
        const SizedBox(height: AppSpace.s2),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            play,
            const SizedBox(width: AppSpace.s2),
            Flexible(child: slower),
          ],
        ),
      ],
    );
  }
}

/// The words for the present part of the movement. A screen reader gets them
/// with the figure, so that they do not interrupt it.
class _PhaseWords extends StatefulWidget {
  const _PhaseWords({required this.exercise, required this.moment});

  final MotionExerciseDefinition exercise;
  final ValueNotifier<FigureMoment> moment;

  @override
  State<_PhaseWords> createState() => _PhaseWordsState();
}

class _PhaseWordsState extends State<_PhaseWords> {
  late String _words = _read();

  String _read() {
    final FigureMoment now = widget.moment.value;
    return now.isReturning
        ? widget.exercise.comingBack
        : now.otherSide
        ? widget.exercise.goingOutOther
        : widget.exercise.goingOut;
  }

  // The figure moves in every frame, and the words change every few seconds.
  void _follow() {
    final String words = _read();
    if (words != _words) setState(() => _words = words);
  }

  @override
  void initState() {
    super.initState();
    widget.moment.addListener(_follow);
  }

  @override
  void didUpdateWidget(_PhaseWords old) {
    super.didUpdateWidget(old);
    if (old.moment != widget.moment) {
      old.moment.removeListener(_follow);
      widget.moment.addListener(_follow);
    }
    _words = _read();
  }

  @override
  void dispose() {
    widget.moment.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    // All words keep their place, so the buttons do not move with them.
    child: Stack(
      alignment: Alignment.center,
      children: <Widget>[
        for (final String words in <String>{
          widget.exercise.goingOut,
          widget.exercise.goingOutOther,
          widget.exercise.comingBack,
        })
          Visibility.maintain(
            visible: words == _words,
            child: _StageText(words),
          ),
      ],
    ),
  );
}

class _StageText extends StatelessWidget {
  const _StageText(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Text(
    words,
    textAlign: TextAlign.center,
    // As large as the labels of the buttons, so the figure and its words fit a
    // small screen.
    textScaler: buttonTextScaler(context),
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(color: Colors.white),
  );
}

/// The start and the peak side by side, for Reduce Motion.
class _StillPictures extends StatelessWidget {
  const _StillPictures({required this.exercise, required this.height});

  final MotionExerciseDefinition exercise;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final (FigureMoment moment, String words)
            in <(FigureMoment, String)>[
              (FigureMoment.start, 'Start'),
              (const FigureMoment(1), exercise.goingOut),
            ])
          Expanded(
            child: Column(
              children: <Widget>[
                SizedBox(
                  height: height,
                  child: MotionFigure.still(exercise: exercise, at: moment),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.s2),
                  child: MediaQuery.withClampedTextScaling(
                    // Two columns have room for no more.
                    maxScaleFactor: 1.6,
                    child: _StageText(words),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Half speed, on or off. A check mark says that it is on.
class _SlowerButton extends StatelessWidget {
  const _SlowerButton({required this.isOn, required this.onPressed});

  final bool isOn;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    toggled: isOn,
    label: 'Slower',
    excludeSemantics: true,
    onTap: onPressed,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: motionRaised,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, AppSpace.control),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: const StadiumBorder(),
        textStyle: Theme.of(context).textTheme.titleSmall,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (isOn) ...<Widget>[
            Icon(AppIcons.check, size: scaledIconSize(context, 16)),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text('Slower', textScaler: buttonTextScaler(context)),
          ),
        ],
      ),
    ),
  );
}
