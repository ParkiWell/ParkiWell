import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'motion_report_measures.dart' show MeasuredValue, MeasuredValueRow;
import 'motion_score.dart';

/// One scored session of an exercise.
typedef ScoredSession = ({double score, DateTime completedAt});

/// How the match scores of one exercise changed over time.
///
/// It covers one exercise, because scores of different exercises are not
/// comparable. Three sessions are the fewest that get a chart.
class MotionReportTrend extends StatelessWidget {
  const MotionReportTrend({
    super.key,
    required this.sessions,
    this.scoredCount,
    this.hasMeasuredReference = true,
  });

  /// The line shows at most this many sessions, which keeps the points apart.
  static const int _maximumPoints = 12;

  /// The scores that can be compared, oldest first.
  final List<ScoredSession> sessions;

  /// How many scores the exercise has, with those that [sessions] leaves out.
  /// Null when it has all of them.
  final int? scoredCount;

  /// False when the guide is an estimate, which gets no score.
  final bool hasMeasuredReference;

  /// Why earlier scores are missing, or null when none are.
  String? get _leftOut {
    final int count = (scoredCount ?? sessions.length) - sessions.length;
    if (count <= 0) return null;
    return count == 1
        ? "One earlier score isn't shown because it came from a different "
              'version of Motion Coach.'
        : "$count earlier scores aren't shown because they came from a "
              'different version of Motion Coach.';
  }

  /// The latest score, the ones before it, and the difference. Scores vary by a
  /// few points between equally good sessions, so a small difference has no
  /// direction.
  (List<MeasuredValue> scores, String? change) get _summary {
    final int latest = sessions.last.score.round();
    final List<ScoredSession> earlier = sessions.sublist(
      math.max(0, sessions.length - 6),
      sessions.length - 1,
    );
    if (earlier.isEmpty) {
      return (
        <MeasuredValue>[(label: 'Latest score', value: '$latest/100')],
        null,
      );
    }
    final int before = _average(earlier);
    final int points = (latest - before).abs();
    return (
      <MeasuredValue>[
        (label: 'Latest score', value: '$latest/100'),
        (
          label: earlier.length == 1
              ? 'Previous score'
              : 'Previous ${earlier.length}-session average',
          value: '$before/100',
        ),
      ],
      points < 5
          ? 'About the same'
          : '$points points ${latest > before ? 'higher' : 'lower'}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<ScoredSession> shown = sessions.length > _maximumPoints
        ? sessions.sublist(sessions.length - _maximumPoints)
        : sessions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Match score over time', style: text.titleSmall),
        const SizedBox(height: AppSpace.s1),
        if (!hasMeasuredReference || sessions.isEmpty)
          Text(
            hasMeasuredReference ? noScoreYet : noScoreForEstimate,
            style: text.bodyMedium,
          )
        else ...<Widget>[
          for (final MeasuredValue score in _summary.$1)
            MeasuredValueRow(
              label: Text(score.label!, style: text.bodyLarge),
              value: score.value,
            ),
          if (_summary.$2 case final String change)
            Text(change, style: text.bodyLarge),
          if (<String>[
                ?_leftOut,
                if (shown.length < 3)
                  'A chart will appear here after 3 sessions with a score.',
              ]
              case final List<String> notes when notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.s2),
            Text(notes.join(' '), style: text.bodyMedium),
          ],
        ],
        if (hasMeasuredReference && shown.length >= 3) ...<Widget>[
          const SizedBox(height: AppSpace.s4),
          _Chart(shown: shown, isPartial: shown.length < sessions.length),
          const SizedBox(height: AppSpace.s3),
          Text(movementScoreMeaning, style: text.bodySmall),
        ],
      ],
    );
  }
}

int _average(List<ScoredSession> sessions) =>
    (sessions.fold<double>(0, (double sum, s) => sum + s.score) /
            sessions.length)
        .round();

String _day(BuildContext context, ScoredSession session) {
  final MaterialLocalizations dates = MaterialLocalizations.of(context);
  final DateTime at = session.completedAt.toLocal();
  return at.year == DateTime.now().year
      ? dates.formatShortMonthDay(at)
      : dates.formatShortDate(at);
}

/// The scores as a line, with the values and the period in words for a screen
/// reader.
class _Chart extends StatelessWidget {
  const _Chart({required this.shown, required this.isPartial});

  final List<ScoredSession> shown;

  /// Whether older scores were left out.
  final bool isPartial;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    String day(ScoredSession session) => _day(context, session);
    final String title = isPartial
        ? 'Last ${shown.length} sessions with a score'
        : '${shown.length} sessions with a score';
    return Semantics(
      container: true,
      image: true,
      label:
          'Chart. $title, from ${day(shown.first)} to ${day(shown.last)}. '
          'Scores out of 100: '
          '${shown.map((ScoredSession s) => s.score.round()).join(', ')}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: text.labelMedium),
          const SizedBox(height: AppSpace.s2),
          SizedBox(
            height: 168,
            child: CustomPaint(
              painter: _TrendPainter(
                scores: <double>[
                  for (final ScoredSession session in shown) session.score,
                ],
                label: text.labelMedium!,
                line: colors.primary,
                ground: colors.surface,
                grid: colors.border,
                // The values sit inside a drawing of a fixed height. The words
                // above it and the list of sessions repeat them at full size.
                scaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.3),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s2),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpace.s4,
            children: <Widget>[
              Text(day(shown.first), style: text.labelMedium),
              Text(day(shown.last), style: text.labelMedium),
            ],
          ),
        ],
      ),
    );
  }
}

/// The scores on the full scale from 0 to 100, so a small change looks
/// small. The first and last points carry their values.
class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.scores,
    required this.label,
    required this.line,
    required this.ground,
    required this.grid,
    required this.scaler,
  });

  final List<double> scores;
  final TextStyle label;
  final Color line;
  final Color ground;
  final Color grid;
  final TextScaler scaler;

  static const double _inset = 14;
  static const double _labelRoom = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final double height = size.height - _labelRoom;
    double y(double score) =>
        _labelRoom + height * (1 - score.clamp(0, 100) / 100);
    TextPainter words(String value) => TextPainter(
      text: TextSpan(text: value, style: label),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final double axis = scaler.scale(34);
    double x(int index) =>
        axis +
        _inset +
        (size.width - axis - _inset * 2) * index / (scores.length - 1);
    final Paint rule = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final double score in const <double>[0, 50, 100]) {
      canvas.drawLine(
        Offset(axis, y(score)),
        Offset(size.width, y(score)),
        rule,
      );
      final TextPainter mark = words('${score.round()}');
      mark
        ..paint(canvas, Offset(0, y(score) - mark.height / 2))
        ..dispose();
    }
    final Path path = Path()..moveTo(x(0), y(scores.first));
    for (int index = 1; index < scores.length; index += 1) {
      path.lineTo(x(index), y(scores[index]));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (int index = 0; index < scores.length; index += 1) {
      final Offset at = Offset(x(index), y(scores[index]));
      final bool last = index == scores.length - 1;
      canvas
        ..drawCircle(at, last ? 9 : 6.5, Paint()..color = ground)
        ..drawCircle(at, last ? 7 : 4.5, Paint()..color = line);
      if (index == 0 || last) {
        final TextPainter value = words('${scores[index].round()}');
        final double left = math.min(
          at.dx - value.width / 2,
          size.width - value.width,
        );
        final Offset place = Offset(left, at.dy - value.height - 11);
        // Clears the rule that would cross the number.
        canvas.drawRect(
          (place & value.size).inflate(2),
          Paint()..color = ground,
        );
        value
          ..paint(canvas, place)
          ..dispose();
      }
    }
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      !listEquals(oldDelegate.scores, scores) ||
      oldDelegate.label != label ||
      oldDelegate.line != line;
}
