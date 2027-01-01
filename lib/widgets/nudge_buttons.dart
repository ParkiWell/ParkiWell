import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'modern_button.dart' show buttonTextScaler;

/// A button that moves a date or a time by one step.
class NudgeButton extends StatelessWidget {
  final String label;

  /// Shown with large text, where [label] would take three lines.
  final String shortLabel;

  /// What the picker now shows. A screen reader speaks it after each press.
  final String value;

  /// Null at the first or the last valid value.
  final VoidCallback? onPressed;

  const NudgeButton({
    super.key,
    required this.label,
    required this.shortLabel,
    required this.value,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final large = usesLargeText(context);
    final text = Text(
      large ? shortLabel : label,
      semanticsLabel: label,
      textAlign: TextAlign.center,
      maxLines: large ? 1 : null,
      textScaler: buttonTextScaler(context),
    );
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.all(AppSpace.s2),
      ),
      onPressed: onPressed,
      child: Semantics(
        value: value,
        // A short label stays on one line. On the smallest phone it gives up
        // some of its size for that.
        child: large ? FittedBox(fit: BoxFit.scaleDown, child: text) : text,
      ),
    );
  }
}

/// The two directions of one step, side by side and of one height.
class NudgePair extends StatelessWidget {
  final Widget earlier;
  final Widget later;

  const NudgePair(this.earlier, this.later, {super.key});

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: earlier),
        const SizedBox(width: AppSpace.s3),
        Expanded(child: later),
      ],
    ),
  );
}
