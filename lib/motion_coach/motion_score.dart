import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A movement score with its scale and what it means, straight on the page.
class MotionScore extends StatelessWidget {
  const MotionScore({
    super.key,
    required this.label,
    required this.score,
    this.lines = const <String>[],
  });

  final String label;
  final double score;

  /// Sentences under the number, the most important first.
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final int value = score.round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          label: '$label, $value out of 100',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: text.titleMedium),
              Text.rich(
                TextSpan(
                  text: '$value',
                  children: <InlineSpan>[
                    TextSpan(text: '/100', style: text.headlineSmall),
                  ],
                ),
                style: text.displayLarge?.copyWith(
                  color: context.colors.primary,
                ),
              ),
            ],
          ),
        ),
        for (final (int index, String line) in lines.indexed) ...<Widget>[
          const SizedBox(height: AppSpace.s2),
          Text(line, style: index == 0 ? text.bodyLarge : text.bodyMedium),
        ],
      ],
    );
  }
}

/// What a movement score is, for the first place on a page that shows one.
const String movementScoreMeaning =
    'A higher score is a closer match in measures such as range of motion, '
    'pace, and smoothness. It is not a measure of health.';

/// The day and time of a session: "Today, 7:29 PM" or "Sat, Dec 26, 6:45 PM".
/// Another year is written out.
String sessionTimeLabel(
  BuildContext context,
  DateTime completedAt, {
  DateTime? now,
}) {
  final MaterialLocalizations words = MaterialLocalizations.of(context);
  final DateTime at = completedAt.toLocal();
  final DateTime today = now ?? DateTime.now();
  final String day = DateUtils.isSameDay(at, today)
      ? 'Today'
      : DateUtils.isSameDay(
          at,
          DateTime(today.year, today.month, today.day - 1),
        )
      ? 'Yesterday'
      : at.year == today.year
      ? words.formatMediumDate(at)
      : words.formatShortDate(at);
  final String time = words.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '$day, $time';
}
