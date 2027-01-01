import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/custom_symptom_sheet.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Recovery/other_movement_sheet.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'stores.dart';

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
      expect(find.text('Save this entry?'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Keep editing'),
        findsOneWidget,
        reason: 'an entry without a symptom cannot be saved',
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
    ('Add your own symptom', showCustomSymptomSheet, 'Add this symptom?'),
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
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mild'));
    await tester.pump();
    await tapAndSettle(tester, find.byTooltip('Back'));
    await tapAndSettle(
      tester,
      find.widgetWithText(FilledButton, 'Save symptom'),
    );
    expect(find.byType(EditLogScreen), findsNothing);
    expect(singleton.log.single[1], 'Tremor');
    await tester.pump(const Duration(seconds: 12));
  });

  group('going back during a slow save', () {
    /// Goes back, which must neither ask nor close anything, and then lets the
    /// save finish.
    Future<void> goBackAndFinish(
      WidgetTester tester,
      SlowStore store,
      Finder form,
    ) async {
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Keep editing'), findsNothing);
      expect(form, findsOneWidget);
      store.release();
      await waitUntil(tester, () => form.evaluate().isEmpty);
      await tester.pumpAndSettle();
    }

    testWidgets('closes the form and not the page below it', (tester) async {
      await open(tester, const _PageBelow(EditLogScreen()));
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tremor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mild'));
      await tester.pump();
      final store = await SlowStore.install();
      await tester.runAsync(() => tester.tap(find.text('Save symptom')));
      await tester.pump();
      await goBackAndFinish(tester, store, find.byType(EditLogScreen));
      expect(singleton.log.single[1], 'Tremor');
      expect(find.byType(_PageBelow), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('adds a named movement once and says so', (tester) async {
      singleton.recoverySessions.clear();
      Object? added;
      await open(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  added = await showOtherMovementSheet(context, singleton),
              child: const Text('Next'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Walk'));
      await tester.pump();
      final store = await SlowStore.install();
      await tester.runAsync(() => tester.tap(find.text('Add to history')));
      await tester.pump();
      await goBackAndFinish(
        tester,
        store,
        find.text('Other physical activity'),
      );
      expect(added, isNotNull);
      expect(singleton.recoverySessions, hasLength(1));
    });

    testWidgets('selects a new custom symptom', (tester) async {
      String? added;
      await open(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  added = await showCustomSymptomSheet(context),
              child: const Text('Next'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hand cramps');
      await tester.pump();
      final store = await SlowStore.install();
      await tester.runAsync(() => tester.tap(find.text('Add symptom')));
      await tester.pump();
      await goBackAndFinish(tester, store, find.text('Add your own symptom'));
      expect(added, 'Hand cramps');
    });
  });
}

/// A page that leads on to [next].
class _PageBelow extends StatelessWidget {
  const _PageBelow(this.next);

  final Widget next;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => next)),
    child: const Text('Next'),
  );
}
