import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/silk.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_report_framing.dart';
import 'motion_report_page.dart';

/// A button on the problem page.
typedef MotionReportAction = ({String label, VoidCallback onPressed});

/// The page for a video that supports no feedback: what happened, what to do
/// about it, and one clear way forward. It never shows a score.
class MotionReportProblem extends StatelessWidget {
  const MotionReportProblem({
    super.key,
    required this.exercise,
    required this.title,
    required this.explanation,
    required this.primary,
    this.advice = const <String>[],
    this.notes = const <String>[],
    this.secondary,
    this.showFraming = true,
    this.library,
  });

  final MotionExerciseDefinition exercise;
  final String title;
  final String explanation;

  /// What to change next time, most useful first.
  final List<String> advice;
  final List<String> notes;
  final MotionReportAction primary;
  final MotionReportAction? secondary;

  /// Whether the way the video was filmed can be the cause.
  final bool showFraming;
  final MotionReferenceLibrary? library;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return AppPage(
      title: exercise.shortTitle,
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: HeroSurface(
                seed: 0.3,
                padding: const EdgeInsets.fromLTRB(26, 30, 26, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        title,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.2),
                        style: text.headlineLarge?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      explanation,
                      style: text.bodyLarge?.copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 26),
                    ModernButton(
                      text: primary.label,
                      backgroundColor: Colors.white,
                      textColor: AppTheme.lightColors.primaryDark,
                      onPressed: primary.onPressed,
                    ),
                  ],
                ),
              ),
            ),
            for (final String note in notes) MotionReportNote(note),
            if (advice.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'What to change'),
              for (final String line in advice)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(line, style: text.bodyLarge),
                ),
            ],
            if (showFraming) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'A video the coach can follow'),
              const SizedBox(height: 18),
              MotionReportFraming(
                exercise: exercise,
                library: library,
                lines: const <String>[
                  'Your whole body fits in the picture.',
                  'You face the camera, with light in front of you.',
                  'The phone stands still.',
                ],
              ),
            ],
            if (secondary case final MotionReportAction action) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              ModernButton(
                text: action.label,
                isOutlined: true,
                onPressed: action.onPressed,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
