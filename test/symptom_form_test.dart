import 'dart:convert';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/choice_tile.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/severity_picker.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/symptom_draft.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late Singleton store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = Singleton();
    store.log.clear();
    store.logIDs.clear();
    await SymptomDraftStore.shared.clear();
    await CustomSymptomStore.shared.clear();
  });

  Future<void> open(
    WidgetTester tester,
    Widget form, {
    Size size = usualPhone,
    double textScale = 1,
  }) async {
    await pumpOnPhone(
      tester,
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => form)),
            child: const Text('Start page'),
          ),
        ),
      ),
      size: size,
      textScale: textScale,
    );
    await tester.tap(find.text('Start page'));
    await tester.pumpAndSettle();
  }

  Future<void> tapLive(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
  }

  final save = find.widgetWithText(ModernButton, 'Save symptom');

  bool isInView(WidgetTester tester, Finder finder) {
    final rect = tester.getRect(finder);
    return rect.top >= 0 && rect.bottom <= tester.getRect(save).top;
  }

  testWidgets('a shortcut needs a severity and one more tap', (tester) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    expect(
      find.text('Stiffness'),
      findsNothing,
      reason: 'The other symptoms make way for the severity.',
    );
    expect(isInView(tester, find.text('Very severe')), isTrue);
    await tester.tap(find.text('Severe'));
    await tester.pump();
    await tapLive(tester, save);
    expect(store.log.single.sublist(1), ['Tremor', 'Severe']);
  });

  testWidgets('the chosen symptom can be changed', (tester) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.bySemanticsLabel('Symptom, Tremor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stiffness'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mild'));
    await tester.pump();
    await tapLive(tester, save);
    expect(store.log.single.sublist(1), ['Stiffness', 'Mild']);
  });

  for (final (size, scale) in [
    (usualPhone, 1.0),
    (smallPhone, 1.0),
    (const Size(375, 667), largestText),
    (smallPhone, largestText),
  ]) {
    testWidgets('a symptom brings its severity into view, $size at $scale', (
      tester,
    ) async {
      await open(tester, const EditLogScreen(), size: size, textScale: scale);
      final place = tester.getCenter(find.text('Stiffness'));
      await tester.tapAt(place);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      // The second tap of a tremor must not answer the severity.
      await tester.tapAt(place);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SeverityPicker>(find.byType(SeverityPicker)).value,
        isNull,
      );
      expect(
        isInView(tester, find.text(scale == 1 ? 'Very severe' : 'Very mild')),
        isTrue,
      );
      await tester.pump(kTouchSettle);
      await tester.tap(find.text('Very mild'));
      await tester.pump();
      await tapLive(tester, save);
      expect(store.log.single.sublist(1), ['Stiffness', 'Very Mild']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the check of a large tile stays clear of its words', (
    tester,
  ) async {
    for (final scale in [1.4, 2.0, 3.12]) {
      for (final word in ['Tremor', 'Stiffness', 'Tiredness', 'Dizziness']) {
        await pumpOnPhone(
          tester,
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ChoiceGrid(
                columns: 3,
                minCellWidth: 100,
                children: [
                  ChoiceTile(label: word, selected: true, onTap: () {}),
                ],
              ),
            ),
          ),
          size: smallPhone,
          textScale: scale,
        );
        final label = tester.renderObject<RenderParagraph>(find.text(word));
        final words = label
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: word.length),
            )
            .map((box) => box.right)
            .reduce(math.max);
        expect(
          label.localToGlobal(Offset(words, 0)).dx,
          lessThanOrEqualTo(tester.getRect(find.byType(Icon)).left),
          reason: '$word at $scale',
        );
      }
    }
  });

  testWidgets('every level has the same size, a role, and a state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    final levels = find.bySemanticsLabel(RegExp(r'severity \d of 5$'));
    expect(levels, findsNWidgets(5));
    final sizes = {for (var i = 0; i < 5; i++) tester.getSize(levels.at(i))};
    expect(sizes, hasLength(1));
    expect(sizes.single.height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('Mild'));
    await tester.pump();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Mild, severity 2 of 5')),
      isSemantics(
        isButton: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hint: 'Noticeable but easy to ignore',
      ),
    );
    expect(
      tester.getSemantics(find.text('Severity')),
      isSemantics(isHeader: true),
    );
    handle.dispose();
  });

  testWidgets('an entry that was deleted elsewhere can be saved again', (
    tester,
  ) async {
    store.log.add(['08:30, 12 February 2026', 'Tremor', 'Mild']);
    store.logIDs.add('x');
    await open(tester, const EditLogScreen(entryId: 'x'));
    await tester.tap(find.text('Severe'));
    await tester.pump();
    store.log.clear();
    store.logIDs.clear();
    await tapLive(tester, find.text('Save changes'));
    expect(
      find.text('This entry was deleted on another device'),
      findsOneWidget,
    );
    expect(store.log, isEmpty);
    await tapLive(tester, find.text('Save as new'));
    expect(store.log.single, ['08:30, 12 February 2026', 'Tremor', 'Severe']);
    expect(find.byType(EditLogScreen), findsNothing);
  });

  group('an unfinished entry', () {
    Future<void> goTo(WidgetTester tester, List<AppLifecycleState> way) async {
      for (final state in way) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    Future<void> toBackground(WidgetTester tester) => goTo(tester, const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    Future<void> toForeground(WidgetTester tester) => goTo(tester, const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);

    Future<bool> isKept() async => (await SharedPreferences.getInstance())
        .containsKey(SymptomDraftStore.storageKey);

    testWidgets('returns once after the system closed the app', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await tester.tap(find.text('Moderate'));
      await tester.enterText(find.byType(TextField), 'Left hand, all morning');
      await tester.pump();
      await toBackground(tester);
      expect(await isKept(), isTrue);

      // The app starts again with what was stored then. A test cannot remove a
      // page in the background, because no frames are drawn there.
      final prefs = await SharedPreferences.getInstance();
      final kept = prefs.getString(SymptomDraftStore.storageKey)!;
      await tester.pumpWidget(const SizedBox());
      await toForeground(tester);
      await prefs.setString(SymptomDraftStore.storageKey, kept);
      await open(tester, const EditLogScreen());
      expect(find.text('Continue your unfinished entry?'), findsOneWidget);
      expect(
        find.textContaining('Tremor, Moderate\nLeft hand, all morning\n'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue entry'));
      await tester.pumpAndSettle();
      expect(await isKept(), isFalse);
      expect(find.text('Left hand, all morning'), findsOneWidget);
      expect(
        find.textContaining('Today, '),
        findsOneWidget,
        reason: 'It has the time of the entry and not the present one.',
      );
      await tapLive(tester, save);
      expect(store.log.single.sublist(1), [
        'Tremor: Left hand, all morning',
        'Moderate',
      ]);
    });

    testWidgets('is not offered while the form is still open', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await tester.tap(find.text('Moderate'));
      await tester.pump();
      await toBackground(tester);
      await toForeground(tester);
      expect(await isKept(), isFalse);
      expect(find.text('Continue your unfinished entry?'), findsNothing);
      expect(find.text('Moderate: hard to ignore.'), findsOneWidget);
    });

    testWidgets('can be left behind', (tester) async {
      await tester.runAsync(
        () => SymptomDraftStore.shared.keep(
          SymptomDraft(at: DateTime.now(), symptom: 'Pain'),
        ),
      );
      await open(tester, const EditLogScreen());
      await tester.tap(find.text('Start a new entry'));
      await tester.pumpAndSettle();
      expect(await isKept(), isFalse);
      expect(find.byType(EditLogScreen), findsOneWidget);
      // Nothing was entered, so the form closes at once.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(EditLogScreen), findsNothing);
    });

    testWidgets('an untouched form keeps nothing', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await toBackground(tester);
      expect(await isKept(), isFalse);
      await toForeground(tester);
    });

    test('is encrypted, and signing out removes it', () async {
      FlutterSecureStorage.setMockInitialValues({});
      await SymptomDraftStore.shared.keep(
        SymptomDraft(at: DateTime(2026, 12, 23, 8), note: 'Left hand'),
      );
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(SymptomDraftStore.storageKey)!;
      expect(text, startsWith('enc.v1:'));
      expect(() => jsonDecode(text), throwsFormatException);
      expect((await SymptomDraftStore.shared.read())!.note, 'Left hand');

      // A sign-out while the text is being encrypted.
      final late = SymptomDraftStore.shared.keep(
        SymptomDraft(at: DateTime(2026, 12, 23, 9), note: 'Right hand'),
      );
      await store.signOut();
      await late;
      expect(await isKept(), isFalse);
    });
  });
}
