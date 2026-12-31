import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart' show usesLargeText;
import 'app_page.dart' show scaledIconSize;
import 'modern_button.dart' show buttonTextScaler;

/// A text button whose words line up with the edge of the content around it. The
/// side padding of a `TextActionButton` would indent them.
class EdgeTextButton extends StatelessWidget {
  const EdgeTextButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.trailingIcon,
    this.semanticLabel,
  });

  final String text;
  final VoidCallback onPressed;
  final IconData? icon;

  /// A mark after the words, such as an arrow for a list of choices.
  final IconData? trailingIcon;

  /// Read in place of [text].
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final mark = icon ?? trailingIcon;
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s3),
      ),
      onPressed: () {
        HapticUtils.lightImpact();
        onPressed();
      },
      iconAlignment: icon == null ? IconAlignment.end : IconAlignment.start,
      // In front of large text that wraps, a mark would take the width of the
      // words.
      icon: mark == null || (icon != null && usesLargeText(context))
          ? null
          : Icon(mark, size: scaledIconSize(context, icon == null ? 16 : 20)),
      label: Text(
        text,
        semanticsLabel: semanticLabel,
        textScaler: buttonTextScaler(context),
      ),
    );
  }
}
