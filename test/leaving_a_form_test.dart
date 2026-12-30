import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/custom_symptom_sheet.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton()
      ..firstTime = false
      ..name = 'Janet Rivera'
      ..page = AppTab.home;
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    await pumpOnPhone(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => screen)),
          child: const Text('Open'),
        ),
      ),
      size: const Size(402, 1400),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
  }

  group('a symptom entry', () {
    testWidgets('closes at once when nothing was entered', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await goBack(tester);
      expect(find.byType(EditLogScreen), findsNothing);
    });

    testWidgets('asks before it loses a note, and keeps it', (tester) async {
      await open(tester, const EditLogScreen());
      await tester.enterText(find.byType(TextField), 'Left hand, all morning');
      await tester.pump();
      await goBack(tester);
      expect(find.text('Save this symptom?'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Keep editing'),
        findsOneWidget,
        reason: 'an entry without a severity cannot be saved',
      );
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Left hand, all morning'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard entry'));
      await tester.pumpAndSettle();
      expect(find.byType(EditLogScreen), findsNothing);
      expect(singleton.log, isEmpty);
    });
  });

  testWidgets('an edited medication asks before its changes are lost', (
    tester,
  ) async {
    singleton.schedule.add(['Levodopa', '1 tablet', 'Everyday', '08:00']);
    singleton.scheduleIDs.add('a');
    await open(tester, const EditScheduleScreen(scheduleId: 'a'));
    await goBack(tester);
    expect(find.byType(EditScheduleScreen), findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '2 tablets with food');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Save your changes?'), findsOneWidget);
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(find.byType(EditScheduleScreen), findsNothing);
    expect(singleton.schedule.single[1], '1 tablet');
  });

  testWidgets('the edge swipe of iOS works until something changes', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await open(tester, const EditScheduleScreen());
    await tester.enterText(find.byType(TextField).first, 'Levodopa');
    await tester.pumpAndSettle();
    await tester.flingFrom(const Offset(2, 700), const Offset(380, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(EditScheduleScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pumpAndSettle();
    await tester.flingFrom(const Offset(2, 700), const Offset(380, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(EditScheduleScreen), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final (name, show, title) in [
    ('Edit profile', showEditProfileSheet, 'Save your changes?'),
    ('Custom symptoms', showCustomSymptomSheet, 'Add this symptom?'),
  ]) {
    testWidgets('$name keeps typed text from a stray tap and a drag', (
      tester,
    ) async {
      await pumpOnPhone(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      Future<void> openSheet() async {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
      }

      await openSheet();
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();
      expect(find.text(name), findsNothing, reason: 'nothing was typed');

      await openSheet();
      await tester.enterText(find.byType(TextField).first, 'Hand cramps');
      await tester.pump();
      await tester.fling(find.text(name), const Offset(0, 500), 2000);
      await tester.pumpAndSettle();
      expect(find.text('Hand cramps'), findsOneWidget);
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Hand cramps'), findsOneWidget);
    });
  }

  testWidgets('a symptom entry can be saved from the question', (tester) async {
    await open(tester, const EditLogScreen());
    await tester.tap(find.text('Tremor'));
    await tester.tap(find.text('Mild'));
    await tester.pump();
    await goBack(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save symptom'));
    // The store works in real time, and the button turns until it has answered.
    await tester.pump();
    bool isSaving() =>
        find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
    for (var i = 0; i < 100 && (singleton.log.isEmpty || isSaving()); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byType(EditLogScreen), findsNothing);
    expect(singleton.log.single[1], 'Tremor');
    await tester.pump(const Duration(seconds: 12));
  });
}
