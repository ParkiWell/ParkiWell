import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';

/// A movement match score with its scale and what it means, straight on the
/// page.
class MotionScore extends StatelessWidget {
  const MotionScore({
    super.key,
    required this.label,
    required this.score,
    this.lines = const <String>[],
    this.isLarge = false,
  });

  final String label;
  final double score;

  /// Sentences under the number, the most important first.
  final List<String> lines;

  /// Puts a large number under the label, where the score is what the page is
  /// about. A report keeps the number beside the label, because the
  /// observations under it say more.
  final bool isLarge;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int value = score.round();
    final Widget name = Text(label, style: text.titleMedium);
    final Widget number = Text.rich(
      TextSpan(
        text: '$value',
        children: <InlineSpan>[
          TextSpan(
            text: '/100',
            style: isLarge ? text.headlineSmall : text.titleMedium,
          ),
        ],
      ),
      style: (isLarge ? text.displayLarge : text.headlineLarge)?.copyWith(
        color: context.colors.primary,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          label: '$label, $value out of 100',
          excludeSemantics: true,
          child: isLarge
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[name, number],
                )
              : AdaptiveRow(stackedGap: 0, trailing: number, child: name),
        ),
        for (final (int index, String line) in lines.indexed) ...<Widget>[
          SizedBox(height: isLarge ? AppSpace.s2 : AppSpace.s1),
          Text(
            line,
            style: isLarge && index == 0 ? text.bodyLarge : text.bodyMedium,
          ),
        ],
      ],
    );
  }
}

/// What a movement match score is, for the first place on a page that shows
/// one.
const String movementScoreMeaning =
    'This score describes how closely your movement matched the reference '
    'movement. It is not a measure of health.';

/// What goes into the score, for the part of a page about the method.
const String movementScoreBasis =
    'The movement match score combines measures such as range of motion, pace, '
    'and smoothness.';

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
