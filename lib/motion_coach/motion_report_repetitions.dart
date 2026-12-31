import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:motion_engine/motion_engine.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart';
import '../widgets/smooth_size.dart';
import 'motion_report_measures.dart' show usesBothSides;

/// The range of every repetition next to the guide's, one row each.
///
/// All bars share one scale and one dashed line for the guide. A row shows its
/// bar and its range without a judgment. The other numbers open with a tap,
/// together with the way to the repetition in the video.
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
    // The report states the sides only when it could compare them.
    final bool sides = <Map<String, num>>[
      for (final ReportSection section in report.sections) section.evidence,
      for (final ReportFocus focus in report.focusPoints) focus.evidence,
    ].any((Map<String, num> evidence) => evidence.containsKey('left_deg'));
    final double scale =
        1.04 *
        report.repetitions.fold<double>(
          1.1,
          (double most, ReportRepetition rep) => math.max(most, rep.rangeRatio),
        );
    // In an exercise for both sides, a repetition with one side stands out only
    // among others. The page says it once when all of them had one side.
    final bool mixesSides =
        usesBothSides(report.exerciseId) &&
        report.repetitions.any((ReportRepetition rep) => rep.side == 'both');
    final List<(int, Widget)> rows = <(int, Widget)>[
      for (final (int index, ReportRepetition rep)
          in report.repetitions.indexed)
        (
          rep.index,
          _RepetitionRow(
            rep: rep,
            sides: sides,
            scale: scale,
            index: index,
            showsNote: mixesSides && rep.side != 'both',
            current: current,
            onShow: onShow == null ? null : () => onShow!(index),
          ),
        ),
      for (final UncomparedRepetition rep in report.uncompared)
        (rep.index, _UncomparedRow(rep, isInset: current != null)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (report.repetitions.isEmpty) {
      return Column(children: <Widget>[for (final row in rows) row.$2]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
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
                'Each bar shows how far you moved from your starting position '
                "in one repetition. The dashed line shows the guide's range.\n\n"
                'The frame around the camera picture fills up at your own '
                'comfortable range, so it can be full when a bar is short.',
                style: text.bodyMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.s2),
        for (final row in rows) row.$2,
      ],
    );
  }
}

/// A counted repetition without a bar, because the camera saw too little of it.
class _UncomparedRow extends StatelessWidget {
  const _UncomparedRow(this.rep, {required this.isInset});

  final UncomparedRepetition rep;

  /// Whether the rows around it leave room for the color of the repetition on
  /// screen.
  final bool isInset;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: AppSpace.s2,
        horizontal: isInset ? AppSpace.s2 : 0,
      ),
      child: Semantics(
        label: 'Repetition ${rep.index}. ${rep.note}',
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: MediaQuery.textScalerOf(context).scale(24),
              child: Text('${rep.index}', style: text.titleMedium),
            ),
            Expanded(child: Text(rep.note, style: text.bodyMedium)),
          ],
        ),
      ),
    );
  }
}

class _RepetitionRow extends StatefulWidget {
  const _RepetitionRow({
    required this.rep,
    required this.sides,
    required this.scale,
    required this.index,
    required this.showsNote,
    required this.current,
    required this.onShow,
  });

  final ReportRepetition rep;

  /// Whether left and right could be compared.
  final bool sides;
  final double scale;
  final int index;

  /// Whether to say why the repetition differs from the others. The values speak
  /// for themselves, and a judgment under each of them discourages.
  final bool showsNote;
  final ValueListenable<int?>? current;
  final VoidCallback? onShow;

  @override
  State<_RepetitionRow> createState() => _RepetitionRowState();
}

class _RepetitionRowState extends State<_RepetitionRow> {
  bool _open = false;

  /// The side that moved, in an exercise that switches sides.
  String? get _side => switch (widget.rep.side) {
    'left' => 'Left',
    'right' => 'Right',
    _ => null,
  };

  String get _percent => '${(100 * widget.rep.rangeRatio).round()}%';

  /// The numbers behind the row. How far each side moved is measured
  /// differently from the range, so it is stated in degrees.
  List<String> get _numbers {
    final ReportRepetition rep = widget.rep;
    final double? left = rep.leftDeg;
    final double? right = rep.rightDeg;
    return <String>[
      "$_percent of the guide's range",
      '${rep.durationS.toStringAsFixed(1)} seconds',
      if (widget.sides && _side == null && left != null && right != null)
        'Left ${left.round()}°, right ${right.round()}°',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    final ReportRepetition rep = widget.rep;
    final Widget bar = CustomPaint(
      size: const Size.fromHeight(34),
      painter: _BarPainter(
        ratio: rep.rangeRatio,
        scale: widget.scale,
        bar: colors.primary,
        track: colors.surfaceVariant,
        guide: colors.textSecondary,
      ),
    );
    // Large words leave no room for a bar beside them.
    final bool stacks = usesLargeText(context);
    final Widget header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (stacks)
              Expanded(
                child: Text(
                  <String>['${rep.index}', ?_side].join(' '),
                  style: text.titleMedium,
                ),
              )
            else ...<Widget>[
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(24),
                child: Text('${rep.index}', style: text.titleMedium),
              ),
              if (_side case final String side)
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(48),
                  child: Text(side, style: text.bodyMedium),
                ),
              Expanded(child: bar),
              const SizedBox(width: AppSpace.s3),
            ],
            SizedBox(
              width: stacks ? null : MediaQuery.textScalerOf(context).scale(46),
              child: Text(
                _percent,
                textAlign: TextAlign.end,
                style: text.titleSmall?.copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpace.s2),
            AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              child: Icon(
                AppIcons.down,
                size: scaledIconSize(context, 18),
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
        if (stacks) bar,
        if (widget.showsNote) ...<Widget>[
          const SizedBox(height: AppSpace.s1),
          Text(rep.note, style: text.bodyMedium),
        ],
      ],
    );
    final Widget row = Semantics(
      container: true,
      button: true,
      expanded: _open,
      label: <String>[
        'Repetition ${rep.index}',
        if (_side case final String side) '$side side',
        "$_percent of the guide's range",
        if (widget.showsNote) rep.note,
      ].join('. '),
      onTap: _toggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: _toggle,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: AppSpace.s2,
            // Room inside the color of the repetition on screen.
            horizontal: widget.current == null ? 0 : AppSpace.s2,
          ),
          child: header,
        ),
      ),
    );
    final Widget whole = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        row,
        SmoothSize(
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    FactsLine.lines(_numbers),
                    if (widget.onShow case final VoidCallback onShow)
                      TextActionButton(
                        text: 'Watch this repetition',
                        icon: AppIcons.play,
                        onPressed: onShow,
                      )
                    else
                      const SizedBox(height: AppSpace.s2),
                  ],
                ),
        ),
      ],
    );
    final ValueListenable<int?>? current = widget.current;
    if (current == null) return whole;
    return ValueListenableBuilder<int?>(
      valueListenable: current,
      child: whole,
      builder: (_, int? now, Widget? child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          color: now == widget.index
              ? colors.primary.withValues(alpha: 0.09)
              : Colors.transparent,
        ),
        child: child,
      ),
    );
  }

  void _toggle() {
    HapticUtils.selectionClick();
    setState(() => _open = !_open);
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
