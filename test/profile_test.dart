import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/profile.dart';
import 'package:parkiwell/profile/profile_facts.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The saved mode takes effect in the member test, which initializes the
  // singleton. Until then the person is a guest.
  SharedPreferences.setMockInitialValues(<String, Object>{
    'parkiwell_account_mode_v1': 'account',
  });
  final singleton = Singleton();

  void clearRecords() {
    singleton.log.clear();
    singleton.schedule.clear();
    singleton.recoverySessions.clear();
    singleton.medicationEvents.clear();
  }

  setUp(() async {
    clearRecords();
    singleton.name = 'Janet Rivera';
    singleton.page = 4;
    singleton.setTherapyGoals(weeklySpeech: 3, weeklyPhysical: 4);
    await CareFocusStore.shared.clear();
  });

  void addRecords() {
    singleton.log.add(['08:00, 1 March 2026', 'Tremor', 'Mild']);
    singleton.schedule.addAll([
      ['Levodopa', '100 mg', 'Everyday'],
      ['Rasagiline', '1 mg', 'Everyday'],
      ['Amantadine', '100 mg', 'Everyday'],
    ]);
    singleton.recoverySessions.add(<String, dynamic>{
      'id': 'one',
      'type': Singleton.recoveryTypePhysical,
      'video_id': singleton.exercises.keys.first,
      'title': 'Seated Workout',
      'completed_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(402, 1800),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        routes: {
          for (final route in [
            '/logScreen',
            '/editLogScreen',
            '/scheduleScreen',
            '/editScheduleScreen',
          ])
            route: (_) => Scaffold(body: Text(route)),
        },
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget profile() => const Scaffold(body: ProfileScreen());

  Widget sheetHost() => Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showEditProfileSheet(context),
        child: const Text('Open'),
      ),
    ),
  );

  test('the first record dates the page only once it is a month old', () {
    addRecords();
    final facts = ProfileFacts.of(singleton);
    expect(
      facts.recordsSince(DateTime(2026, 12, 28)),
      'Records since March 2026',
    );
    expect(facts.recordsSince(DateTime(2026, 3, 20)), isNull);
    expect(facts.medicationLine, 'Levodopa, Rasagiline, and 1 more');
  });

  testWidgets('records open the screen that holds them', (tester) async {
    addRecords();
    await pump(tester, profile());
    expect(find.text('Janet Rivera'), findsOneWidget);
    expect(find.text('1 of 4'), findsOneWidget);
    expect(find.text('Community posts'), findsNothing);

    await tester.tap(find.text('Symptoms'));
    await tester.pumpAndSettle();
    expect(find.text('/logScreen'), findsOneWidget);
    Navigator.of(tester.element(find.text('/logScreen'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    expect(singleton.page, 2);
  });

  testWidgets('a new person sees first steps and no zeros', (tester) async {
    singleton.name = 'ParkiWell Member';
    await pump(tester, profile());
    expect(find.text('Add your name'), findsOneWidget);
    expect(find.text('ParkiWell Member'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(find.text('4 to go'), findsOneWidget);

    await tester.tap(find.text('Log a symptom'));
    await tester.pumpAndSettle();
    expect(find.text('/editLogScreen'), findsOneWidget);
  });

  testWidgets('focus choices save on each tap', (tester) async {
    await pump(tester, profile());
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keeping my voice strong'));
    await tester.pumpAndSettle();
    expect(CareFocusStore.shared.selected, {CareFocus.speech});

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Keeping my voice strong'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
  });

  testWidgets('goals change from the profile', (tester) async {
    addRecords();
    await pump(tester, profile());
    await tester.tap(find.text('Change goals'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly goal'), findsOneWidget);
  });

  testWidgets('meets tap target and contrast guidelines', (tester) async {
    addRecords();
    final handle = tester.ensureSemantics();
    await pump(tester, profile());
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('fits a small phone with double-size text', (tester) async {
    addRecords();
    singleton.name = 'Alexandra Montgomery-Fitzgerald';
    await pump(tester, profile(), size: const Size(320, 640), textScale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a guest edits their name and sees no email field', (
    tester,
  ) async {
    await pump(tester, sheetHost());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Contact email'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Jan');
    await tester.tap(find.text('Save'));
    // The save waits for the encrypted cache, which needs real time.
    for (var i = 0; i < 20 && find.text('Save').evaluate().isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(singleton.name, 'Jan');
    expect(find.text('Your profile'), findsNothing);
  });

  testWidgets('a member keeps their edits when saving fails', (tester) async {
    await tester.runAsync(singleton.initialize);
    expect(singleton.isGuest, isFalse);
    singleton.name = 'Janet Rivera';
    singleton.email = 'janet@example.com';

    await pump(tester, sheetHost());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final email = find.widgetWithText(TextField, 'Contact email');
    await tester.enterText(email, 'janet');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('name@example.com'), findsOneWidget);

    // No backend answers in a test, so the save itself fails.
    await tester.enterText(email, 'jan@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Jan');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be saved'), findsOneWidget);
    expect(find.text('Jan'), findsOneWidget);
    expect(singleton.name, 'Janet Rivera');
    expect(singleton.email, 'janet@example.com');
  });
}
