import 'package:flutter/material.dart';

import '../services/severity.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/adaptive_layout.dart';

/// Sets how severe a symptom was, with one choice of the same size for each
/// level.
///
/// The word names a level. The bars beside it are the picture that the lists
/// use for the same level.
class SeverityPicker extends StatelessWidget {
  /// Null until the person selects a level.
  final SeverityLevel? value;
  final ValueChanged<SeverityLevel> onChanged;

  const SeverityPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  void _select(SeverityLevel next) {
    if (next == value) return;
    // A more severe level gives a stronger tap.
    switch (next) {
      case SeverityLevel.veryMild || SeverityLevel.mild:
        HapticUtils.selectionClick();
      case SeverityLevel.moderate || SeverityLevel.severe:
        HapticUtils.lightImpact();
      case SeverityLevel.verySevere:
        HapticUtils.mediumImpact();
    }
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final level in SeverityLevel.values)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.s2),
            child: _Level(
              level: level,
              isSelected: level == chosen,
              onTap: () => _select(level),
            ),
          ),
        // The choices already read their meaning aloud.
        ExcludeSemantics(
          child: Text(
            chosen == null
                ? 'From ${SeverityLevel.values.first.feeling.toLowerCase()} to '
                      '${SeverityLevel.values.last.feeling.toLowerCase()}.'
                : '${chosen.label}: ${chosen.feeling.toLowerCase()}.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

class _Level extends StatelessWidget {
  const _Level({
    required this.level,
    required this.isSelected,
    required this.onTap,
  });

  final SeverityLevel level;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = isSelected ? colors.textOnPrimary : colors.textPrimary;
    final radius = BorderRadius.circular(AppRadius.control);
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: isSelected,
      label: '${level.label}, severity ${level.rank} of 5',
      hint: level.feeling,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppMotion.quick,
        curve: AppMotion.curve,
        decoration: BoxDecoration(
          color: isSelected ? colors.primary : colors.surface,
          borderRadius: radius,
          border: Border.all(
            color: isSelected ? colors.primary : colors.border,
            width: AppEdge.control,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s4,
                  vertical: AppSpace.s2,
                ),
                child: Row(
                  children: [
                    // Large text needs the width for the word.
                    if (!usesLargeText(context)) ...[
                      SeverityMeter(
                        level,
                        color: isSelected ? foreground : null,
                      ),
                      const SizedBox(width: AppSpace.s4),
                    ],
                    Expanded(
                      child: WholeWordText(
                        level.label,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: foreground,
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.s2),
                    Icon(
                      isSelected ? AppIcons.checkCircle : AppIcons.circle,
                      size: scaledIconSize(context, 24),
                      color: isSelected ? foreground : colors.border,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The level of a symptom as five small bars. The words beside it carry the same
/// meaning, so the picture is never needed to read a level.
///
/// Only a standard level has one. Empty bars would look like a severity of zero.
class SeverityMeter extends StatelessWidget {
  final SeverityLevel level;

  /// Replaces the color of the bars, on a filled surface.
  final Color? color;

  const SeverityMeter(this.level, {super.key, this.color});

  static const Size size = Size(38, 30);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = color ?? colors.primary;
    return ExcludeSemantics(
      child: CustomPaint(
        size: size,
        painter: _MeterPainter(
          level.rank,
          fill,
          color == null ? colors.divider : fill.withValues(alpha: 0.35),
          // The strong gray of high contrast would look filled as well.
          isRestOutlined: MediaQuery.highContrastOf(context),
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  final int level;
  final Color fill;
  final Color rest;
  final bool isRestOutlined;

  const _MeterPainter(
    this.level,
    this.fill,
    this.rest, {
    required this.isRestOutlined,
  });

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
      if (i < level) {
        canvas.drawRRect(bar, Paint()..color = fill);
      } else if (isRestOutlined) {
        canvas.drawRRect(
          bar.deflate(0.5),
          Paint()
            ..color = rest
            ..style = PaintingStyle.stroke,
        );
      } else {
        canvas.drawRRect(bar, Paint()..color = rest);
      }
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.level != level ||
      old.fill != fill ||
      old.rest != rest ||
      old.isRestOutlined != isRestOutlined;
}
