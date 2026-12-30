import 'package:flutter/material.dart';

import '../motion_coach/guide_pose_picture.dart';
import '../motion_coach/motion_exercise_catalog.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import '../widgets/motion_coach_entry.dart';

/// The way into Motion Coach from Home: a figure mid-movement and what the
/// feature does, on one large target.
class MotionCoachCard extends StatefulWidget {
  const MotionCoachCard({super.key});

  @override
  State<MotionCoachCard> createState() => _MotionCoachCardState();
}

class _MotionCoachCardState extends State<MotionCoachCard> {
  static const String _description =
      "Follow an exercise and get feedback through your phone's camera.";

  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final largeText = usesLargeText(context);

    final radius = BorderRadius.circular(AppRadius.card);

    return AnimatedScale(
      scale: _pressed && !still ? 0.98 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Semantics(
        button: true,
        label: 'Motion Coach. $_description',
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
                          padding: const EdgeInsets.all(AppSpace.card),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Motion Coach', style: text.titleLarge),
                              const SizedBox(height: AppSpace.s1),
                              Text(_description, style: text.bodyMedium),
                            ],
                          ),
                        ),
                      ),
                      if (!largeText)
                        Expanded(
                          flex: 9,
                          child: ColoredBox(
                            color: colors.primary.withValues(
                              alpha: context.isDarkMode ? 0.20 : 0.11,
                            ),
                            child: const SizedBox(
                              height: 132,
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
