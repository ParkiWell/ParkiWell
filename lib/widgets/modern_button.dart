import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'app_page.dart' show scaledIconSize;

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
                shadows: widget.isOutlined
                    ? null
                    : [
                        BoxShadow(
                          color: fill.withValues(
                            alpha: context.isDarkMode ? 0.16 : 0.24,
                          ),
                          blurRadius: _isPressed ? 8 : 20,
                          offset: Offset(0, _isPressed ? 3 : 8),
                        ),
                      ],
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
                    if (widget.icon != null) ...[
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
                        // Past 2x a one-word label breaks mid-word inside
                        // the capsule, so the label stops growing there.
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 2),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: label,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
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

class ModernIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color? backgroundColor;
  final Color? iconColor;
  final double size;
  final bool isCircle;
  final String? semanticLabel;

  const ModernIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.backgroundColor,
    this.iconColor,
    this.size = 48,
    this.isCircle = false,
    this.semanticLabel,
  });

  @override
  State<ModernIconButton> createState() => _ModernIconButtonState();
}

class _ModernIconButtonState extends State<ModernIconButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = widget.backgroundColor ?? context.filledButtonColor;
    final semanticLabel =
        widget.semanticLabel ??
        switch (widget.icon) {
          Icons.edit || Icons.edit_outlined => 'Edit',
          Icons.delete || Icons.delete_outline_rounded => 'Delete',
          _ => 'Action',
        };

    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: () {
          HapticUtils.lightImpact();
          widget.onPressed();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: _isPressed ? fill.blend(colors.textOnPrimary, 0.12) : fill,
            shape: widget.isCircle ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: widget.isCircle
                ? null
                : BorderRadius.circular(AppRadius.control),
          ),
          child: Icon(
            widget.icon,
            color: widget.iconColor ?? colors.textOnPrimary,
            size: widget.size * 0.46,
          ),
        ),
      ),
    );
  }
}

/// A floating capsule button for the main action of a list screen.
class ModernFAB extends StatefulWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final Color? backgroundColor;
  final Color? iconColor;
  final String? label;
  final bool extended;

  const ModernFAB({
    super.key,
    required this.icon,
    required this.onPressed,
    this.backgroundColor,
    this.iconColor,
    this.label,
    this.extended = false,
  });

  @override
  State<ModernFAB> createState() => _ModernFABState();
}

class _ModernFABState extends State<ModernFAB> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fill = context.filledButtonColor;
    final foreground = widget.iconColor ?? colors.textOnPrimary;
    final hasLabel = widget.extended && widget.label != null;

    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: () {
          HapticUtils.lightImpact();
          widget.onPressed();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(
            minHeight: AppSpace.control,
            minWidth: AppSpace.control,
          ),
          padding: EdgeInsets.symmetric(horizontal: hasLabel ? 22 : 16),
          decoration: ShapeDecoration(
            color: _isPressed ? fill.blend(colors.textOnPrimary, 0.12) : fill,
            shape: const StadiumBorder(),
            shadows: [
              BoxShadow(
                color: fill.withValues(alpha: context.isDarkMode ? 0.2 : 0.28),
                blurRadius: _isPressed ? 10 : 22,
                offset: Offset(0, _isPressed ? 4 : 10),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, color: foreground, size: 22),
              if (hasLabel) ...[
                const SizedBox(width: 10),
                ExcludeSemantics(
                  child: Text(
                    widget.label!,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: foreground,
                      fontSize: 17,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
