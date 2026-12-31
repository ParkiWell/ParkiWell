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

  testWidgets('one tap sets the focus, and other areas can follow', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('What would you like to focus on?'), findsOneWidget);
    expect(find.text('Other areas of interest (optional)'), findsNothing);

    await choose(tester, 'Speech');
    expect(store.first, CareFocus.speech);
    expect(store.selected, {CareFocus.speech});

    // The three other areas follow, without an order.
    expect(find.text('Other areas of interest (optional)'), findsOneWidget);
    await tester.tap(find.text('Medications').last);
    await tester.pumpAndSettle();
    expect(store.first, CareFocus.speech);
    expect(store.selected, {CareFocus.speech, CareFocus.medications});
    expect(
      describePriorities(store.priorities),
      'Mainly speech, also medications',
    );
  });

  test('the message names every tab that is different', () {
    const none = Priorities.none;
    Priorities of(CareFocus first, [Set<CareFocus> others = const {}]) =>
        Priorities(chosen: {first, ...others}, first: first);
    final (medications, symptoms, movement, speech) = (
      CareFocus.medications,
      CareFocus.symptoms,
      CareFocus.movement,
      CareFocus.speech,
    );
    for (final (before, now, message) in [
      (
        none,
        of(speech),
        'Your focus is now speech. Home and Practice have changed to match.',
      ),
      (
        none,
        of(symptoms),
        'Your focus is now symptoms. Home and Health have changed to match.',
      ),
      (
        none,
        of(medications),
        'Your focus is now medications. Home has changed to match.',
      ),
      // Health and Practice go back to their usual start.
      (
        of(speech),
        of(symptoms),
        'Your focus is now symptoms. Home, Health, and Practice have changed '
            'to match.',
      ),
      (
        of(speech),
        none,
        'Your focus areas are cleared. Home and Practice have changed to match.',
      ),
      (
        of(movement),
        of(movement, {symptoms}),
        'Your focus areas are saved. Home has changed to match.',
      ),
      (
        of(medications),
        of(medications, {speech}),
        'Your focus areas are saved. Home and Practice have changed to match.',
      ),
      (of(speech), of(speech), null),
      (none, none, null),
    ]) {
      expect(focusChangeMessage(before, now), message);
    }
  });

  testWidgets('an area is offered only where it changes something', (
    tester,
  ) async {
    await open(tester);
    await choose(tester, 'Medications');
    // Symptoms already come right after the medications.
    expect(find.text('Symptoms'), findsOneWidget);
    expect(find.text('Movement'), findsNWidgets(2));

    await tester.ensureVisible(find.text('Speech').first);
    await tester.tap(find.text('Speech').first);
    await tester.pumpAndSettle();
    expect(find.text('Symptoms'), findsNWidgets(2));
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

    await choose(tester, 'Clear my choices');
    expect(store.first, isNull);
    expect(store.selected, isEmpty);
    expect(find.text('Clear my choices'), findsNothing);
    await choose(tester, 'Done');
    expect(
      find.textContaining('Your focus areas are cleared.'),
      findsOneWidget,
    );
  });

  testWidgets('several stored areas without a first one stay chosen', (
    tester,
  ) async {
    await store.save({CareFocus.speech, CareFocus.symptoms});
    expect(describePriorities(store.priorities), 'Choose what to focus on');
    await open(tester);
    await tester.tap(find.text('Symptoms').first);
    await tester.pumpAndSettle();
    expect(store.first, CareFocus.symptoms);
    expect(store.selected, {CareFocus.speech, CareFocus.symptoms});
  });

  testWidgets('no change gives no message', (tester) async {
    await open(tester);
    await choose(tester, 'Done');
    expect(find.textContaining('changed to match'), findsNothing);
  });

  testWidgets('a screen reader hears two groups with a state for each choice', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await store.save({CareFocus.speech});
    await open(tester);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Speech, Speech practice')),
      ),
      matchesSemantics(
        label: 'Speech, Speech practice and your weekly goal',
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
