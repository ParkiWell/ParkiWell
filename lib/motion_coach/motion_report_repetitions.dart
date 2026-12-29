import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/liquid_glass.dart';

/// The range of every repetition next to the reference, one row each.
///
/// All bars share one scale and one dashed reference line. Each row also states
/// its range, its time, and its sides in text, so no value needs the drawing.
class MotionReportRepetitions extends StatelessWidget {
  const MotionReportRepetitions({
    super.key,
    required this.report,
    this.onShow,
    this.current,
  });

  final SessionReport report;

  /// Plays one repetition, by its index in the report. Null when there is no
  /// video to show.
  final ValueChanged<int>? onShow;

  /// The repetition that is on screen now.
  final ValueListenable<int?>? current;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    // The engine describes pace and sides in a section or in a focus point,
    // and sides only when it could compare them.
    final num? referenceSeconds = _evidence('reference_s');
    final bool sides = _evidence('left_deg') != null;
    final List<_Row> rows = <_Row>[
      for (final ReportRepetition rep in report.repetitions)
        _Row(rep, sides: sides),
    ];
    final double scale =
        1.04 *
        rows.fold<double>(
          1.1,
          (double most, _Row row) => math.max(most, row.rep.rangeRatio),
        );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: CustomPaint(
                        size: const Size(12, 20),
                        painter: _GuideKeyPainter(colors.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        referenceSeconds == null
                            ? 'Dashed line: reference range, 100%'
                            : 'Dashed line: reference range, 100% in '
                                  '${referenceSeconds.toStringAsFixed(1)} '
                                  'seconds',
                        style: text.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              for (int index = 0; index < rows.length; index += 1)
                _RepetitionRow(
                  row: rows[index],
                  scale: scale,
                  index: index,
                  current: current,
                  onTap: onShow == null
                      ? null
                      : () {
                          HapticUtils.selectionClick();
                          onShow!(index);
                        },
                ),
            ],
          ),
        ),
      ),
    );
  }

  num? _evidence(String key) {
    for (final Map<String, num> evidence in <Map<String, num>>[
      for (final ReportSection section in report.sections) section.evidence,
      for (final ReportFocus focus in report.focusPoints) focus.evidence,
    ]) {
      if (evidence[key] case final num value) return value;
    }
    return null;
  }
}

/// The words and numbers of one row.
class _Row {
  const _Row(this.rep, {required this.sides});

  final ReportRepetition rep;

  /// Whether left and right could be compared.
  final bool sides;

  /// The side that moved, in an exercise that switches sides.
  String? get side => switch (rep.side) {
    'left' => 'Left',
    'right' => 'Right',
    _ => null,
  };

  /// How far each side moved, in an exercise that uses both together. These
  /// angles are measured differently from the overall size, so they are
  /// stated in degrees and not drawn against the guide.
  String? get bothSides {
    final double? left = rep.leftDeg;
    final double? right = rep.rightDeg;
    if (!sides || side != null || left == null || right == null) return null;
    return 'Left ${left.round()}°, right ${right.round()}°';
  }

  String get percent => '${(100 * rep.rangeRatio).round()}%';
  String get seconds => '${rep.durationS.toStringAsFixed(1)} s';

  String get spoken => <String>[
    'Repetition ${rep.index}',
    if (side case final String side) '$side side',
    '${(100 * rep.rangeRatio).round()} percent of the reference range',
    ?bothSides,
    '${rep.durationS.toStringAsFixed(1)} seconds',
    if (rep.isBest) 'Highest-scoring repetition',
    if (rep.needsAttention) 'Repetition to review',
    rep.note,
  ].join('. ');
}

class _RepetitionRow extends StatelessWidget {
  const _RepetitionRow({
    required this.row,
    required this.scale,
    required this.index,
    required this.current,
    required this.onTap,
  });

  final _Row row;
  final double scale;
  final int index;
  final ValueListenable<int?>? current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    const List<FontFeature> tabular = <FontFeature>[
      FontFeature.tabularFigures(),
    ];
    final TextStyle? number = text.titleMedium?.copyWith(fontFeatures: tabular);
    final TextStyle? quiet = text.bodySmall?.copyWith(
      color: colors.textSecondary,
      fontFeatures: tabular,
    );
    final Widget chart = Row(
      children: <Widget>[
        if (row.side case final String side)
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(48),
            child: Text(side, style: quiet),
          ),
        Expanded(
          child: CustomPaint(
            size: const Size.fromHeight(34),
            painter: _BarPainter(
              ratio: row.rep.rangeRatio,
              scale: scale,
              bar: colors.primary,
              track: colors.surfaceVariant,
              guide: colors.textSecondary,
            ),
          ),
        ),
      ],
    );
    final Widget note = Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (row.rep.isBest)
          MotionReportTag(
            label: 'Highest-scoring rep',
            icon: AppIcons.checkCircle,
            color: colors.movement,
          ),
        if (row.rep.needsAttention)
          MotionReportTag(
            label: 'Rep to review',
            icon: AppIcons.play,
            color: colors.warning,
          ),
        Text(row.rep.note, style: quiet),
      ],
    );
    final Widget words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        note,
        if (row.bothSides case final String sides) ...<Widget>[
          const SizedBox(height: 2),
          Text(sides, style: quiet),
        ],
      ],
    );
    // At large text sizes the numbers move above the bars, which then get
    // the full width.
    final bool stacked = usesLargeText(context);
    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: stacked
          ? <Widget>[
              Wrap(
                spacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text('Repetition ${row.rep.index}', style: number),
                  Text(row.percent, style: number),
                  Text(row.seconds, style: quiet),
                ],
              ),
              const SizedBox(height: 4),
              chart,
              const SizedBox(height: 4),
              words,
            ]
          : <Widget>[
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 32,
                    child: Text('${row.rep.index}', style: number),
                  ),
                  Expanded(child: chart),
                  SizedBox(
                    width: 62,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(row.percent, style: number),
                        Text(row.seconds, style: quiet),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 32, top: 4),
                child: words,
              ),
            ],
    );
    final Widget padded = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(padding: const EdgeInsets.all(12), child: content),
    );
    final BorderRadius radius = BorderRadius.circular(AppRadius.chip);
    final ValueListenable<int?>? current = this.current;
    return Semantics(
      container: true,
      button: onTap != null,
      label: row.spoken,
      onTapHint: onTap == null ? null : 'watch it',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: current == null
            ? padded
            : ValueListenableBuilder<int?>(
                valueListenable: current,
                child: padded,
                builder: (_, int? now, Widget? child) => DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    color: now == index
                        ? colors.primary.withValues(alpha: 0.09)
                        : Colors.transparent,
                  ),
                  child: child,
                ),
              ),
      ),
    );
  }
}

/// A short label with an icon, so its meaning does not rest on color.
class MotionReportTag extends StatelessWidget {
  const MotionReportTag({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.12),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: scaledIconSize(context, 16), color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.ratio,
    required this.scale,
    required this.bar,
    required this.track,
    required this.guide,
  });

  final double ratio;

  /// Share of the guide that the full width stands for.
  final double scale;
  final Color bar;
  final Color track;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    const double thickness = 18;
    final double top = (size.height - thickness) / 2;
    RRect block(double width) => RRect.fromLTRBAndCorners(
      0,
      top,
      width,
      top + thickness,
      topRight: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
    );
    canvas
      ..drawRRect(block(size.width), Paint()..color = track)
      ..drawRRect(
        block(math.max(3, size.width * ratio / scale)),
        Paint()..color = bar,
      );
    final double x = size.width / scale;
    // The light edge keeps the guide line visible across a bar.
    canvas.drawLine(
      Offset(x, top),
      Offset(x, top + thickness),
      Paint()
        ..color = track
        ..strokeWidth = 5,
    );
    _dash(canvas, x, size.height, guide);
  }

  @override
  bool shouldRepaint(_BarPainter oldDelegate) =>
      oldDelegate.ratio != ratio ||
      oldDelegate.scale != scale ||
      oldDelegate.bar != bar ||
      oldDelegate.track != track;
}

void _dash(Canvas canvas, double x, double height, Color color) {
  final Paint line = Paint()
    ..color = color
    ..strokeWidth = 2;
  for (double y = 0; y < height; y += 8) {
    canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 5, height)), line);
  }
}

class _GuideKeyPainter extends CustomPainter {
  const _GuideKeyPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      _dash(canvas, size.width / 2, size.height, color);

  @override
  bool shouldRepaint(_GuideKeyPainter oldDelegate) =>
      oldDelegate.color != color;
}
