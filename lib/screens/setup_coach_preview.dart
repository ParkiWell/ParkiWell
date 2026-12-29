import 'package:flutter/material.dart';

import '../motion_coach/motion_exercise_catalog.dart';
import '../motion_coach/motion_reference_view.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';

/// Motion Coach at work, for setup.
///
/// A person raises their arms, the joints are marked, and each full raise is
/// counted from those joints. Nothing here is scripted: the joints
/// were measured by the same pose model that runs on the phone.
class SetupCoachPreview extends StatefulWidget {
  final double height;

  const SetupCoachPreview({super.key, required this.height});

  @override
  State<SetupCoachPreview> createState() => _SetupCoachPreviewState();
}

class _SetupCoachPreviewState extends State<SetupCoachPreview> {
  int _count = 0;
  bool _raised = false;
  Duration _last = Duration.zero;

  void _follow(Duration position, Map<int, Offset> joints) {
    final restarted = position < _last - const Duration(seconds: 1);
    _last = position;
    final shoulders = (joints[11]!.dy + joints[12]!.dy) / 2;
    final hips = (joints[23]!.dy + joints[24]!.dy) / 2;
    final wrists = (joints[15]!.dy + joints[16]!.dy) / 2;
    // 0 with the hands at the hips and 1 with the hands at shoulder height.
    final height = (hips - wrists) / (hips - shoulders);

    var count = restarted ? 0 : _count;
    var raised = !restarted && _raised;
    if (!raised && height > 0.85) {
      raised = true;
      count++;
      HapticUtils.lightImpact();
    } else if (raised && height < 0.35) {
      raised = false;
    }
    if (count != _count || raised != _raised) {
      setState(() {
        _count = count;
        _raised = raised;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      image: true,
      label:
          'A person raises both arms. Motion Coach marks their joints and '
          'counts each repetition. $motionClipCredit',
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
                    color: const Color(0xFF0D2A6B),
                    borderRadius: BorderRadius.circular(AppRadius.hero),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0B1F4D).withValues(alpha: 0.34),
                        blurRadius: 40,
                        offset: const Offset(0, 20),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.hero),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MotionReferenceView(
                          exercise: seatedArmRaiseExercise,
                          onPosition: _follow,
                        ),
                        Positioned(
                          left: 12,
                          top: 12,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF0B1F4D,
                              ).withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(
                                AppRadius.pill,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              child: Text(
                                motionClipCredit,
                                // Setup leaves the picture out with large
                                // text, so the credit keeps to one line.
                                textScaler: TextScaler.noScaling,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ],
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
    );
  }
}
