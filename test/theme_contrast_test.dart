import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/liquid_lens.dart';
import 'package:parkiwell/widgets/silk.dart';

/// Contrast ratio of two opaque colors as WCAG 2 defines it.
double _ratio(Color a, Color b) {
  final light = a.computeLuminance();
  final dark = b.computeLuminance();
  return light > dark
      ? (light + 0.05) / (dark + 0.05)
      : (dark + 0.05) / (light + 0.05);
}

void main() {
  const canvasTop = {'light': Color(0xFFE6EFFF), 'dark': Color(0xFF0D1830)};
  final palettes = <(String, String, AppColors)>[
    ('light', 'light', AppTheme.lightColors),
    ('dark', 'dark', AppTheme.darkColors),
    ('light, high contrast', 'light', AppTheme.highContrastLightColors),
    ('dark, high contrast', 'dark', AppTheme.highContrastDarkColors),
  ];

  for (final (name, mode, colors) in palettes) {
    final top = canvasTop[mode]!;
    final grounds = <String, Color>{
      'surface': colors.surface,
      'canvas': colors.background,
      'top of the canvas': top,
      'still glass': Color.alphaBlend(colors.glassTint, top),
      'pale blue wash': colors.surfaceVariant,
    };

    test('text and links are readable on every surface, $name', () {
      final inks = <String, Color>{
        'primary text': colors.textPrimary,
        'secondary text': colors.textSecondary,
        'tertiary text': colors.textTertiary,
        'link': colors.primary,
        'success': colors.success,
        'warning': colors.warning,
        'error': colors.error,
        'medication': colors.medication,
      };
      for (final ink in inks.entries) {
        for (final ground in grounds.entries) {
          expect(
            _ratio(ink.value, ground.value),
            greaterThanOrEqualTo(4.5),
            reason: '${ink.key} on ${ground.key}',
          );
        }
      }
    });

    test('fills and control edges stand out, $name', () {
      expect(_ratio(colors.textOnPrimary, colors.primary), greaterThan(4.5));
      expect(_ratio(colors.textOnPrimary, colors.error), greaterThan(4.5));
      for (final ground in grounds.entries) {
        expect(
          _ratio(colors.border, ground.value),
          greaterThanOrEqualTo(3),
          reason: 'control edge on ${ground.key}',
        );
      }
    });
  }

  test('white text is readable on every color of the silk card', () {
    const silk = SilkPalette.card;
    for (final color in [
      silk.base,
      silk.deep,
      silk.mid,
      silk.light,
      silk.accent,
    ]) {
      expect(_ratio(Colors.white, color), greaterThanOrEqualTo(4.5));
    }
  });

  test('high contrast draws the edges of cards and rows', () {
    for (final colors in [
      AppTheme.highContrastLightColors,
      AppTheme.highContrastDarkColors,
    ]) {
      expect(_ratio(colors.hairline, colors.surface), greaterThan(4.5));
      expect(_ratio(colors.divider, colors.surface), greaterThan(4.5));
    }
  });

  testWidgets('an iOS switch that is off has a visible track', (tester) async {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final track = theme
          .getAdaptation<SwitchThemeData>()!
          .adapt(
            theme.copyWith(platform: TargetPlatform.iOS),
            const SwitchThemeData(),
          )
          .trackColor!
          .resolve({})!;
      expect(_ratio(track, theme.colorScheme.surface), greaterThan(3));
    }
  });

  test('the glass tint thickens more in dark mode', () {
    // A bright picture under the dark bar hides its labels first.
    expect(
      LensStyle.bar(dark: true).adapt,
      greaterThan(LensStyle.bar(dark: false).adapt),
    );
  });
}
