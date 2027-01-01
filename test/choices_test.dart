import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/choice_pill.dart';
import 'package:parkiwell/widgets/choice_row.dart';
import 'package:parkiwell/widgets/choice_tile.dart';

import 'phone.dart';
import 'real_font.dart';

/// The look and the role of every choice in the app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  final forms = <String, Widget Function(bool selected)>{
    'tile': (selected) =>
        ChoiceTile(label: 'Tremor', selected: selected, onTap: () {}),
    'tile with a detail': (selected) => ChoiceTile(
      label: 'Morning',
      detail: '8:00 AM',
      selected: selected,
      onTap: () {},
    ),
    'row': (selected) =>
        ChoiceRow(label: 'Moderate', selected: selected, onTap: () {}),
    'pill': (selected) =>
        ChoicePill(label: 'Seated', selected: selected, onTap: () {}),
  };

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Size size = usualPhone,
    double textScale = 1,
    bool dark = false,
    bool highContrast = false,
  }) async {
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(AppSpace.gutter),
          child: Align(alignment: Alignment.topLeft, child: child),
        ),
      ),
      size: size,
      textScale: textScale,
      dark: dark,
      highContrast: highContrast,
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a selected pill is filled, and a larger choice has a tint and a check',
    (tester) async {
      for (final MapEntry(key: name, value: form) in forms.entries) {
        for (final (dark, contrast, colors) in [
          (false, false, AppTheme.lightColors),
          (true, false, AppTheme.darkColors),
          (false, true, AppTheme.highContrastLightColors),
          (true, true, AppTheme.highContrastDarkColors),
        ]) {
          BoxDecoration look() =>
              tester
                      .widget<AnimatedContainer>(find.byType(AnimatedContainer))
                      .decoration!
                  as BoxDecoration;
          TextStyle? label() =>
              tester.widget<Text>(find.byType(Text).first).style;
          bool hasCheck() => tester
              .widgetList<Icon>(find.byType(Icon))
              .any(
                (icon) => const [
                  AppIcons.check,
                  AppIcons.checkCircle,
                ].contains(icon.icon),
              );

          await show(tester, form(false), dark: dark, highContrast: contrast);
          expect((look().border! as Border).top.color, colors.border);
          expect(hasCheck(), isFalse, reason: name);

          await show(tester, form(true), dark: dark, highContrast: contrast);
          final edge = (look().border! as Border).top;
          expect((edge.color, edge.width), (colors.primary, 2.0), reason: name);
          expect(label()?.fontWeight, FontWeight.w700, reason: name);
          final isPill = const ['tile', 'pill'].contains(name);
          expect(hasCheck(), !isPill, reason: name);
          if (isPill) {
            expect(look().color, colors.primary);
            expect(label()?.color, colors.textOnPrimary, reason: name);
            // Without a check, the fill alone has to show in shades of gray.
            final (a, b) = (
              colors.primary.computeLuminance(),
              colors.surface.computeLuminance(),
            );
            expect(
              (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05),
              greaterThan(4.5),
            );
          } else {
            expect(look().color, isNot(colors.surface));
            expect(look().color, isNot(colors.primary), reason: 'not a pill');
            expect(label()?.color, colors.onPrimaryTint, reason: name);
          }
        }
      }
    },
  );

  testWidgets('short words keep two columns at the largest text size', (
    tester,
  ) async {
    Future<double> columnsOf(List<String> words) async {
      await pumpOnPhone(
        tester,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: ChoiceGrid(
              columns: 3,
              minCellWidth: 100,
              children: [
                for (final word in words)
                  ChoiceTile(label: word, selected: false, onTap: () {}),
              ],
            ),
          ),
        ),
        size: smallPhone,
        textScale: 3.12,
      );
      expect(tester.takeException(), isNull);
      final tops = {
        for (final word in words) tester.getRect(find.text(word)).center.dy,
      };
      return words.length / tops.length;
    }

    expect(await columnsOf(['Tremor', 'Slowness']), 2);
    expect(await columnsOf(['10 min', '20 min']), 2);
    // A label of two words does not break to fit into half the width.
    expect(await columnsOf(['Walk', 'Exercise class']), 1);
  });

  testWidgets('a tile and a row keep their size when they are selected', (
    tester,
  ) async {
    for (final name in ['tile', 'tile with a detail', 'row']) {
      for (final scale in [1.0, 1.6, largestText]) {
        final sizes = <Size>[];
        for (final selected in [false, true]) {
          await show(
            tester,
            forms[name]!(selected),
            size: smallPhone,
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
          sizes.add(tester.getSize(find.byType(ChoiceSurface)));
        }
        expect(sizes.first, sizes.last, reason: '$name at $scale');
        expect(sizes.first.height, greaterThanOrEqualTo(56));
      }
    }
  });

  testWidgets('the mark is round for one answer and square for several', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final (exclusive, off, on) in [
      (true, AppIcons.circle, AppIcons.checkCircle),
      (false, AppIcons.box, AppIcons.boxChecked),
    ]) {
      for (final (selected, mark) in [(false, off), (true, on)]) {
        for (final choice in [
          ChoiceRow(
            label: 'Morning, 8:00 AM',
            exclusive: exclusive,
            selected: selected,
            onTap: () {},
          ),
          ChoiceTile(
            label: 'Morning',
            detail: '8:00 AM',
            exclusive: exclusive,
            selected: selected,
            onTap: () {},
          ),
        ]) {
          await show(tester, choice);
          expect(find.byIcon(mark), findsOneWidget);
          expect(
            tester.getSemantics(find.bySemanticsLabel('Morning, 8:00 AM')),
            isSemantics(
              isButton: true,
              isChecked: selected,
              isInMutuallyExclusiveGroup: exclusive,
              hasTapAction: true,
            ),
          );
        }
      }
    }
    handle.dispose();
  });
}
