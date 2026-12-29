import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import '../widgets/silk.dart';

/// One scored session of an exercise.
typedef ScoredSession = ({double score, DateTime completedAt});

/// Leads the progress page: the latest score of one exercise and how the
/// scores moved.
///
/// Three sessions are the fewest that get a line. Below that the card shows
/// the numbers and says that they are no trend yet.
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

  String get _change {
    final int latest = sessions.last.score.round();
    final int first = sessions.first.score.round();
    return switch (sessions.length) {
      1 => 'Your first score',
      2 => 'Before that, $first',
      // Scores vary by a few points between equally good sets.
      _ when (latest - first).abs() < 5 => 'About the same as your first',
      _ when latest > first => 'Up ${latest - first} from your first',
      _ => 'Down ${first - latest} from your first',
    };
  }

  String get _reading => switch (sessions.length) {
    1 => 'Two more sessions will show how it changes.',
    2 => 'One more session will show how it changes.',
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    const Color white = Colors.white;
    final List<ScoredSession> shown = sessions.length > _maximumPoints
        ? sessions.sublist(sessions.length - _maximumPoints)
        : sessions;
    final int latest = sessions.last.score.round();
    final MaterialLocalizations dates = MaterialLocalizations.of(context);
    String day(ScoredSession session) =>
        dates.formatShortMonthDay(session.completedAt.toLocal());
    return HeroSurface(
      seed: 0.85,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              title,
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.5),
              style: text.headlineMedium?.copyWith(color: white),
            ),
          ),
          const SizedBox(height: 18),
          Semantics(
            label: 'Latest score $latest out of 100. $_change.',
            excludeSemantics: true,
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '$latest',
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.4),
                  style: text.displayLarge?.copyWith(
                    color: white,
                    fontSize: 76,
                    letterSpacing: -2.4,
                    height: 1,
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'latest, out of 100',
                      style: text.bodyMedium?.copyWith(color: white),
                    ),
                    Text(
                      _change,
                      style: text.titleMedium?.copyWith(color: white),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (shown.length >= 3) ...<Widget>[
            const SizedBox(height: 22),
            Semantics(
              label:
                  'Scores from ${day(shown.first)} to ${day(shown.last)}: '
                  '${shown.map((s) => s.score.round()).join(', ')}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 144,
                    child: CustomPaint(
                      painter: _TrendPainter(
                        scores: <double>[
                          for (final ScoredSession session in shown)
                            session.score,
                        ],
                        label: text.labelMedium!.copyWith(color: white),
                        scaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      for (final ScoredSession end in <ScoredSession>[
                        shown.first,
                        shown.last,
                      ])
                        Flexible(
                          child: Text(
                            day(end),
                            style: text.labelMedium?.copyWith(color: white),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ] else ...<Widget>[
            const SizedBox(height: 14),
            Text(_reading, style: text.bodyLarge?.copyWith(color: white)),
          ],
          if (onPractice case final VoidCallback onPractice) ...<Widget>[
            const SizedBox(height: 24),
            ModernButton(
              text: 'Practice it again',
              backgroundColor: white,
              textColor: AppTheme.lightColors.primaryDark,
              onPressed: onPractice,
            ),
          ],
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
    required this.scaler,
  });

  final List<double> scores;
  final TextStyle label;
  final TextScaler scaler;

  static const double _inset = 10;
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
    final Paint grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    for (final double score in const <double>[0, 50, 100]) {
      canvas.drawLine(
        Offset(axis, y(score)),
        Offset(size.width, y(score)),
        grid,
      );
      final TextPainter mark = words('${score.round()}');
      mark
        ..paint(canvas, Offset(0, y(score) - mark.height / 2))
        ..dispose();
    }
    final Path line = Path()..moveTo(x(0), y(scores.first));
    for (int index = 1; index < scores.length; index += 1) {
      line.lineTo(x(index), y(scores[index]));
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    for (int index = 0; index < scores.length; index += 1) {
      final Offset at = Offset(x(index), y(scores[index]));
      final bool last = index == scores.length - 1;
      canvas
        ..drawCircle(at, last ? 9 : 6.5, Paint()..color = _ring)
        ..drawCircle(at, last ? 7 : 4.5, Paint()..color = Colors.white);
      if (index == 0 || last) {
        final TextPainter value = words('${scores[index].round()}');
        final double left = math.min(
          at.dx - value.width / 2,
          size.width - value.width,
        );
        value
          ..paint(canvas, Offset(left, at.dy - value.height - 11))
          ..dispose();
      }
    }
  }

  /// Separates the points from the line where they cross it.
  static final Color _ring = SilkPalette.card.base;

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      !listEquals(oldDelegate.scores, scores) || oldDelegate.label != label;
}
