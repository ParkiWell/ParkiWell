import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'adaptive_layout.dart' show usesLargeText, wholeWordScaler;
import 'app_page.dart' show scaledIconSize;

/// Text size of a button label. At twice its size a label is larger than most
/// titles. Past that, a one-word label breaks inside the word.
TextScaler buttonTextScaler(BuildContext context) =>
    MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2);

/// The smallest letters of a label that is kept on one line at large text.
const double _smallestOneLine = 27;

/// The text size at which [text] takes one line of [width]. A label that would
/// become hard to read wraps instead, but never in the middle of a word.
TextScaler oneLineScaler(
  BuildContext context, {
  required String text,
  required TextStyle style,
  required double width,
}) {
  final wanted = buttonTextScaler(context);
  final needed = TextPainter.computeMaxIntrinsicWidth(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: wanted,
  );
  if (needed <= width) return wanted;
  final size = style.fontSize!;
  // One percent of slack covers the rounding of glyph widths.
  final fitting = wanted.scale(size) * (width / needed) * 0.99;
  if (fitting >= _smallestOneLine) return TextScaler.linear(fitting / size);
  // A phone number is one long word.
  return wholeWordScaler(
    context,
    texts: [text],
    style: style,
    width: width,
    scaler: wanted,
  );
}

/// The button of the app, 56 pixels high or more.
///
/// The filled form is for the main action, and a view has at most one of it,
/// with the dock included. The outlined form is for other actions of the same
/// importance. [TextActionButton] is the rank below, for a way to another page or
/// around the action.
class ModernButton extends StatefulWidget {
  final String text;
  final VoidCallback onPressed;
  final bool isLoading;
  final bool isOutlined;
  final IconData? icon;

  /// A mark after the label, such as a chevron for an action that opens a page.
  final IconData? trailingIcon;

  /// Read in place of [text], when it needs the thing that it acts on.
  final String? semanticLabel;

  /// The fill and the label on silk, where the button is white.
  final Color? backgroundColor;
  final Color? textColor;
  final double? width;
  final EdgeInsets? padding;

  /// Keeps the label on one line at large text, see [oneLineScaler]. It is for a
  /// button that has to be in the first view of a small phone. The button cannot
  /// stand in a parent that measures it first.
  final bool prefersOneLine;

  const ModernButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.isLoading = false,
    this.isOutlined = false,
    this.icon,
    this.trailingIcon,
    this.semanticLabel,
    this.backgroundColor,
    this.textColor,
    this.width,
    this.padding,
    this.prefersOneLine = false,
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
    final padding =
        widget.padding ??
        EdgeInsets.symmetric(
          horizontal: usesLargeText(context) ? AppSpace.s4 : 24,
          vertical: 15,
        );

    void activate() {
      if (widget.isLoading) return;
      HapticUtils.lightImpact();
      widget.onPressed();
    }

    return Semantics(
      container: true,
      button: true,
      enabled: !widget.isLoading,
      label: widget.semanticLabel ?? widget.text,
      value: widget.isLoading ? 'In progress' : null,
      onTap: widget.isLoading ? null : activate,
      excludeSemantics: true,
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
            scale: _isPressed && !reduceMotion ? AppMotion.pressScale : 1,
            duration: AppMotion.press,
            curve: AppMotion.curve,
            child: CustomPaint(
              foregroundPainter: _isFocused
                  ? _FocusRing(widget.backgroundColor ?? colors.textPrimary)
                  : null,
              child: AnimatedContainer(
                duration: AppMotion.press,
                width: widget.width,
                constraints: const BoxConstraints(minHeight: AppSpace.control),
                // The edge counts as padding, so both forms have one size.
                padding: widget.isOutlined
                    ? padding - const EdgeInsets.all(AppEdge.control)
                    : padding,
                decoration: ShapeDecoration(
                  color: widget.isOutlined
                      ? (_isPressed ? colors.surfaceVariant : colors.surface)
                      : (_isPressed
                            ? fill.blend(colors.textPrimary, 0.12)
                            : fill),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(
                      Radius.circular(AppRadius.control),
                    ),
                    side: widget.isOutlined
                        ? BorderSide(
                            color: colors.border,
                            width: AppEdge.control,
                          )
                        : BorderSide.none,
                  ),
                ),
                // The label keeps its place while the action runs, so the
                // button and the content around it do not change size.
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Visibility.maintain(
                      visible: !widget.isLoading,
                      child: _label(context, label),
                    ),
                    if (widget.isLoading)
                      SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          valueColor: AlwaysStoppedAnimation(label),
                        ),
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

  Widget _words(BuildContext context, Color color, TextScaler scaler) => Text(
    widget.text,
    textAlign: TextAlign.center,
    textScaler: scaler,
    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
  );

  Widget _label(BuildContext context, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      // Beside text that wraps, the icon would sit far from the words and take
      // their width.
      if (widget.icon != null && !usesLargeText(context)) ...[
        Icon(widget.icon, color: color, size: scaledIconSize(context, 20)),
        const SizedBox(width: 10),
      ],
      Flexible(
        child: widget.prefersOneLine && usesLargeText(context)
            ? LayoutBuilder(
                builder: (context, box) => _words(
                  context,
                  color,
                  oneLineScaler(
                    context,
                    text: widget.text,
                    style: Theme.of(context).textTheme.labelLarge!,
                    width: box.maxWidth,
                  ),
                ),
              )
            : _words(context, color, buttonTextScaler(context)),
      ),
      if (widget.trailingIcon != null && !usesLargeText(context)) ...[
        const SizedBox(width: AppSpace.s2),
        Icon(
          widget.trailingIcon,
          color: color,
          size: scaledIconSize(context, 16),
        ),
      ],
    ],
  );
}

/// The ring of keyboard focus. It stands outside the button, where it contrasts
/// with the page whatever the fill of the button.
class _FocusRing extends CustomPainter {
  const _FocusRing(this.color);

  final Color color;

  static const double _gap = 3;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(AppRadius.control),
    ).inflate(_gap + AppEdge.focus / 2),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = AppEdge.focus,
  );

  @override
  bool shouldRepaint(_FocusRing old) => old.color != color;
}

/// Lines the words of a text button up with the text above it.
const EdgeInsets inlineActionPadding = EdgeInsets.symmetric(vertical: 12);

/// A secondary action shown as text, such as a link to more detail. It has the
/// height and the text growth of [ModernButton], so the two match when they
/// stack.
class TextActionButton extends StatelessWidget {
  const TextActionButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.semanticLabel,
    this.isDestructive = false,
    this.isInline = false,
    this.color,
  });

  final String text;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Starts at the edge of the text around it, for an action inside content. The
  /// other actions stand centered below a button.
  final bool isInline;

  /// Read in place of [text], when it needs the thing that it acts on.
  final String? semanticLabel;
  final bool isDestructive;

  /// Replaces the link color, on a dark or a colored surface.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final button = TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: color ?? (isDestructive ? colors.error : null),
        padding: isInline ? inlineActionPadding : null,
      ),
      onPressed: onPressed == null
          ? null
          : () {
              HapticUtils.lightImpact();
              onPressed!();
            },
      icon: icon == null || usesLargeText(context)
          ? null
          : Icon(icon, size: scaledIconSize(context, 20)),
      label: Text(
        text,
        semanticsLabel: semanticLabel,
        textAlign: isInline ? TextAlign.start : TextAlign.center,
        textScaler: buttonTextScaler(context),
      ),
    );
    return isInline
        ? Align(alignment: AlignmentDirectional.centerStart, child: button)
        : button;
  }
}
