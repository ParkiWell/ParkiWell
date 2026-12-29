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
/// Three sessions are the fewest that get a chart. Below that the page shows
/// the numbers and says when a chart will appear.
class MotionReportTrend extends StatelessWidget {
  const MotionReportTrend({
    super.key,
    required this.title,
    required this.sessions,
    this.onPractice,
  });

  /// Older sessions than this are left out of the line, which keeps the
  /// points apart.
  static const int _maximumPoints = 12;

  final String title;

  /// Oldest first, and never empty.
  final List<ScoredSession> sessions;
  final VoidCallback? onPractice;

  List<String> get _lines {
    final int latest = sessions.last.score.round();
    final int first = sessions.first.score.round();
    return switch (sessions.length) {
      1 => const <String>[
        'This is your first score for this exercise.',
        'A chart will appear after 2 more scored sessions.',
      ],
      2 => <String>[
        'Previous score: $first/100',
        'A chart will appear after 1 more scored session.',
      ],
      // Scores vary by a few points between equally good sets.
      _ when (latest - first).abs() < 5 => const <String>[
        'Similar to your first recorded score.',
      ],
      _ when latest > first => <String>[
        '${latest - first} points higher than your first recorded score.',
      ],
      _ => <String>[
        '${first - latest} points lower than your first recorded score.',
      ],
    };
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
          label: 'Latest movement score',
          score: sessions.last.score,
          lines: <String>[..._lines, movementScoreMeaning],
        ),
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
    final MaterialLocalizations dates = MaterialLocalizations.of(context);
    final int thisYear = DateTime.now().year;
    String day(ScoredSession session) {
      final DateTime at = session.completedAt.toLocal();
      return at.year == thisYear
          ? dates.formatShortMonthDay(at)
          : dates.formatShortDate(at);
    }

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
          Text(title, style: text.titleSmall),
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
