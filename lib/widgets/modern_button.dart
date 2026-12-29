import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart' show usesLargeText;
import 'app_page.dart' show scaledIconSize;

/// Text size of a button label. At twice its size a label is larger than most
/// titles. Past that, a one-word label breaks inside the word.
TextScaler buttonTextScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2);

/// The app's primary button: a full capsule, 56 pixels high.
///
/// The filled form is for the one main action on a screen. The outlined
/// form is for the action beside it.
class ModernButton extends StatefulWidget {
  final String text;
  final VoidCallback onPressed;
  final bool isLoading;
  final bool isOutlined;
  final IconData? icon;
  final Color? backgroundColor;
  final Color? textColor;
  final double? width;
  final EdgeInsets? padding;

  const ModernButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.isLoading = false,
    this.isOutlined = false,
    this.icon,
    this.backgroundColor,
    this.textColor,
    this.width,
    this.padding,
  });

  @override
  State<ModernButton> createState() => _ModernButtonState();
}

class _ModernButtonState extends State<ModernButton> {
  bool _isPressed = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = widget.backgroundColor ?? context.filledButtonColor;
    final label = widget.isOutlined
        ? colors.textPrimary
        : widget.textColor ?? colors.textOnPrimary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    void activate() {
      if (widget.isLoading) return;
      HapticUtils.lightImpact();
      widget.onPressed();
    }

    return Semantics(
      button: true,
      enabled: !widget.isLoading,
      label: widget.text,
      // FocusableActionDetector gives keyboard and switch-access users a
      // way to reach and activate the control.
      child: FocusableActionDetector(
        enabled: !widget.isLoading,
        onShowFocusHighlight: (focused) => setState(() => _isFocused = focused),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              activate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTapDown: (_) {
            if (!widget.isLoading) setState(() => _isPressed = true);
          },
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () => setState(() => _isPressed = false),
          onTap: widget.isLoading ? null : activate,
          child: AnimatedScale(
            scale: _isPressed && !reduceMotion ? 0.98 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: widget.width,
              constraints: const BoxConstraints(minHeight: AppSpace.control),
              padding:
                  widget.padding ??
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
              decoration: ShapeDecoration(
                color: widget.isOutlined
                    ? (_isPressed ? colors.surfaceVariant : colors.surface)
                    : (_isPressed
                          ? fill.blend(colors.textOnPrimary, 0.12)
                          : fill),
                shape: StadiumBorder(
                  side: _isFocused
                      ? BorderSide(color: colors.primaryLight, width: 3)
                      : widget.isOutlined
                      ? BorderSide(color: colors.border, width: 1.2)
                      : BorderSide.none,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.isLoading)
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        valueColor: AlwaysStoppedAnimation(label),
                      ),
                    )
                  else ...[
                    // Beside text that wraps, the icon would sit far from the
                    // words and take their width.
                    if (widget.icon != null && !usesLargeText(context)) ...[
                      Icon(
                        widget.icon,
                        color: label,
                        size: scaledIconSize(context, 20),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Flexible(
                      child: Text(
                        widget.text,
                        textAlign: TextAlign.center,
                        textScaler: buttonTextScaler(context),
                        style: Theme.of(
                          context,
                        ).textTheme.labelLarge?.copyWith(color: label),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A secondary action shown as text, such as a link to more detail. It has the
/// height and the text growth of [ModernButton], so the two match when they
/// stack.
class TextActionButton extends StatelessWidget {
  const TextActionButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.isDestructive = false,
    this.color,
  });

  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isDestructive;

  /// Replaces the link color, on a dark or a colored surface.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: color ?? (isDestructive ? colors.error : null),
      ),
      onPressed: onPressed == null
          ? null
          : () {
              HapticUtils.lightImpact();
              onPressed!();
            },
      icon: icon == null ? null : Icon(icon, size: scaledIconSize(context, 20)),
      label: Text(
        text,
        textAlign: TextAlign.center,
        textScaler: buttonTextScaler(context),
      ),
    );
  }
}
