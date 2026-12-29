import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'saved_symptom.dart';

/// One hue that deepens with each level. Height and text carry the same
/// meaning, so the color is never needed to read a level.
Color severityFill(AppColors colors, int level) =>
    colors.surface.blend(colors.primary, 0.34 + 0.165 * (level - 1));

/// Five rising bars that set how strong a symptom was.
///
/// Each bar is a button as tall as the control, and a finger that slides
/// across the bars ticks through the levels.
class SeverityPicker extends StatelessWidget {
  /// Null while a saved level is not one of the five.
  final Severity? value;
  final ValueChanged<Severity> onChanged;

  const SeverityPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static const double _height = 104;

  void _select(Severity next) {
    if (next == value) return;
    // A stronger level gives a stronger tap.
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    final level = value?.level ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: AnimatedSwitcher(
            duration: still ? Duration.zero : const Duration(milliseconds: 180),
            reverseDuration: Duration.zero,
            layoutBuilder: (child, _) => child ?? const SizedBox.shrink(),
            child: SizedBox(
              key: ValueKey(value),
              width: double.infinity,
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Text(
                    value?.label ?? 'Choose a level',
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.6),
                    style: textTheme.headlineSmall?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                  if (value case final value?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(value.feeling, style: textTheme.bodyMedium),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) => GestureDetector(
            excludeFromSemantics: true,
            onHorizontalDragUpdate: (details) =>
                _slideTo(details.localPosition.dx, box.maxWidth),
            child: SizedBox(
              height: _height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final severity in Severity.values)
                    Expanded(
                      child: Semantics(
                        button: true,
                        inMutuallyExclusiveGroup: true,
                        checked: severity == value,
                        label: '${severity.label}, ${severity.level} of 5',
                        onTap: () => _select(severity),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          excludeFromSemantics: true,
                          onTap: () => _select(severity),
                          child: Padding(
                            // The gap belongs to the target, so a tap
                            // between two bars still counts. The shares keep
                            // equal gaps and put the outer bars on the
                            // margins.
                            padding: EdgeInsets.only(
                              left: 2.0 * severity.index,
                              right: 2.0 * (4 - severity.index),
                            ),
                            child: Align(
                              alignment: Alignment.bottomCenter,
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
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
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
      curve: Curves.easeOutCubic,
      height: height,
      decoration: BoxDecoration(
        color: current
            ? colors.primary
            : filled
            ? fill
            : colors.primary.withValues(
                alpha: context.isDarkMode ? 0.18 : 0.10,
              ),
        borderRadius: BorderRadius.circular(16),
      ),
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
