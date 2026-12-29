import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_reference_view.dart';

/// Shows what a usable video looks like: the whole figure inside a phone.
///
/// The figure sits or stands as [exercise] asks. Guides that come from the
/// demonstration clips end at the knee, so the figure is always one with its
/// feet in view.
class MotionReportFraming extends StatelessWidget {
  const MotionReportFraming({
    super.key,
    required this.exercise,
    required this.lines,
    this.library,
  });

  final MotionExerciseDefinition exercise;
  final List<String> lines;
  final MotionReferenceLibrary? library;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Widget words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        for (int index = 0; index < lines.length; index += 1) ...<Widget>[
          if (index > 0) const SizedBox(height: AppSpace.s3),
          Text(lines[index], style: text.bodyLarge),
        ],
      ],
    );
    final Widget phone = _Phone(
      child: MotionReferenceView(
        exercise: motionExerciseById(
          exercise.posture == MotionExercisePosture.seated
              ? 'seated_alternating_march'
              : 'supported_shallow_knee_bend',
        ),
        library: library,
        preferFigure: true,
        onDark: false,
      ),
    );
    if (usesLargeText(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: phone),
          const SizedBox(height: AppSpace.s4),
          words,
        ],
      );
    }
    return Row(
      children: <Widget>[
        phone,
        const SizedBox(width: AppSpace.s4),
        Expanded(child: words),
      ],
    );
  }
}

class _Phone extends StatelessWidget {
  const _Phone({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: 124,
        height: 216,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: colors.surfaceVariant,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colors.textPrimary, width: 4),
        ),
        child: child,
      ),
    );
  }
}
