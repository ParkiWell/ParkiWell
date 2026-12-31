import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_report_figures.dart';
import 'motion_report_measures.dart' show MeasuredValueRow;
import 'motion_session_history.dart';

/// The range of motion in the latest sessions of one exercise.
///
/// It covers one exercise, because every exercise moves through another angle.
/// The match score stays in the report on a session, where its limits are
/// explained.
class MotionRangeTrend extends StatelessWidget {
  const MotionRangeTrend({
    super.key,
    required this.exerciseId,
    required this.history,
  });

  final String exerciseId;
  final MotionSessionHistory history;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    // The days below the columns need more room with large text.
    final List<MeasuredSession> sessions = history.rangesFor(
      exerciseId,
      most: usesLargeText(context) ? 3 : 6,
    );
    // An estimated reference is no line to compare with over time.
    final int? demonstration = hasMeasuredReference(exerciseId)
        ? sessions.lastOrNull?.demonstration
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text('Range of motion', style: text.titleSmall),
        ),
        const SizedBox(height: AppSpace.s2),
        if (sessions.isEmpty)
          Text(
            'Your range of motion will appear here after Motion Coach measures '
            'a session.',
            style: text.bodyMedium,
          )
        else if (sessions.length == 1 && demonstration == null)
          MeasuredValueRow(
            label: Text('Latest session', style: text.bodyLarge),
            value: '${sessions.single.degrees}°',
          )
        else if (sessions.length == 1)
          MeasureBars(<MeasureBar>[
            MeasureBar(
              label: 'You',
              value: sessions.single.degrees.toDouble(),
              text: '${sessions.single.degrees}°',
            ),
            MeasureBar(
              label: 'Demonstration',
              value: demonstration!.toDouble(),
              text: '$demonstration°',
              isReference: true,
            ),
          ])
        else ...<Widget>[
          MeasureColumns(
            reference: demonstration?.toDouble(),
            onSelect: null,
            columns: <MeasureColumn>[
              for (final MeasuredSession session in sessions)
                sessionColumn(session.completedAt, session.degrees),
            ],
          ),
          if (demonstration != null) ...<Widget>[
            const SizedBox(height: AppSpace.s2),
            DashedLineKey(degrees: demonstration),
          ],
          const SizedBox(height: AppSpace.s2),
          Text(
            'Your range of motion can vary from day to day.',
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }
}
