import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/symptom_trend.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import 'home_clock.dart';

/// How strong the logged symptoms were over time.
///
/// Every day, week, or month with entries shows a dot at the average
/// severity, on a bar that runs from the mildest to the strongest entry. A
/// time without entries stays empty, because no entry does not mean no
/// symptoms.
class SymptomTrendCard extends StatefulWidget {
  final List<SymptomEntry> entries;
  final DateTime now;
  final VoidCallback onOpenLog;

  const SymptomTrendCard({
    super.key,
    required this.entries,
    required this.now,
    required this.onOpenLog,
  });

  @override
  State<SymptomTrendCard> createState() => _SymptomTrendCardState();
}

class _SymptomTrendCardState extends State<SymptomTrendCard>
    with SingleTickerProviderStateMixin {
  late TrendRange _range = SymptomTrend.bestRange(widget.entries, widget.now);
  late SymptomTrend _trend = _build();
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  int? _selected;

  SymptomTrend _build() =>
      SymptomTrend.build(widget.entries, _range, widget.now);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_grow.isDismissed) _replay();
  }

  @override
  void didUpdateWidget(SymptomTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) {
      _trend = _build();
      _selected = null;
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  void _replay() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _grow.value = 1;
    } else {
      _grow.forward(from: 0);
    }
  }

  void _setRange(int index) {
    final range = TrendRange.values[index];
    if (range == _range) return;
    HapticUtils.selectionClick();
    setState(() {
      _range = range;
      _trend = _build();
      _selected = null;
    });
    _replay();
  }

  /// Selects the bucket with entries that is nearest to [dx], so a shaky
  /// or wide touch still lands on something.
  void _select(double dx, double plotWidth) {
    final buckets = _trend.buckets;
    final target = dx / plotWidth * buckets.length - 0.5;
    int? nearest;
    for (var i = 0; i < buckets.length; i++) {
      if (buckets[i].count == 0) continue;
      if (nearest == null || (i - target).abs() < (nearest - target).abs()) {
        nearest = i;
      }
    }
    if (nearest == null || nearest == _selected) return;
    HapticUtils.selectionClick();
    setState(() => _selected = nearest);
  }

  String _bucketName(TrendBucket bucket) {
    final start = bucket.start;
    final date = '${logMonthNames[start.month - 1]} ${start.day}';
    return switch (_range) {
      TrendRange.twoWeeks => '${weekdayNames[start.weekday - 1]}, $date',
      TrendRange.threeMonths => 'Week of $date',
      TrendRange.year => '${logMonthNames[start.month - 1]} ${start.year}',
    };
  }

  String _semanticsValue() => [
    for (final bucket in _trend.buckets)
      if (bucket.count > 0) '${_bucketName(bucket)}: ${bucket.description}.',
  ].join(' ');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final selected = _selected == null ? null : _trend.buckets[_selected!];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _trend.summary,
              style: textTheme.titleMedium?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 20),
            SegmentedTabs(
              labels: [for (final range in TrendRange.values) range.label],
              index: _range.index,
              onChanged: _setRange,
            ),
            if (!_trend.isEmpty) ...[
              const SizedBox(height: 22),
              Semantics(
                label: 'Severity of logged symptoms. ${_trend.summary}',
                value: _semanticsValue(),
                excludeSemantics: true,
                child: _Plot(
                  trend: _trend,
                  selected: _selected,
                  grow: _grow,
                  onTouch: _select,
                ),
              ),
              const SizedBox(height: 14),
              ExcludeSemantics(
                child: Text(
                  selected == null
                      ? 'Dots show the average. Bars run from the mildest to '
                            'the strongest entry.'
                      : '${_bucketName(selected)}\n${selected.description}',
                  style: textTheme.bodySmall?.copyWith(
                    color: selected == null
                        ? colors.textTertiary
                        : colors.textPrimary,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(64, 52),
                  padding: EdgeInsets.zero,
                ),
                onPressed: widget.onOpenLog,
                child: const Text('See every entry'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Plot extends StatelessWidget {
  final SymptomTrend trend;
  final int? selected;
  final Animation<double> grow;
  final void Function(double dx, double plotWidth) onTouch;

  const _Plot({
    required this.trend,
    required this.selected,
    required this.grow,
    required this.onTouch,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Axis text shares the plot with the marks, so it stops growing at
    // 1.5 times. The sentence above the plot grows without a limit.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);
    final style = Theme.of(context).textTheme.labelSmall!.copyWith(
      color: colors.textSecondary,
      fontWeight: FontWeight.w500,
    );
    final painter = _PlotPainter(
      trend: trend,
      selected: selected,
      grow: grow,
      colors: colors,
      labelStyle: style,
      scaler: scaler,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final gutter = painter.gutterFor(box.maxWidth);
        void touch(Offset position) =>
            onTouch(position.dx - gutter, box.maxWidth - gutter);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) => touch(details.localPosition),
          onHorizontalDragUpdate: (details) => touch(details.localPosition),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(box.maxWidth, 176 + scaler.scale(26)),
              painter: painter,
            ),
          ),
        );
      },
    );
  }
}

class _PlotPainter extends CustomPainter {
  final SymptomTrend trend;
  final int? selected;
  final Animation<double> grow;
  final AppColors colors;
  final TextStyle labelStyle;
  final TextScaler scaler;

  _PlotPainter({
    required this.trend,
    required this.selected,
    required this.grow,
    required this.colors,
    required this.labelStyle,
    required this.scaler,
  }) : super(repaint: grow);

  /// Severities with a label. The two between them have only a grid line.
  static const Map<int, String> _axis = {
    1: 'Very mild',
    3: 'Moderate',
    5: 'Very severe',
  };

  TextPainter _label(String text, {double maxWidth = double.infinity}) =>
      TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth);

  /// Width of the severity labels on the left.
  late final double _labelWidth = _axis.values
      .map((text) => _label(text).width)
      .reduce(math.max);

  /// Where the plot starts. The labels get at most two fifths of the width,
  /// so a wide font cannot push the marks out.
  double gutterFor(double width) => math.min(_labelWidth + 12, width * 0.4);

  @override
  void paint(Canvas canvas, Size size) {
    final gutter = gutterFor(size.width);
    final labelHeight = scaler.scale(26);
    final top = labelHeight / 2;
    final bottom = size.height - labelHeight - 14;
    final width = size.width - gutter;
    final slot = width / trend.buckets.length;
    double yOf(double severity) => bottom - (severity - 1) / 4 * (bottom - top);

    final grid = Paint()
      ..color = colors.divider
      ..strokeWidth = 1;
    for (var level = 1; level <= 5; level++) {
      final y = yOf(level.toDouble());
      canvas.drawLine(Offset(gutter, y), Offset(size.width, y), grid);
      final text = _axis[level];
      if (text == null) continue;
      final label = _label(text, maxWidth: gutter - 12);
      label.paint(canvas, Offset(0, y - label.height / 2));
    }

    if (selected case final index?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            gutter + slot * index,
            top - 12,
            gutter + slot * (index + 1),
            bottom + 12,
          ),
          const Radius.circular(8),
        ),
        Paint()..color = colors.primary.withValues(alpha: 0.14),
      );
    }

    final growth = Curves.easeOutCubic.transform(grow.value);
    final bar = Paint()
      ..color = colors.chartLine.blend(colors.surface, 0.34)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final ring = Paint()..color = colors.surface;
    final dot = Paint()..color = colors.chartLine;
    for (var i = 0; i < trend.buckets.length; i++) {
      final bucket = trend.buckets[i];
      final average = bucket.average;
      if (average == null) continue;
      final x = gutter + slot * (i + 0.5);
      final low = bucket.mildest!;
      final high = bucket.strongest!;
      if (low != high) {
        canvas.drawLine(
          Offset(x, yOf(average + (low - average) * growth)),
          Offset(x, yOf(average + (high - average) * growth)),
          bar,
        );
      }
      final center = Offset(x, yOf(average));
      canvas.drawCircle(center, 8 * growth, ring);
      canvas.drawCircle(center, 6 * growth, dot);
    }

    _paintTimeLabels(canvas, size, gutter, slot, bottom + 18);
  }

  void _paintTimeLabels(
    Canvas canvas,
    Size size,
    double gutter,
    double slot,
    double y,
  ) {
    // The labels are placed from the right, and one that would touch its
    // neighbor is left out.
    var limit = double.infinity;
    for (var i = trend.buckets.length - 1; i >= 0; i--) {
      final text = _timeLabel(i);
      if (text == null) continue;
      final label = _label(text, maxWidth: size.width - gutter);
      final x = (gutter + slot * (i + 0.5) - label.width / 2).clamp(
        gutter,
        size.width - label.width,
      );
      if (x + label.width + 10 > limit) continue;
      label.paint(canvas, Offset(x, y));
      limit = x;
    }
  }

  String? _timeLabel(int index) {
    final start = trend.buckets[index].start;
    final fromEnd = trend.buckets.length - 1 - index;
    final month = logMonthNames[start.month - 1].substring(0, 3);
    switch (trend.range) {
      case TrendRange.twoWeeks:
        if (fromEnd == 0) return 'Today';
        return fromEnd == 6 || fromEnd == 13 ? '$month ${start.day}' : null;
      case TrendRange.threeMonths:
        if (fromEnd == 0) return 'This week';
        return fromEnd == 6 || fromEnd == 12 ? '$month ${start.day}' : null;
      case TrendRange.year:
        return fromEnd % 3 == 0 ? month : null;
    }
  }

  @override
  bool shouldRepaint(_PlotPainter oldDelegate) =>
      oldDelegate.trend != trend ||
      oldDelegate.selected != selected ||
      oldDelegate.colors != colors ||
      oldDelegate.scaler != scaler;
}
