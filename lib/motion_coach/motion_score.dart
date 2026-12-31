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
            ? "This routine uses estimated guides, so there's no score."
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
    'This score compares your movements with the exercise guide. It is not a '
    'measure of your health.';

/// What goes into the score, for the part of a page about the method.
const String movementScoreBasis =
    'The score considers measures such as range of motion, pace, and '
    'smoothness.';

/// Why an exercise with a measured guide has no score.
const String noScoreYet =
    "You'll get a score when Motion Coach can measure at least "
    '$minimumScoredRepetitions repetitions.';

/// Why an exercise with an estimated guide never has one.
const String noScoreForEstimate =
    "This exercise uses an estimated guide, so there's no score.";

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
  final String time = clockTime(context, completedAt.toLocal());
  return '${sessionDayLabel(context, completedAt, now: now)}, $time';
}

/// The day of [sessionTimeLabel] alone.
String sessionDayLabel(
  BuildContext context,
  DateTime completedAt, {
  DateTime? now,
}) {
  final MaterialLocalizations words = MaterialLocalizations.of(context);
  final DateTime at = completedAt.toLocal();
  final DateTime today = now ?? DateTime.now();
  return DateUtils.isSameDay(at, today)
      ? 'Today'
      : DateUtils.isSameDay(
          at,
          DateTime(today.year, today.month, today.day - 1),
        )
      ? 'Yesterday'
      : at.year == today.year
      ? words.formatMediumDate(at)
      : words.formatShortDate(at);
}
