import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'choice_tile.dart';
import 'saved_symptom.dart';

/// One hue that deepens with each level. Height and text carry the same
/// meaning, so the color is never needed to read a level.
Color severityFill(AppColors colors, int level) =>
    colors.surface.blend(colors.primary, 0.34 + 0.165 * (level - 1));

/// Sets how severe a symptom was, with one labeled choice for each level.
///
/// The choices are rising bars where five labels fit side by side, and a list
/// otherwise. A finger that slides across the bars also ticks through the
/// levels.
class SeverityPicker extends StatelessWidget {
  /// Null until the person selects a level.
  final Severity? value;
  final ValueChanged<Severity> onChanged;

  const SeverityPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static const double _height = 88;

  /// Width of the longest word in the labels, in the weight of a selected
  /// one, so no label breaks inside a word.
  static double _widestWord(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: [
          for (final severity in Severity.values)
            severity.label.replaceAll(' ', '\n'),
        ].join('\n'),
        style: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  void _select(Severity next) {
    if (next == value) return;
    // A more severe level gives a stronger tap.
    switch (next) {
      case Severity.veryMild || Severity.mild:
        HapticUtils.selectionClick();
      case Severity.moderate || Severity.severe:
        HapticUtils.lightImpact();
      case Severity.verySevere:
        HapticUtils.mediumImpact();
    }
    onChanged(next);
  }

  void _slideTo(double x, double width) {
    final index = (x / width * Severity.values.length).floor();
    _select(Severity.values[index.clamp(0, Severity.values.length - 1)]);
  }

  static String _semanticLabel(Severity severity) =>
      '${severity.label}, severity ${severity.level} of 5';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      return box.maxWidth / Severity.values.length < _widestWord(context)
          ? _buildList()
          : _buildBars(context, box.maxWidth);
    },
  );

  Widget _buildList() => Column(
    children: [
      for (final severity in Severity.values) ...[
        if (severity.index > 0) const SizedBox(height: AppSpace.s2),
        ChoiceTile(
          label: severity.label,
          detail: severity.feeling,
          semanticLabel: _semanticLabel(severity),
          selected: severity == value,
          onTap: () => _select(severity),
        ),
      ],
    ],
  );

  Widget _buildBars(BuildContext context, double width) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final level = value?.level ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          excludeFromSemantics: true,
          onHorizontalDragUpdate: (details) =>
              _slideTo(details.localPosition.dx, width),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final severity in Severity.values)
                  Expanded(
                    child: Semantics(
                      button: true,
                      inMutuallyExclusiveGroup: true,
                      checked: severity == value,
                      label: _semanticLabel(severity),
                      onTap: () => _select(severity),
                      excludeSemantics: true,
                      // The gap belongs to the target, so a tap between two
                      // bars still counts.
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _select(severity),
                        child: Column(
                          children: [
                            Container(
                              height: _height,
                              alignment: Alignment.bottomCenter,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.s1,
                              ),
                              child: _Bar(
                                severity: severity,
                                height:
                                    _height * (0.36 + 0.16 * severity.index),
                                filled: severity.level <= level,
                                current: severity == value,
                                fill: severityFill(colors, severity.level),
                                still: still,
                              ),
                            ),
                            const SizedBox(height: AppSpace.s2),
                            Text(
                              severity.label,
                              textAlign: TextAlign.center,
                              style: textTheme.labelMedium?.copyWith(
                                height: 1.2,
                                color: severity == value
                                    ? colors.textPrimary
                                    : null,
                                fontWeight: severity == value
                                    ? FontWeight.w800
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s3),
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              Text(
                value == null
                    ? 'No severity selected'
                    : '${value!.label}, $level of 5',
                textAlign: TextAlign.center,
                style: textTheme.titleSmall?.copyWith(
                  color: value == null ? colors.textSecondary : null,
                ),
              ),
              if (value case final chosen?)
                Text(
                  chosen.feeling,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  final Severity severity;
  final double height;
  final bool filled;
  final bool current;
  final Color fill;
  final bool still;

  const _Bar({
    required this.severity,
    required this.height,
    required this.filled,
    required this.current,
    required this.fill,
    required this.still,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedContainer(
      // Later bars finish later, so the fill runs up the steps.
      duration: still
          ? Duration.zero
          : Duration(milliseconds: 150 + 45 * severity.index),
      curve: AppMotion.curve,
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: current
            ? colors.primary
            : filled
            ? fill
            : colors.surface,
        // The fill of an empty bar is too faint to show a control.
        border: Border.all(
          color: filled ? colors.primary : colors.border,
          width: AppEdge.control,
        ),
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: current
          ? Icon(AppIcons.check, size: 20, color: colors.textOnPrimary)
          : null,
    );
  }
}

/// The same five bars at the size of a word, for a list.
class SeverityMeter extends StatelessWidget {
  final Severity? severity;

  const SeverityMeter({super.key, required this.severity});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(38, 30),
        painter: _MeterPainter(severity?.level ?? 0, context.colors),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  final int level;
  final AppColors colors;

  const _MeterPainter(this.level, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 3.0;
    final width = (size.width - gap * 4) / 5;
    for (var i = 0; i < 5; i++) {
      final height = size.height * (0.36 + 0.16 * i);
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (width + gap), size.height - height, width, height),
        const Radius.circular(2.5),
      );
      canvas.drawRRect(
        bar,
        Paint()..color = i < level ? colors.primary : colors.divider,
      );
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.level != level || old.colors != colors;
}
