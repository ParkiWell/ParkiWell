import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/profile.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/settings/account_page.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/settings/backup_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_snapshot_fixture.dart';
import 'phone.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The saved mode takes effect in the member test, which initializes the
  // singleton. Until then the person is a guest.
  SharedPreferences.setMockInitialValues(<String, Object>{
    'parkiwell_account_mode_v1': 'account',
  });
  final singleton = Singleton();

  setUp(() async {
    singleton.name = 'Janet Rivera';
    singleton.page = AppTab.profile;
    unawaited(singleton.setTherapyGoals(weeklySpeech: 3, weeklyPhysical: 4));
    await CareFocusStore.shared.clear();
  });

  /// Some values come from the storage of the device, which needs real time.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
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
        home: home,
      ),
    );
    await settle(tester);
  }

  Widget profile([AccountSnapshot? snapshot]) => Scaffold(
    body: ProfileScreen(readAccount: () => snapshot ?? readAccountSnapshot()),
  );

  /// The value at the end of the row with this title.
  String? valueOf(WidgetTester tester, String row) =>
      tester.widget<GroupedRow>(find.widgetWithText(GroupedRow, row)).value;

  Widget sheetHost() => Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showEditProfileSheet(context),
        child: const Text('Open'),
      ),
    ),
  );

  testWidgets('shows the present value of every preference', (tester) async {
    await CareFocusStore.shared.save({
      CareFocus.speech,
      CareFocus.medications,
    }, first: CareFocus.speech);
    await pump(tester, profile());

    expect(find.text('Janet Rivera'), findsOneWidget);
    expect(find.text('Mainly speech, also medications'), findsOneWidget);
    expect(find.text('Movement: 4 per week\nSpeech: 3 per week'), findsOne);
    expect(valueOf(tester, 'Medication reminders'), 'Off');
    expect(valueOf(tester, 'Appearance'), 'Same as device');
    expect(valueOf(tester, 'Motion Coach'), 'Spoken feedback on');
    expect(valueOf(tester, 'Backup and data'), 'Only on this device');
    // Health and Practice hold the records.
    expect(find.text('Health records'), findsNothing);
  });

  test('a goal of zero is no goal', () {
    expect(describeGoals(movement: 0, speech: 0), 'No goals set');
    expect(
      describeGoals(movement: 0, speech: 2),
      'Movement: no goal\nSpeech: 2 per week',
    );
  });

  testWidgets('a guest reads who has the records and can keep a copy', (
    tester,
  ) async {
    await loadAppFont();
    singleton.schedule.add(['Levodopa', '', 'Everyday', '08:00']);
    addTearDown(singleton.schedule.clear);
    await pump(tester, profile(account(isGuest: true, signedIn: false)));
    expect(find.text('Stored only on this device'), findsOneWidget);
    expect(find.text("Your records aren't backed up online."), findsOneWidget);
    // Profile has no main task, so nothing there is filled.
    expect(find.byType(ModernButton), findsNothing);
    expect(find.text('Create an account'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    // The settings below stay in the first view.
    expect(
      tester.getBottomLeft(find.text('Create an account')).dy -
          tester.getTopLeft(find.text('Stored only on this device')).dy,
      lessThan(130),
    );
    for (final row in ['Account', 'Community privacy', 'Sign out']) {
      expect(find.text(row), findsNothing);
    }

    await tester.ensureVisible(find.text('Backup and data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup and data'));
    await tester.pumpAndSettle();
    expect(find.text('Export a backup file'), findsOneWidget);
  });

  testWidgets('a guest without records is offered no empty file', (
    tester,
  ) async {
    await pump(tester, profile(account(isGuest: true, signedIn: false)));
    expect(find.text('Export a backup file'), findsNothing);
    expect(find.text('Create an account'), findsOneWidget);
  });

  testWidgets('erasing everything is the last thing, in a group of its own', (
    tester,
  ) async {
    await pump(tester, profile(account(isGuest: true, signedIn: false)));
    final erase = find.widgetWithText(GroupedSection, 'Erase all data');
    expect(
      find.descendant(of: erase, matching: find.byType(GroupedRow)),
      findsOneWidget,
    );
    for (final row in find.byType(GroupedRow).evaluate()) {
      expect(
        (row.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
        lessThanOrEqualTo(tester.getTopLeft(erase).dy),
      );
    }
  });

  testWidgets('a build without accounts offers none', (tester) async {
    await pump(
      tester,
      profile(
        account(isGuest: true, signedIn: false, accountsAvailable: false),
      ),
    );
    expect(find.text('Stored only on this device'), findsOneWidget);
    expect(find.text('Create an account'), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Erase all data'), findsOneWidget);
  });

  testWidgets('a member finds sign-out and deletion one level away', (
    tester,
  ) async {
    await pump(tester, profile(account(lastBackup: DateTime.now())));
    expect(find.text('janet@example.com'), findsOneWidget);
    expect(valueOf(tester, 'Backup and data'), 'Backed up');
    expect(valueOf(tester, 'Community privacy'), 'Alias');
    for (final action in ['Sign out', 'Delete account', 'Erase all data']) {
      expect(find.text(action), findsNothing);
    }

    expect(valueOf(tester, 'Account'), 'Signed in');
    await tester.ensureVisible(find.text('Account'));
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountPage), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('a problem with the backup comes before the preferences', (
    tester,
  ) async {
    for (final (snapshot, title, value) in [
      (account(refused: 2), 'Backup incomplete', 'Incomplete'),
      (account(signedIn: false), "You're signed out", 'Signed out'),
      (
        account(isGuest: true, saveFailed: true),
        "Changes can't be saved",
        'Not saved',
      ),
    ]) {
      await pump(tester, profile(snapshot));
      expect(
        tester.getTopLeft(find.text(title)).dy,
        lessThan(tester.getTopLeft(find.text('Focus and goals')).dy),
      );
      expect(valueOf(tester, 'Backup and data'), value);
      await tester.tap(find.text('View options'));
      await tester.pumpAndSettle();
      expect(find.byType(BackupPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('every row opens a page that exists', (tester) async {
    for (final (snapshot, rows) in [
      (
        account(),
        [
          'Your focus',
          'Medication reminders',
          'Appearance',
          'Motion Coach',
          'Community privacy',
          'Backup and data',
          'Health summary',
          'Help and about',
          'Account',
        ],
      ),
      (account(isGuest: true), ['Erase all data', 'Create an account']),
    ]) {
      for (final row in rows) {
        await pump(tester, profile(snapshot));
        await tester.ensureVisible(find.text(row));
        await tester.tap(find.text(row));
        await tester.pumpAndSettle();
        expect(find.byType(ProfileScreen), findsNothing, reason: row);
        expect(tester.takeException(), isNull, reason: row);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('a new person is asked for their name', (tester) async {
    singleton.name = 'ParkiWell Member';
    await pump(tester, profile());
    expect(find.text('ParkiWell Member'), findsNothing);
    await tester.tap(find.text('Add your name'));
    await tester.pumpAndSettle();
    // The keyboard is open for the name at once.
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('a changed focus shows at once, with every tab it changed', (
    tester,
  ) async {
    await pump(tester, profile());
    expect(find.text('Not chosen yet'), findsOneWidget);
    await tester.tap(find.text('Your focus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speech'));
    await tester.pumpAndSettle();
    expect(CareFocusStore.shared.first, CareFocus.speech);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Speech'), findsOneWidget);
    expect(
      find.text(
        'Your focus is now speech. Home and Practice have changed to match.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('goals change from the profile', (tester) async {
    await pump(tester, profile());
    await tester.tap(find.text('Weekly goals'));
    await tester.pumpAndSettle();
    expect(find.text('Save goals'), findsOneWidget);
  });

  testWidgets('reminders that were turned on elsewhere show here', (
    tester,
  ) async {
    // The tab bar pauses the tabs that are out of sight.
    final isShown = ValueNotifier(false);
    addTearDown(isShown.dispose);
    await pump(
      tester,
      ValueListenableBuilder(
        valueListenable: isShown,
        builder: (context, shown, child) =>
            TickerMode(enabled: shown, child: child!),
        child: profile(),
      ),
    );
    final reminders = MedicationReminderService();
    await reminders.setRemindersEnabled(true);
    addTearDown(() => reminders.setRemindersEnabled(false));
    expect(valueOf(tester, 'Medication reminders'), 'Off');

    isShown.value = true;
    await tester.pump();
    await settle(tester);
    expect(valueOf(tester, 'Medication reminders'), 'On');

    // The rest is known after the reminders were set on this device.
    addTearDown(() => reminders.status.value = null);
    const reminder = (
      names: ['Levodopa'],
      weekday: null,
      time: TimeOfDay(hour: 8, minute: 0),
    );
    for (final (status, value) in const [
      (ReminderStatus(planned: 1, notSet: [reminder]), 'Some missing'),
      (ReminderStatus(planned: 1, isBlocked: true), 'Notifications off'),
      (ReminderStatus(planned: 1), 'On'),
    ]) {
      reminders.status.value = status;
      await settle(tester);
      expect(valueOf(tester, 'Medication reminders'), value);
    }
  });

  testWidgets('meets tap target and contrast guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    for (final snapshot in [account(isGuest: true), account(refused: 1)]) {
      await pump(tester, profile(snapshot));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await tester.pumpWidget(const SizedBox());
    }
    handle.dispose();
  });

  testWidgets('fits a small phone with double-size text', (tester) async {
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
    expect(find.text('Contact email'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'Jan');
    await tester.tap(find.text('Save changes'));
    // The save waits for the encrypted cache, which needs real time.
    for (
      var i = 0;
      i < 20 && find.text('Save changes').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(singleton.name, 'Jan');
    expect(find.text('Edit profile'), findsNothing);
  });

  testWidgets('a guest can remove an address that is still stored', (
    tester,
  ) async {
    singleton.email = 'jan@example.com';
    await pump(tester, sheetHost());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Contact email'), findsOneWidget);
    expect(find.textContaining('you sign in with'), findsNothing);

    await tester.enterText(
      find.widgetWithText(TextField, 'jan@example.com'),
      '',
    );
    await tapAndSettle(tester, find.text('Save changes'));
    await waitUntil(tester, () => singleton.email == '[Email]');
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsNothing);
  });

  testWidgets('a member keeps their edits when saving fails', (tester) async {
    await tester.runAsync(singleton.initialize);
    expect(singleton.isGuest, isFalse);
    singleton.name = 'Janet Rivera';
    singleton.email = 'janet@example.com';

    await pump(tester, sheetHost());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final email = find.byType(TextField).last;
    await tester.enterText(email, 'janet');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('name@example.com'), findsOneWidget);

    // No backend answers in a test, so the save itself fails.
    await tester.enterText(email, 'jan@example.com');
    await tester.enterText(find.byType(TextField).first, 'Jan');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save your changes"), findsOneWidget);
    expect(find.text('Jan'), findsOneWidget);
    expect(singleton.name, 'Janet Rivera');
    expect(singleton.email, 'janet@example.com');
  });
}
