import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Recovery/goal_editor_sheet.dart';
import 'package:parkiwell/Recovery/recovery_data.dart' show exerciseCountRule;
import 'package:parkiwell/widgets/modern_button.dart';

import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  late List<(int, int)> saved;

  setUpAll(loadAppFont);
  setUp(() => saved = []);

  Future<void> openEditor(
    WidgetTester tester, {
    Size size = usualPhone,
    double textScale = 1,
    int speech = 3,
    int movement = 4,
  }) async {
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showGoalEditorSheet(
              context,
              speechGoal: speech,
              movementGoal: movement,
              onSave: (speech, movement) async {
                saved.add((speech, movement));
                return true;
              },
            ),
            child: const Text('Open'),
          ),
        ),
      ),
      size: size,
      textScale: textScale,
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the goals come before their explanation', (tester) async {
    await openEditor(tester);
    final text = tester.getRect(find.textContaining(exerciseCountRule));
    for (final button in ['More movement sessions', 'More speech sessions']) {
      expect(tester.getRect(find.byTooltip(button)).bottom, lessThan(text.top));
    }
    expect(find.textContaining('For no goal, choose zero.'), findsOneWidget);
  });

  testWidgets('zero is no goal', (tester) async {
    await openEditor(tester, speech: 1);
    await tester.tap(find.byTooltip('Fewer speech sessions'));
    await tester.pump();
    expect(find.text('No goal'), findsOneWidget);
    // There is nothing below zero.
    final fewer = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Fewer speech sessions',
      ),
    );
    expect(fewer.onPressed, isNull);
    await tester.tap(find.text('Save goals'));
    await tester.pumpAndSettle();
    expect(saved, [(0, 4)]);
  });

  for (final size in const [smallPhone, Size(375, 667), usualPhone]) {
    testWidgets('both goals are in view at the largest text on '
        '${size.width.toInt()} points', (tester) async {
      await openEditor(tester, size: size, textScale: largestText);
      final save = tester.getRect(find.byType(ModernButton)).top;
      for (final button in [
        'Fewer movement sessions',
        'More movement sessions',
        'Fewer speech sessions',
        'More speech sessions',
      ]) {
        expect(find.byTooltip(button).hitTestable(), findsOneWidget);
        expect(
          tester.getRect(find.byTooltip(button)).bottom,
          lessThanOrEqualTo(save),
        );
      }
      expect(splitWords(tester), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
