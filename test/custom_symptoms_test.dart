import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/saved_symptom.dart' show Severity;
import 'package:parkiwell/Manage/severity_picker.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = CustomSymptomStore.shared;
  late final Singleton singleton;

  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await store.clear();
    singleton.log.clear();
    singleton.logIDs.clear();
  });

  group('the names', () {
    test('typed text becomes a tidy name', () {
      expect(CustomSymptomStore.clean('  hand   cramps '), 'Hand cramps');
      expect(CustomSymptomStore.clean('dizzy: standing'), 'Dizzy standing');
      expect(CustomSymptomStore.clean(' : '), isNull);
      expect(
        CustomSymptomStore.clean('a' * 90),
        hasLength(CustomSymptomStore.maximumLength),
      );
    });

    test('they survive a restart', () async {
      await store.add('Hand cramps');
      await store.load();
      expect(store.names, ['Hand cramps']);
    });

    test('a removed name still explains old entries', () async {
      await store.add('Hand cramps');
      await store.remove('Hand cramps');
      expect(store.names, isEmpty);
      expect(splitSymptom('Hand cramps: left'), (
        symptom: 'Hand cramps',
        note: 'left',
      ));
      await store.add('Hand cramps');
      expect(store.known, ['Hand cramps'], reason: 'no name is kept twice');
    });

    test('another spelling of a name is the same symptom', () async {
      await store.add('Hand cramps');
      await store.remove('Hand cramps');
      await store.add('Hand Cramps');
      expect(store.known, ['Hand Cramps']);
      expect(splitSymptom('Hand cramps: left: hand'), (
        symptom: 'Hand Cramps',
        note: 'left: hand',
      ));
      expect(splitSymptom('HAND CRAMPS').symptom, 'Hand Cramps');
      expect(splitSymptom('tremor').symptom, 'Tremor');
      expect(splitSymptom('Hand cramps at night').symptom, isNull);
    });

    test('a backup carries them to another phone', () async {
      await store.add('Hand cramps');
      final backup = await singleton.exportBackupJson();
      await store.clear();
      await store.add('Dizziness');
      expect(await singleton.importBackupJson(backup), isTrue);
      expect(store.names, ['Dizziness', 'Hand cramps']);
    });
  });

  Future<void> openForm(WidgetTester tester, {double textScale = 1}) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const EditLogScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> addOwn(WidgetTester tester, String name) async {
    await tester.ensureVisible(find.text('Other'));
    await tester.pump();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, name);
    await tester.tap(find.text('Add symptom'));
    await tester.pumpAndSettle();
  }

  testWidgets('a new symptom is selected and saved with the entry', (
    tester,
  ) async {
    await openForm(tester);
    await addOwn(tester, 'hand cramps');
    expect(find.text('Hand cramps'), findsOneWidget);
    await tester.ensureVisible(find.text('Mild'));
    await tester.tap(find.text('Mild'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Save symptom'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(singleton.log.single[1], 'Hand cramps');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('adding a symptom keeps the rest of the entry', (tester) async {
    await openForm(tester);
    await tester.ensureVisible(find.text('Severe'));
    await tester.pump();
    await tester.tap(find.text('Severe'));
    await tester.enterText(find.byType(TextField), 'after lunch');
    await tester.pumpAndSettle();
    await addOwn(tester, 'hand cramps');

    expect(
      tester.widget<SeverityPicker>(find.byType(SeverityPicker)).value,
      Severity.severe,
    );
    expect(find.text('after lunch'), findsOneWidget);
    // Closing the sheet without a name changes nothing either.
    await tester.ensureVisible(find.text('Other'));
    await tester.pump();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SeverityPicker>(find.byType(SeverityPicker)).value,
      Severity.severe,
    );
    expect(find.text('after lunch'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Save symptom'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(singleton.log.single.sublist(1), [
      'Hand cramps: after lunch',
      'Severe',
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a common name is selected instead of added again', (
    tester,
  ) async {
    await openForm(tester);
    await addOwn(tester, 'tremor');
    expect(store.names, isEmpty);
    expect(find.text('Tremor'), findsOneWidget);
  });

  testWidgets('an empty name explains what is missing', (tester) async {
    await openForm(tester);
    await addOwn(tester, '  ');
    expect(find.text('Enter a name for the symptom.'), findsOneWidget);
    expect(store.names, isEmpty);
  });

  testWidgets('a symptom can be removed and brought back', (tester) async {
    for (final name in ['Hand cramps', 'Dizziness', 'Cold feet']) {
      await store.add(name);
    }
    await openForm(tester, textScale: 2);
    await tester.ensureVisible(find.text('Other'));
    await tester.pump();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    final remove = find.byTooltip('Remove Dizziness');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    final place = tester.getCenter(remove);
    await tester.tapAt(place);
    await tester.pump(const Duration(milliseconds: 200));
    expect(store.names, ['Hand cramps', 'Cold feet']);
    expect(find.text('Dizziness removed'), findsOneWidget);

    // The second tap of a tremor does not undo the first one.
    await tester.tapAt(place);
    await tester.pump(kTouchSettle * 2);
    expect(store.names, ['Hand cramps', 'Cold feet']);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(store.names, ['Hand cramps', 'Dizziness', 'Cold feet']);
    expect(tester.takeException(), isNull);
  });
}
