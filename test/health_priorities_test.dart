import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/profile/care_focus_view.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  final store = CareFocusStore.shared;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.clear();
  });

  /// A page that opens the priorities, as Profile and Home do.
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(402, 1200),
    double textScale = 1,
    bool confirms = true,
  }) async {
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openHealthPriorities(context, confirms: confirms),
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

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('one tap says what comes first, and Home is told', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Also important (optional)'), findsNothing);

    await choose(tester, 'Speech');
    expect(store.first, CareFocus.speech);
    expect(store.selected, {CareFocus.speech});

    // The three other areas follow, without an order.
    expect(find.text('Also important (optional)'), findsOneWidget);
    await tester.tap(find.text('Medications').last);
    await tester.pumpAndSettle();
    expect(store.first, CareFocus.speech);
    expect(store.selected, {CareFocus.speech, CareFocus.medications});
    expect(
      describePriorities(store.priorities),
      'Speech first, then medications',
    );

    await choose(tester, 'Done');
    expect(find.text('Home now shows speech first.'), findsOneWidget);
  });

  testWidgets('the page says what the other areas change', (tester) async {
    await open(tester);
    await choose(tester, 'Medications');
    // Symptoms already come right after the medications.
    expect(find.text('Symptoms'), findsOneWidget);
    expect(find.text('Movement'), findsNWidgets(2));
    expect(
      find.text(
        'On Home, their shortcuts and their rows in This week come right after '
        'your first choice.',
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Speech').first);
    await tester.tap(find.text('Speech').first);
    await tester.pumpAndSettle();
    expect(find.text('Symptoms'), findsNWidgets(2));
    expect(
      find.textContaining('Medications also show more about your next dose.'),
      findsOneWidget,
    );
  });

  testWidgets('an area that is chosen can always be turned off', (
    tester,
  ) async {
    await store.save({
      CareFocus.movement,
      CareFocus.symptoms,
    }, first: CareFocus.movement);
    await open(tester);
    await tester.tap(find.text('Medications').first);
    await tester.pumpAndSettle();
    expect(store.selected, {CareFocus.medications, CareFocus.symptoms});

    // Symptoms already come right after the medications, so the choice goes
    // once it is taken back. The other areas then move up.
    final tile = tester.getCenter(find.text('Symptoms').last);
    await tester.tapAt(tile);
    await tester.pump();
    expect(find.text('Symptoms'), findsOneWidget);
    await tester.tapAt(tile);
    await tester.pumpAndSettle();
    expect(store.selected, {CareFocus.medications});
  });

  testWidgets('a new first area replaces the one before', (tester) async {
    await store.save({
      CareFocus.speech,
      CareFocus.symptoms,
    }, first: CareFocus.speech);
    await open(tester);
    await tester.tap(find.text('Movement').first);
    await tester.pumpAndSettle();
    expect(store.first, CareFocus.movement);
    expect(store.selected, {CareFocus.movement, CareFocus.symptoms});

    await choose(tester, 'No preference');
    expect(store.first, isNull);
    expect(store.selected, isEmpty);
    await choose(tester, 'Done');
    expect(find.text('Home now uses the standard order.'), findsOneWidget);
  });

  testWidgets('several stored areas without a first one stay chosen', (
    tester,
  ) async {
    await store.save({CareFocus.speech, CareFocus.symptoms});
    expect(describePriorities(store.priorities), 'Choose what comes first');
    await open(tester);
    await tester.tap(find.text('Symptoms').first);
    await tester.pumpAndSettle();
    expect(store.first, CareFocus.symptoms);
    expect(store.selected, {CareFocus.speech, CareFocus.symptoms});
  });

  testWidgets('no change gives no message', (tester) async {
    await open(tester);
    await choose(tester, 'Done');
    expect(find.textContaining('Home now'), findsNothing);
  });

  testWidgets('a screen reader hears two groups with a state for each choice', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await store.save({CareFocus.speech});
    await open(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('^Speech, A speech'))),
      matchesSemantics(
        label: 'Speech, A speech session and your goal',
        isButton: true,
        hasCheckedState: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });

  for (final (size, scale) in [
    (smallPhone, largestText),
    (smallPhone, 1.35),
    (const Size(375, 667), largestText),
  ]) {
    testWidgets('names stay whole at $scale on ${size.width} points', (
      tester,
    ) async {
      await store.save({CareFocus.speech});
      await open(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      for (final name in ['Medications', 'Symptoms', 'Movement']) {
        for (final text in find.text(name).evaluate()) {
          final box = tester.renderObject<RenderBox>(
            find.byElementPredicate((element) => element == text),
          );
          // One line of a title is lower than twice its size.
          final style = Theme.of(text).textTheme.titleSmall!;
          final scaler =
              (text.widget as Text).textScaler ?? MediaQuery.textScalerOf(text);
          expect(
            box.size.height,
            lessThan(scaler.scale(style.fontSize!) * 2),
            reason: name,
          );
        }
      }
    });
  }
}
