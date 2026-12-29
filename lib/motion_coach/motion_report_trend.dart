import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import 'motion_score.dart';

/// One scored session of an exercise.
typedef ScoredSession = ({double score, DateTime completedAt});

/// Leads the progress page: the latest score of one exercise and how the
/// scores changed.
///
/// It covers one exercise, because scores of different exercises are not
/// comparable. Three sessions are the fewest that get a chart.
class MotionReportTrend extends StatelessWidget {
  const MotionReportTrend({
    super.key,
    required this.title,
    required this.sessions,
    this.scoredCount,
    this.onPractice,
  });

  /// The line shows at most this many sessions, which keeps the points apart.
  static const int _maximumPoints = 12;

  final String title;

  /// The scores that can be compared, oldest first, and never empty.
  final List<ScoredSession> sessions;

  /// How many scores the exercise has, with those that [sessions] leaves out.
  /// Null when it has all of them.
  final int? scoredCount;
  final VoidCallback? onPractice;

  /// Why earlier scores are missing, or null when none are.
  String? get _leftOut {
    final int count = (scoredCount ?? sessions.length) - sessions.length;
    if (count <= 0) return null;
    return count == 1
        ? 'One earlier score came from a different version of Motion Coach, so '
              "it isn't compared here."
        : '$count earlier scores came from a different version of Motion '
              "Coach, so they aren't compared here.";
  }

  /// How the latest score compares with those before it. Scores vary by a few
  /// points between equally good sessions, so a small difference has no
  /// direction.
  String get _change {
    final int latest = sessions.last.score.round();
    if (sessions.length == 1) {
      return 'This is the only score recorded for this exercise.';
    }
    if (sessions.length == 2) {
      return 'The score before it was ${sessions.first.score.round()}/100.';
    }
    final List<ScoredSession> earlier = sessions.sublist(
      math.max(0, sessions.length - 6),
      sessions.length - 1,
    );
    final int average = _average(earlier);
    final int change = latest - average;
    final String before =
        'the average of the ${earlier.length} sessions before';
    return change.abs() < 5
        ? 'Similar to $before ($average/100).'
        : '${change.abs()} points ${change > 0 ? 'higher' : 'lower'} than '
              '$before ($average/100).';
  }

  @override
  Widget build(BuildContext context) {
    final List<ScoredSession> shown = sessions.length > _maximumPoints
        ? sessions.sublist(sessions.length - _maximumPoints)
        : sessions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.headlineLarge),
        ),
        const SizedBox(height: AppSpace.s4),
        MotionScore(
          label: 'Latest movement match score',
          isLarge: true,
          score: sessions.last.score,
          lines: <String>[
            if (sessions.length > 1 || _leftOut == null) _change,
            ?_leftOut,
            movementScoreMeaning,
          ],
        ),
        if (sessions.length > 1) ...<Widget>[
          const SizedBox(height: AppSpace.s6),
          Text(
            _period(context, sessions),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
        if (shown.length >= 3) ...<Widget>[
          const SizedBox(height: AppSpace.s6),
          _Chart(shown: shown, isPartial: shown.length < sessions.length),
        ],
        if (onPractice case final VoidCallback onPractice) ...<Widget>[
          const SizedBox(height: AppSpace.s6),
          ModernButton(text: 'Practice again', onPressed: onPractice),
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

/// Everything recorded for one exercise in a sentence, which also says what
/// the chart shows.
String _period(BuildContext context, List<ScoredSession> sessions) {
  final Iterable<int> scores = sessions.map((s) => s.score.round());
  final String first = _day(context, sessions.first);
  final String last = _day(context, sessions.last);
  return '${sessions.length} scored sessions '
      '${first == last ? 'on $first' : 'from $first to $last'}. The average '
      'score was ${_average(sessions)}/100, the lowest '
      '${scores.reduce(math.min)}, and the highest ${scores.reduce(math.max)}.';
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
        ? 'Last ${shown.length} scored sessions'
        : '${shown.length} scored sessions';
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
          // The sentence above already counts the sessions when all are here.
          if (isPartial) ...<Widget>[
            Text(title, style: text.titleSmall),
            const SizedBox(height: AppSpace.s2),
          ],
          SizedBox(
            height: 168,
            child: CustomPaint(
              painter: _TrendPainter(
                scores: <double>[
                  for (final ScoredSession session in shown) session.score,
                ],
                label: text.labelMedium!,
                line: colors.primary,
                ground: colors.background,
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
