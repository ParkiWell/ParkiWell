import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart' show minimumScoredRepetitions;

import '../theme/app_theme.dart';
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

  /// False when the reference comes from a movement model.
  final bool hasMeasuredReference;

  /// The score of the last session that can be compared with this one.
  final ({double score, DateTime completedAt})? previous;

  /// Whether [score] covers several exercises. Those with an estimated
  /// reference are not part of it.
  final bool isRoutine;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final double? score = this.score;
    if (score == null) {
      return Text(
        hasMeasuredReference
            ? 'A score needs at least $minimumScoredRepetitions measured '
                  'repetitions.'
            : isRoutine
            ? 'The reference movements in this routine are estimates, so there '
                  'is no score.'
            : 'The reference movement for this exercise is an estimate, so '
                  'there is no score.',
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
        if (previous case final previous?) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          ScoreText(
            'Previous session: ${previous.score.round()}/100 '
            '(${sessionTimeLabel(context, previous.completedAt)})',
            style: text.bodyLarge,
          ),
        ],
        const SizedBox(height: AppSpace.s2),
        Text(
          '$movementScoreMeaning $movementScoreBasis',
          style: text.bodyMedium,
        ),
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

/// What a movement match score is.
const String movementScoreMeaning =
    'This score describes how closely your movement matched the reference '
    'movement. It is not a measure of health.';

/// What goes into the score, for the part of a page about the method.
const String movementScoreBasis =
    'The movement match score combines measures such as range of motion, pace, '
    'and smoothness.';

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
  final String time = MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(completedAt.toLocal()),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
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
