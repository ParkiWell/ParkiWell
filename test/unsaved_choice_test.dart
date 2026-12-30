import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/custom_symptom_sheet.dart';
import 'package:parkiwell/Recovery/goal_editor_sheet.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'account_fixture.dart' show FullStore;

/// A sheet whose choice the device does not store stays open and says so.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> open(
    WidgetTester tester,
    void Function(BuildContext context) sheet,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => sheet(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('weekly goals', (tester) async {
    var works = false;
    await open(
      tester,
      (context) => showGoalEditorSheet(
        context,
        speechGoal: 2,
        movementGoal: 3,
        onSave: (_, _) async => works,
      ),
    );
    await tester.tap(find.text('Save goals'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't save your goals. Try again."), findsOneWidget);

    works = true;
    await tester.tap(find.text('Save goals'));
    await tester.pumpAndSettle();
    expect(find.text('Save goals'), findsNothing);
  });

  testWidgets('a custom symptom', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await CustomSymptomStore.shared.clear();
    final store = SharedPreferencesStorePlatform.instance;
    addTearDown(() => SharedPreferencesStorePlatform.instance = store);
    await open(tester, showCustomSymptomSheet);
    await tester.enterText(find.byType(TextField), 'hand cramps');

    SharedPreferencesStorePlatform.instance = FullStore(store);
    await tester.tap(find.text('Add symptom'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't save the symptom. Try again."), findsOneWidget);
    expect(CustomSymptomStore.shared.names, isEmpty);

    SharedPreferencesStorePlatform.instance = store;
    await tester.tap(find.text('Add symptom'));
    await tester.pumpAndSettle();
    expect(find.text('Add symptom'), findsNothing);
    expect(CustomSymptomStore.shared.names, ['Hand cramps']);
  });
}
