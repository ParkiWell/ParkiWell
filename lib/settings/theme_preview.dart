import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The three choices of the Appearance page.
enum AppearanceChoice {
  system('System', detail: 'Same as your phone'),
  light('Light'),
  dark('Dark');

  final String label;

  /// Explains a [label] that does not say enough.
  final String? detail;

  const AppearanceChoice(this.label, {this.detail});
}

/// A small drawing of the app in the look of [choice].
///
/// System shows the light app on one side of a diagonal and the dark
/// app on the other.
class ThemePreview extends StatelessWidget {
  final AppearanceChoice choice;
  final double radius;

  const ThemePreview({super.key, required this.choice, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: CustomPaint(
          painter: _ThemePreviewPainter(choice),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _ThemePreviewPainter extends CustomPainter {
  final AppearanceChoice choice;

  const _ThemePreviewPainter(this.choice);

  @override
  void paint(Canvas canvas, Size size) {
    if (choice != AppearanceChoice.dark) {
      _paintApp(canvas, size, AppTheme.lightColors);
    }
    if (choice == AppearanceChoice.light) return;
    canvas.save();
    if (choice == AppearanceChoice.system) {
      canvas.clipPath(
        Path()
          ..moveTo(size.width * 0.78, 0)
          ..lineTo(size.width, 0)
          ..lineTo(size.width, size.height)
          ..lineTo(size.width * 0.22, size.height)
          ..close(),
      );
    }
    _paintApp(canvas, size, AppTheme.darkColors);
    canvas.restore();
  }

  /// Home in miniature: a title, the blue lead, and two rows.
  void _paintApp(Canvas canvas, Size size, AppColors colors) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()..color = colors.background;
    canvas.drawRect(Offset.zero & size, paint);

    void block(double x, double y, double width, double height, Color color) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * x, h * y, w * width, h * height),
          Radius.circular(w * 0.07),
        ),
        Paint()..color = color,
      );
    }

    block(0.12, 0.10, 0.44, 0.06, colors.textPrimary);
    final lead = Rect.fromLTWH(w * 0.12, h * 0.24, w * 0.76, h * 0.30);
    canvas.drawRRect(
      RRect.fromRectAndRadius(lead, Radius.circular(w * 0.11)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3B7BFF), Color(0xFF1949B8)],
        ).createShader(lead),
    );
    block(0.12, 0.62, 0.76, 0.12, colors.surface);
    block(0.12, 0.79, 0.76, 0.12, colors.surface);
  }

  @override
  bool shouldRepaint(_ThemePreviewPainter oldDelegate) =>
      oldDelegate.choice != choice;
}
