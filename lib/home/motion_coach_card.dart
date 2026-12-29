import 'package:flutter/material.dart';

import '../motion_coach/guide_pose_picture.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import '../widgets/motion_coach_entry.dart';

/// The way into the motion coach from Home: a figure mid-movement and what
/// the coach does, on one large target.
class MotionCoachCard extends StatefulWidget {
  const MotionCoachCard({super.key});

  @override
  State<MotionCoachCard> createState() => _MotionCoachCardState();
}

class _MotionCoachCardState extends State<MotionCoachCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final largeText = MediaQuery.textScalerOf(context).scale(10) > 15;

    final radius = BorderRadius.circular(AppRadius.sheet);

    return AnimatedScale(
      scale: _pressed && !still ? 0.98 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Semantics(
        button: true,
        label: 'Motion coach. Practice while your camera follows along.',
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: surfaceShadow(context),
            ),
            child: Material(
              color: colors.surface,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onHighlightChanged: (value) => setState(() => _pressed = value),
                onTap: () {
                  HapticUtils.lightImpact();
                  openMotionCoach(context);
                },
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 11,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 26, 16, 26),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Motion coach', style: text.headlineSmall),
                              const SizedBox(height: 8),
                              Text(
                                'Practice while your camera follows along '
                                'and guides you.',
                                style: text.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!largeText)
                        Expanded(
                          flex: 10,
                          child: ColoredBox(
                            color: colors.primary.withValues(
                              alpha: context.isDarkMode ? 0.20 : 0.11,
                            ),
                            child: const SizedBox(
                              height: 176,
                              child: GuidePosePicture(
                                exercise: seatedKneeExtensionExercise,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
