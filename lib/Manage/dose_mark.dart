import 'package:flutter/material.dart';

import '../home/drawn_check.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart' show scaledIconSize;

/// The state of a dose as a shape, beside the words that say the same.
///
/// | Shape | State |
/// |---|---|
/// | A filled check | Taken |
/// | A ring with a bar | Skipped |
/// | A thick ring | It needs a record |
/// | A small thin ring | Its time comes later |
class DosePhaseMark extends StatelessWidget {
  final DosePhase phase;

  /// Draws the check of a dose that has just been marked as taken.
  final bool animate;

  const DosePhaseMark(this.phase, {super.key, this.animate = false});

  /// Room for the largest mark, so the words of all rows start at one line.
  static double extentOf(BuildContext context) => scaledIconSize(context, 28);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget ring(double size, Color color, double width, [IconData? icon]) =>
        Container(
          width: scaledIconSize(context, size),
          height: scaledIconSize(context, size),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: color, width: width),
          ),
          child: icon == null
              ? null
              : Icon(icon, size: scaledIconSize(context, 14), color: color),
        );
    return SizedBox.square(
      dimension: extentOf(context),
      child: Center(
        child: switch (phase) {
          DosePhase.taken => DrawnCheck(
            size: extentOf(context),
            fill: colors.medication,
            mark: colors.textOnPrimary,
            animate: animate,
          ),
          DosePhase.skipped => ring(28, colors.border, 2, AppIcons.remove),
          DosePhase.later => ring(14, colors.border, 2),
          DosePhase.due ||
          DosePhase.overdue ||
          DosePhase.anytime => ring(28, colors.primary, 5),
        },
      ),
    );
  }
}
