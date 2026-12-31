import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show comfortSentence;

import '../theme/app_theme.dart';
import '../utils/words.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/status_card.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_feedback_copy.dart';
import 'motion_report_actions.dart';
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
    this.countedRepetitions = 0,
    this.advice = const <String>[],
    this.notes = const <String>[],
    this.secondary,
    this.onShare,
    this.showFraming = true,
  });

  final MotionExerciseDefinition exercise;
  final String title;
  final String explanation;

  /// The repetitions that are in the practice history although the video gave
  /// no report. Zero when nothing was saved.
  final int countedRepetitions;

  /// What to change next time, most useful first.
  final List<String> advice;
  final List<String> notes;
  final MotionReportAction primary;
  final MotionReportAction? secondary;

  /// Set for a recording that can be played and is deleted with this page.
  final ValueChanged<Rect?>? onShare;

  /// Whether the way the video was filmed can be the cause.
  final bool showFraming;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final String view = partsInView(exercise);
    return AppPage(
      title: exercise.shortTitle,
      body: MotionScreenScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Reveal(
              child: StatusCard(
                title: title,
                lines: <String>[
                  explanation,
                  if (countedRepetitions == 0)
                    'No result was saved.'
                  else
                    'Your session with '
                        '${counted(countedRepetitions, 'repetition')} is saved '
                        'in your practice history.',
                  if (onShare != null) motionVideoDeletion,
                ],
                tone: StatusTone.attention,
                isLive: true,
                actions: <Widget>[
                  ModernButton(
                    text: primary.label,
                    onPressed: primary.onPressed,
                  ),
                  if (secondary case final MotionReportAction action)
                    ModernButton(
                      text: action.label,
                      isOutlined: true,
                      onPressed: action.onPressed,
                    ),
                  if (onShare case final ValueChanged<Rect?> onShare)
                    MotionShareVideoButton(onShare: onShare),
                ],
              ),
            ),
            for (final String note in notes) MotionReportNote(note),
            if (advice.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'Before you try again'),
              for (final String line in advice)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.heading),
                  child: Text(line, style: text.bodyLarge),
                ),
            ],
            if (showFraming) ...<Widget>[
              const SizedBox(height: AppSpace.section),
              const SectionHeading(title: 'How to position the camera'),
              const SizedBox(height: AppSpace.heading),
              MotionReportFraming(
                exercise: exercise,
                lines: <String>[
                  if (!<String>[
                    explanation,
                    ...advice,
                  ].any((String line) => line.contains(view)))
                    'Keep $view in view.',
                  exercise.setupHint,
                  'Put the phone on a stable surface, with light in front of '
                      'you.',
                ],
              ),
            ],
            const SizedBox(height: AppSpace.section),
            Text(comfortSentence, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}
