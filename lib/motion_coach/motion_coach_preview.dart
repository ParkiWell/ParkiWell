import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/on_screen.dart';
import 'figure/figure_timing.dart';
import 'figure/motion_figure.dart';
import 'motion_coach_layout.dart' show motionStageBlue;
import 'motion_exercise_catalog.dart';

/// Motion Coach at work, for someone who has not used it: the figure raises its
/// arms, and each full raise is counted. It stops while it is off screen.
class MotionCoachPreview extends StatefulWidget {
  final double height;

  const MotionCoachPreview({super.key, required this.height});

  @override
  State<MotionCoachPreview> createState() => _MotionCoachPreviewState();
}

class _MotionCoachPreviewState extends State<MotionCoachPreview>
    with OnScreen<MotionCoachPreview> {
  /// The count begins again after this many, as in a real exercise.
  static final int _target = seatedArmRaiseExercise.maximumRecordingRepetitions;

  final FigureClock _clock = FigureClock(alternates: false);
  int _count = 0;
  bool _raised = false;

  @override
  void initState() {
    super.initState();
    _clock.moment.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void onScreenChanged() => _sync();

  void _sync() => _clock.run(
    isOnScreen &&
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context),
  );

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _follow() {
    final amount = _clock.moment.value.amount;
    if (!_raised && amount > 0.85) {
      setState(() {
        _raised = true;
        _count = _count % _target + 1;
      });
    } else if (_raised && amount < 0.35) {
      setState(() => _raised = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      image: true,
      label:
          'A person raises both arms, and Motion Coach counts each repetition.',
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height,
          child: Stack(
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                bottom: 24,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: motionStageBlue,
                    borderRadius: BorderRadius.circular(AppRadius.hero),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0B1F4D).withValues(alpha: 0.34),
                        blurRadius: 40,
                        offset: const Offset(0, 20),
                      ),
                    ],
                  ),
                  child: Padding(
                    // The badge lies over the lower edge.
                    padding: const EdgeInsets.only(bottom: 32),
                    child: still
                        ? const MotionFigure.still(
                            exercise: seatedArmRaiseExercise,
                          )
                        : MotionFigure(
                            exercise: seatedArmRaiseExercise,
                            moment: _clock.moment,
                          ),
                  ),
                ),
              ),
              _CountBadge(
                count: still ? 3 : _count,
                lit: _raised && !still,
                still: still,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The repetition count. It swells when a raise counts.
class _CountBadge extends StatelessWidget {
  final int count;
  final bool lit;
  final bool still;

  const _CountBadge({
    required this.count,
    required this.lit,
    required this.still,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = still ? Duration.zero : const Duration(milliseconds: 280);
    return AnimatedScale(
      scale: lit ? 1.1 : 1,
      duration: duration,
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: duration,
        height: 60,
        padding: const EdgeInsets.fromLTRB(26, 7, 26, 0),
        decoration: BoxDecoration(
          color: lit ? colors.primary : colors.surface,
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0B1F4D).withValues(alpha: 0.24),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: lit ? colors.textOnPrimary : colors.textPrimary,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$count',
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  count == 1 ? 'rep counted' : 'reps counted',
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
