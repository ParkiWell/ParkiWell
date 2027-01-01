import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/longitudinal_analytics.dart' show DoseComparison;
import '../services/saved_symptom.dart';
import '../services/symptom_trend.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/figures.dart';
import '../widgets/liquid_glass.dart' show surfaceDecoration;
import '../widgets/modern_button.dart' show TextActionButton;
import 'record_filter.dart';

/// What was recorded in a period, and how severe one symptom was over time.
///
/// Every day, week, or month with entries for the symptom shows a dot at the
/// average severity, on a bar that runs from the mildest to the most severe
/// entry. A time without entries stays empty, because no entry does not mean
/// no symptoms.
class SymptomTrendCard extends StatefulWidget {
  final List<SavedSymptom> entries;
  final DateTime now;

  /// The severity of one symptom after a dose and at other times. Leave it out
  /// when there are too few records to compare.
  final DoseComparison? comparison;

  const SymptomTrendCard({
    super.key,
    required this.entries,
    required this.now,
    this.comparison,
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

  /// Null until the person selects a symptom. The chart then follows the
  /// symptom recorded most often in the period.
  String? _symptom;
  int? _selected;

  SymptomTrend _build() =>
      SymptomTrend.build(widget.entries, _range, widget.now, symptom: _symptom);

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

  void _setRange(TrendRange range) {
    if (range == _range) return;
    HapticUtils.selectionClick();
    setState(() {
      _range = range;
      _trend = _build();
      _selected = null;
    });
    _replay();
  }

  /// Four tabs with large text would stand below each other and push the facts off
  /// the screen.
  Future<void> _chooseRange() async {
    final chosen = await showFilterSheet<TrendRange>(
      context,
      title: 'Time period',
      selected: _range,
      options: [
        for (final range in TrendRange.values) FilterOption(range, range.title),
      ],
    );
    if (chosen != null && mounted) _setRange(chosen.value);
  }

  Future<void> _chooseSymptom() async {
    final chosen = await showFilterSheet<String>(
      context,
      title: 'Choose a symptom',
      selected: _trend.symptom,
      options: [
        for (final (:name, :count) in _trend.symptoms)
          FilterOption(name, name, detail: entryCount(count)),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _symptom = chosen.value;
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

  VoidCallback? _stepper(int direction) => switch (_neighbor(direction)) {
    null => null,
    final next => () {
      HapticUtils.selectionClick();
      setState(() => _selected = next);
    },
  };

  /// The nearest bucket with entries before or after the selected one, for
  /// [direction] -1 or 1. Null when there is none.
  int? _neighbor(int direction) {
    for (
      var i = _selected! + direction;
      i >= 0 && i < _trend.buckets.length;
      i += direction
    ) {
      if (_trend.buckets[i].count > 0) return i;
    }
    return null;
  }

  String _bucketName(TrendBucket bucket) {
    final start = bucket.start;
    final date = '${logMonthNames[start.month - 1]} ${start.day}';
    return switch (_range) {
      TrendRange.twoWeeks ||
      TrendRange.month => '${weekdayNames[start.weekday - 1]}, $date',
      TrendRange.threeMonths => 'Week of $date',
      TrendRange.year => '${logMonthNames[start.month - 1]} ${start.year}',
    };
  }

  String _semanticsValue() {
    final empty = _trend.buckets.where((bucket) => bucket.count == 0).length;
    return [
      for (final bucket in _trend.buckets)
        if (bucket.count > 0) '${_bucketName(bucket)}: ${bucket.description}.',
      if (empty > 0)
        'No entries in $empty other ${_range.unit}${empty == 1 ? '' : 's'}.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: surfaceDecoration(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Four tabs need nearly the whole width of the card.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.s2),
              child: _buildRanges(context),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.card,
                AppSpace.s4,
                AppSpace.card,
                AppSpace.s3,
              ),
              child: _buildFacts(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRanges(BuildContext context) {
    final labels = [for (final range in TrendRange.values) range.label];
    return LayoutBuilder(
      builder: (context, box) =>
          SegmentedTabs.fitsOneLine(
            context,
            labels: labels,
            width: box.maxWidth,
          )
          ? SegmentedTabs(
              labels: labels,
              index: _range.index,
              onChanged: (index) => _setRange(TrendRange.values[index]),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s2,
                AppSpace.s2,
                AppSpace.s2,
                0,
              ),
              child: FilterField(
                label: 'Time period',
                value: _range.title,
                onTap: _chooseRange,
              ),
            ),
    );
  }

  Widget _buildFacts(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_trend.isEmpty)
          WholeWordText(
            'No symptom entries for this period',
            style: textTheme.titleSmall,
          )
        else
          // The control above shows the period, which a screen reader hears
          // again with the figures.
          Semantics(
            container: true,
            label: _range.title,
            child: KeyFigures([
              (_trend.total, _trend.total == 1 ? 'entry' : 'entries'),
              (_trend.days, _trend.days == 1 ? 'day logged' : 'days logged'),
            ]),
          ),
        if (_trend.previous case final previous?) ...[
          const SizedBox(height: AppSpace.s2),
          LabeledValue(label: _range.previousTitle, value: previous),
        ],
        if (_trend.symptoms.length > 1) ...[
          const SizedBox(height: AppSpace.s6),
          _heading('Entries by symptom', textTheme),
          MeasureBars([
            for (final (:name, :count) in _trend.symptoms.take(_mostBars))
              MeasureBar(label: name, value: count.toDouble(), text: '$count'),
          ]),
        ],
        if (_trend.isEmpty)
          ..._buildEmpty(textTheme)
        else if (_trend.symptom case final symptom?)
          ..._buildChart(symptom, textTheme),
        if (widget.comparison case final comparison?
            when _symptom == null || _symptom == comparison.symptom)
          ..._buildComparison(comparison, textTheme),
      ],
    );
  }

  /// Symptoms with a bar. The filter below names the others.
  static const int _mostBars = 6;

  Widget _heading(String words, TextTheme textTheme) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.s2),
    child: Semantics(
      header: true,
      child: WholeWordText(words, style: textTheme.titleSmall),
    ),
  );

  List<Widget> _buildComparison(
    DoseComparison comparison,
    TextTheme textTheme,
  ) => [
    const SizedBox(height: AppSpace.s6),
    _heading('${comparison.symptom} after a dose', textTheme),
    // The period above does not limit the comparison.
    WholeWordText(comparison.sample, style: textTheme.bodyMedium),
    const SizedBox(height: AppSpace.s3),
    Semantics(
      container: true,
      label: comparison.words,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MeasureBars(scale: SeverityLevel.values.length.toDouble(), [
            for (final (label, average) in [
              ('Within ${comparison.hours} hours', comparison.near),
              ('Other times', comparison.other),
            ])
              MeasureBar(
                label: label,
                value: average,
                text: average.toStringAsFixed(1),
              ),
          ]),
          const SizedBox(height: AppSpace.s2),
          WholeWordText(
            'Average severity from 1 (very mild) to 5 (very severe), on days '
            'with a dose recorded as taken.',
            style: textTheme.bodyMedium,
          ),
        ],
      ),
    ),
    const SizedBox(height: AppSpace.s2),
    WholeWordText(
      "This comparison doesn't show what causes a symptom.",
      style: textTheme.bodyMedium,
    ),
  ];

  /// Says when the latest entry was made, and offers the shortest period
  /// that includes it.
  List<Widget> _buildEmpty(TextTheme textTheme) {
    final latest = SymptomTrend.latest(widget.entries);
    if (latest == null) return const [];
    final best = SymptomTrend.bestRange(widget.entries, widget.now);
    return [
      const SizedBox(height: AppSpace.s1),
      WholeWordText(
        'The latest entry is from ${logMonthNames[latest.month - 1]} '
        '${latest.day}, ${latest.year}.',
        style: textTheme.bodyMedium,
      ),
      if (best != _range && !latest.isBefore(best.startAt(widget.now)))
        TextActionButton(
          text: 'View the ${best.title.toLowerCase()}',
          onPressed: () => _setRange(best),
        ),
    ];
  }

  List<Widget> _buildChart(String symptom, TextTheme textTheme) {
    final selected = _selected == null ? null : _trend.buckets[_selected!];
    final unit = _range.unit;
    // A symptom that was selected in another period stays selected here.
    final hasChoice = _trend.symptoms.any((other) => other.name != symptom);
    return [
      const SizedBox(height: AppSpace.s6),
      if (hasChoice)
        FilterField(label: 'Symptom', value: symptom, onTap: _chooseSymptom)
      else
        WholeWordText(symptom, style: textTheme.titleSmall),
      const SizedBox(height: AppSpace.s2),
      if (_trend.symptomFacts.isEmpty)
        WholeWordText('No entries for this period', style: textTheme.bodyMedium)
      else
        LabeledValues(_trend.symptomFacts),
      if (_trend.hasSeverity) ...[
        const SizedBox(height: AppSpace.s4),
        Semantics(
          label: '$symptom severity, ${_range.title.toLowerCase()}',
          value: _semanticsValue(),
          excludeSemantics: true,
          child: _Plot(
            trend: _trend,
            selected: _selected,
            grow: _grow,
            onTouch: _select,
          ),
        ),
        const SizedBox(height: AppSpace.s3),
        if (selected == null)
          ExcludeSemantics(
            child: WholeWordText(
              'Each dot shows the average severity for one $unit'
              '${_trend.hasSeverityRange ? ', and the bar shows the lowest and highest ratings' : ''}. '
              'Tap a dot to see more details.',
              style: textTheme.bodySmall,
            ),
          )
        else
          _SelectedBucket(
            name: _bucketName(selected),
            description: selected.description,
            unit: unit,
            onPrevious: _stepper(-1),
            onNext: _stepper(1),
          ),
      ],
    ];
  }
}

/// The values of one day, week, or month, with a button to each side. A column of
/// the chart is narrow, and these need no aim.
class _SelectedBucket extends StatelessWidget {
  final String name;
  final String description;
  final String unit;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _SelectedBucket({
    required this.name,
    required this.description,
    required this.unit,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    Widget step(IconData icon, String direction, VoidCallback? onPressed) =>
        IconButton(
          tooltip: '$direction $unit with entries',
          onPressed: onPressed,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(AppSpace.target),
          ),
          icon: Icon(icon, size: 22),
        );
    final words = Semantics(
      liveRegion: true,
      container: true,
      child: Column(
        crossAxisAlignment: large
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          WholeWordText(name, style: textTheme.titleSmall),
          WholeWordText(description, style: textTheme.bodyMedium),
        ],
      ),
    );
    final previous = step(AppIcons.back, 'Previous', onPrevious);
    final next = step(AppIcons.forward, 'Next', onNext);
    if (!large) {
      return Row(
        children: [
          previous,
          Expanded(child: words),
          next,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        words,
        Row(
          children: [
            previous,
            const SizedBox(width: AppSpace.s6),
            next,
          ],
        ),
      ],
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

  TextPainter _label(String text, {double maxWidth = double.infinity}) =>
      TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth);

  /// Width of the severity labels on the left.
  late final double _labelWidth = SeverityLevel.values
      .map((level) => _label(level.label).width)
      .reduce(math.max);

  /// Where the plot starts. The labels get less than half of the width, so a wide
  /// font cannot push the marks out.
  double gutterFor(double width) => math.min(_labelWidth + 12, width * 0.46);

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
    for (final level in SeverityLevel.values) {
      final y = yOf(level.rank.toDouble());
      canvas.drawLine(Offset(gutter, y), Offset(size.width, y), grid);
      final label = _label(level.label, maxWidth: gutter - 12);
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
      case TrendRange.month:
        if (fromEnd == 0) return 'Today';
        return fromEnd == 14 || fromEnd == 29 ? '$month ${start.day}' : null;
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
