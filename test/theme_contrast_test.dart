import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/choice_tile.dart';
import 'package:parkiwell/widgets/motion_coach_entry.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/liquid_glass.dart';
import 'package:parkiwell/widgets/liquid_lens.dart';
import 'package:parkiwell/widgets/silk.dart';
import 'package:parkiwell/widgets/status_card.dart';

import 'phone.dart';

/// Contrast ratio of two opaque colors as WCAG 2 defines it.
double _ratio(Color a, Color b) {
  final light = a.computeLuminance();
  final dark = b.computeLuminance();
  return light > dark
      ? (light + 0.05) / (dark + 0.05)
      : (dark + 0.05) / (light + 0.05);
}

void main() {
  final palettes = <(String, AppColors)>[
    ('light', AppTheme.lightColors),
    ('dark', AppTheme.darkColors),
    ('light, high contrast', AppTheme.highContrastLightColors),
    ('dark, high contrast', AppTheme.highContrastDarkColors),
  ];

  for (final (name, colors) in palettes) {
    final top = colors.canvasTop;
    final grounds = <String, Color>{
      'surface': colors.surface,
      'canvas': colors.background,
      'top of the canvas': top,
      'still glass': Color.alphaBlend(colors.glassTint, top),
      'pale blue wash': colors.surfaceVariant,
      'raised card': colors.surfaceRaised,
      'sheet': colors.surfaceSheet,
      'menu': colors.surfaceMenu,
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
        expect(
          _ratio(
            colors.onPrimaryTint,
            Color.alphaBlend(colors.primaryTint, ground.value),
          ),
          greaterThanOrEqualTo(4.5),
          reason: 'selected choice on ${ground.key}',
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
      for (final ground in [
        colors.surface,
        colors.background,
        colors.canvasTop,
        colors.surfaceRaised,
        colors.surfaceSheet,
        colors.surfaceMenu,
      ]) {
        expect(_ratio(colors.hairline, ground), greaterThan(4.5));
        expect(_ratio(colors.divider, ground), greaterThan(4.5));
      }
    }
  });

  testWidgets('high contrast gives every shared card a visible edge', (
    tester,
  ) async {
    final cards = <String, Widget>{
      'card that informs': const SurfaceCard(child: Text('Text')),
      'card that acts': SurfaceCard(onTap: () {}, child: const Text('Text')),
      'group of rows': const GroupedSection(
        children: [GroupedRow(title: 'Row')],
      ),
      for (final tone in StatusTone.values)
        'status card, ${tone.name}': StatusCard(title: 'Text', tone: tone),
      'Motion Coach': const MotionCoachCard(
        practice: (next: null, doneToday: null),
      ),
      'choice': ChoiceTile(label: 'One', selected: false, onTap: () {}),
    };
    for (final dark in [false, true]) {
      for (final MapEntry(key: name, value: card) in cards.entries) {
        await pumpOnPhone(
          tester,
          Scaffold(
            body: Center(
              child: KeyedSubtree(key: ValueKey('$name $dark'), child: card),
            ),
          ),
          dark: dark,
          highContrast: true,
        );
        await tester.pumpAndSettle();
        final colors = dark
            ? AppTheme.highContrastDarkColors
            : AppTheme.highContrastLightColors;
        final outer = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byKey(ValueKey('$name $dark')),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .first;
        final edge = (outer.border! as Border).top;
        expect(edge.width, greaterThanOrEqualTo(1), reason: name);
        expect(edge.color.a, 1, reason: name);
        expect(
          _ratio(edge.color, colors.background),
          greaterThanOrEqualTo(3),
          reason: name,
        );
      }
    }
  });

  test('in dark mode a layer is lighter than the one it covers', () {
    for (final colors in [
      AppTheme.darkColors,
      AppTheme.highContrastDarkColors,
    ]) {
      final layers = [
        colors.background,
        colors.surface,
        colors.surfaceSheet,
        colors.surfaceMenu,
      ].map((color) => color.computeLuminance()).toList();
      expect(layers, [...layers]..sort());
      expect(layers.toSet(), hasLength(layers.length));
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

  test('an Android switch that cannot be used is fainter', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final track = theme.switchTheme.trackColor!;
      for (final state in [
        <WidgetState>{},
        {WidgetState.selected},
      ]) {
        expect(
          track.resolve({...state, WidgetState.disabled})!.a,
          lessThan(track.resolve(state)!.a),
        );
      }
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
