import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show minimumScoredRepetitions;

import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import 'motion_session_history.dart';

/// The match score of a session with what it means and where the last one was,
/// or the reason why there is none. It belongs in a closed row, because it says
/// less than the observations do.
class MotionScoreDetails extends StatelessWidget {
  const MotionScoreDetails({
    super.key,
    required this.score,
    this.isApproximate = false,
    this.hasMeasuredReference = true,
    this.previous,
    this.isRoutine = false,
  });

  final double? score;

  /// Whether the camera could measure only part of the session.
  final bool isApproximate;

  /// False when the guide is an estimate.
  final bool hasMeasuredReference;

  /// The score of the last session that can be compared with this one.
  final ({double score, DateTime completedAt})? previous;

  /// Whether [score] covers several exercises. Those with an estimated guide are
  /// not part of it.
  final bool isRoutine;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? score = this.score;
    if (score == null) {
      return Text(
        hasMeasuredReference
            ? noScoreYet
            : isRoutine
            ? "This routine doesn't have a match score because the measurements "
                  'in its demonstrations are estimates.'
            : noScoreForEstimate,
        style: text.bodyLarge,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ScoreText(
          '${score.round()}/100${isApproximate ? ', approximate' : ''}',
          style: text.titleLarge,
        ),
        const SizedBox(height: AppSpace.s1),
        Text(movementScoreMeaning, style: text.bodyLarge),
        if (previous case final previous?) ...<Widget>[
          const SizedBox(height: AppSpace.s3),
          ScoreText(
            'Previous session: ${previous.score.round()}/100 '
            '(${sessionTimeLabel(context, previous.completedAt)})',
            style: text.bodyLarge,
          ),
        ],
        const SizedBox(height: AppSpace.s3),
        Text(movementScoreBasis, style: text.bodyMedium),
      ],
    );
  }
}

/// How a screen reader says the scores in [text]: "76 out of 100" for
/// "76/100".
String spokenScores(String text) => text.replaceAllMapped(
  RegExp(r'(\d+)/100\b'),
  (Match score) => '${score[1]} out of 100',
);

/// Text with scores in it, such as "76/100".
class ScoreText extends StatelessWidget {
  const ScoreText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Text(text, semanticsLabel: spokenScores(text), style: style);
}

/// What the match score is and what it is not.
const String movementScoreMeaning =
    'The match score shows how closely your movement followed the '
    "demonstration, from 0 to 100. It doesn't measure your health, and you "
    "don't need to aim for 100.";

/// What goes into the score, for the part of a page about the method.
const String movementScoreBasis =
    'It takes your range of motion, pace, and smoothness into account.';

/// Why an exercise with a measured demonstration has no score.
const String noScoreYet =
    "You'll get a score when Motion Coach can measure at least "
    '$minimumScoredRepetitions repetitions.';

/// Why an exercise with an estimated demonstration never has one.
const String noScoreForEstimate =
    "This exercise doesn't have a match score because the measurements in its "
    'demonstration are estimates.';

/// The [sessionTimeLabel] of [record]. For a video of an unknown day it says
/// when the video was added.
String recordTimeLabel(BuildContext context, MotionSessionRecord record) =>
    '${record.isDateKnown ? '' : 'Video added: '}'
    '${sessionTimeLabel(context, record.completedAt)}';

/// The day and time of a session: "Today, 7:29 PM" or "Sat, Dec 26, 6:45 PM".
/// Another year is written out.
String sessionTimeLabel(
  BuildContext context,
  DateTime completedAt, {
  DateTime? now,
}) {
  final DateTime at = completedAt.toLocal();
  return '${shortDayLabel(at, now ?? DateTime.now())}, '
      '${clockTime(context, at)}';
}
