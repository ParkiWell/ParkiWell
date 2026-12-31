import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_document.dart'
    show withdrawHealthConsentLabel;
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/settings/account_page.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/settings/appearance_page.dart';
import 'package:parkiwell/settings/backup_page.dart';
import 'package:parkiwell/settings/coaching_page.dart';
import 'package:parkiwell/settings/community_privacy_page.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/settings/help_page.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/settings/restore_page.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/record_rows.dart' show MedicationRow;
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/soft_breaks.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/utils/words.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/modern_button.dart';

import 'account_snapshot_fixture.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final singleton = Singleton();
  final messenger = binding.defaultBinaryMessenger;

  final acceptance = LegalAcceptance.shared;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await acceptance.acceptTerms();
    await acceptance.consentToHealthData();
    singleton.name = 'Janet Rivera';
    singleton.log = [
      ['08:00, 1 March 2026', 'Tremor', 'Mild'],
    ];
    singleton.schedule = [
      ['Levodopa', '100 mg', 'Everyday'],
    ];
    singleton.recoverySessions.clear();
    singleton.accountDeletionWasPartial = false;
    // Without a handler these calls reach the engine and never answer.
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => 'America/New_York',
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (_) async => null,
    );
  });

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(402, 1400),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  group('dates in words', () {
    final now = DateTime(2026, 12, 28, 9);

    test('use a 12-hour clock', () {
      expect(
        clockText(DateTime(2026, 1, 1, 0, 5), is24Hour: false),
        '12:05\u00A0AM',
      );
      expect(
        clockText(DateTime(2026, 1, 1, 12), is24Hour: false),
        '12:00\u00A0PM',
      );
      expect(
        clockText(DateTime(2026, 1, 1, 14, 40), is24Hour: false),
        '2:40\u00A0PM',
      );
      expect(clockText(DateTime(2026, 1, 1, 14, 40), is24Hour: true), '14:40');
      expect(clockText(DateTime(2026, 1, 1, 8, 5), is24Hour: true), '08:05');
    });

    test('name nearby days and give the year of an older one', () {
      expect(relativeDay(DateTime(2026, 12, 28, 23), now), 'today');
      expect(relativeDay(DateTime(2026, 12, 27, 23), now), 'yesterday');
      expect(relativeDay(DateTime(2026, 12, 29, 1), now), 'tomorrow');
      expect(relativeDay(DateTime(2026, 3, 4), now), 'on March 4');
      expect(relativeDay(DateTime(2025, 3, 4), now), 'on March 4, 2025');
    });
  });

  group('the backup status', () {
    final now = DateTime(2026, 12, 28, 18);
    final last = DateTime(2026, 12, 28, 14, 40);
    BackupStatus status(AccountSnapshot snapshot) =>
        describeBackup(snapshot, now, is24Hour: false);

    test('tells a guest where their records are', () {
      final guest = status(account(isGuest: true));
      expect(guest.title, 'Stored only on this device');
      expect(guest.detail, "ParkiWell doesn't receive your health records.");
      final alone = status(account(isGuest: true, accountsAvailable: false));
      expect(alone.detail, isNot(contains('account')));
    });

    test('gives the time only of a backup that happened', () {
      final done = status(account(lastBackup: last));
      expect(done.title, 'Records backed up');
      expect(done.detail, 'Your last backup was today at 2:40\u00A0PM.');
      expect(status(account()).title, 'Not backed up yet');
    });

    test('says when this device last read the account', () {
      final checkedAt = DateTime(2026, 12, 28, 9, 40);
      final done = status(account(lastBackup: last, checkedAt: checkedAt));
      expect(done.checked, 'Last checked today at 9:40\u00A0AM.');
      // One time is enough for records that are in both places.
      expect(done.detail, isNot(contains('2:40')));
      expect(done.detail, contains('on this device and in your account'));
      expect(
        status(account(waiting: 1, checkedAt: checkedAt)).checked,
        isNotNull,
      );
      for (final snapshot in [
        account(signedIn: false, checkedAt: checkedAt),
        account(isGuest: true, signedIn: false, checkedAt: checkedAt),
        account(deletion: DeletionState.gone, checkedAt: checkedAt),
      ]) {
        expect(status(snapshot).checked, isNull);
      }
    });

    test('tells an account without consent that nothing new is sent', () {
      final off = status(
        account(storageAllowed: false, waiting: 2, lastBackup: last),
      );
      expect(off.state, BackupState.attention);
      expect(off.short, 'Off');
      expect(off.title, 'Online backup is off');
      expect(off.detail, contains('saved only on this device'));
    });

    test('never claims a backup while changes are missing from it', () {
      for (final snapshot in [
        account(lastBackup: last, waiting: 2),
        account(lastBackup: last, refused: 1),
        account(lastBackup: last, signedIn: false),
        account(lastBackup: last, online: false, waiting: 1),
      ]) {
        expect(status(snapshot).state, isNot(BackupState.upToDate));
        expect(status(snapshot).title, isNot('Records backed up'));
      }
    });

    test('counts the changes that are missing, one or many', () {
      final one = status(account(lastBackup: last, waiting: 1));
      expect(one.title, '1 change not backed up yet');
      expect(one.detail, startsWith("It's saved on this device."));
      final many = status(account(lastBackup: last, waiting: 149));
      expect(many.title, '149 changes not backed up yet');
      expect(many.detail, startsWith("They're saved on this device."));

      final refused = status(account(refused: 1));
      expect(refused.title, 'Backup incomplete');
      expect(
        refused.detail,
        startsWith(
          "1 change hasn't been backed up. It's still saved on this device.",
        ),
      );
      // Waiting changes are not in the account either.
      expect(
        status(account(refused: 100, waiting: 49)).detail,
        startsWith("149 changes haven't been backed up."),
      );
    });

    test('says what to do when offline, signed out, or failed', () {
      expect(
        status(account(online: false, waiting: 2)).detail,
        allOf(
          startsWith("2 changes haven't been backed up."),
          contains("They're still saved on this device."),
          endsWith("back them up when you're online again."),
        ),
      );
      expect(
        status(account(online: false)).detail,
        'Connect to the internet to back up your records.',
      );
      expect(
        status(account(signedIn: false, waiting: 1)).detail,
        endsWith('Sign in again to back it up.'),
      );
      for (final waiting in [0, 1, 3]) {
        final failed = describeBackup(
          account(lastBackup: last, waiting: waiting),
          now,
          is24Hour: false,
          lastAttemptFailed: true,
        );
        expect(failed.title, "Couldn't back up your records");
        expect(failed.detail, contains('on this device'));
        expect(failed.detail, endsWith('Try again in a few minutes.'));
      }
    });

    test('never says that records are stored when a save failed', () {
      for (final snapshot in [
        account(saveFailed: true, isGuest: true),
        account(saveFailed: true, waiting: 2),
        account(saveFailed: true, lastBackup: last),
      ]) {
        expect(status(snapshot).state, BackupState.attention);
        expect(status(snapshot).title, "Changes can't be saved");
        expect(status(snapshot).detail, isNot(contains('still saved')));
      }
    });

    test('names the results that no backup has', () {
      final current = status(
        account(lastBackup: last, resultsNotBackedUp: true),
      );
      expect(current.title, contains('except Motion Coach results'));
      expect(current.detail, contains('saved only on this device'));
    });

    test('claims no backup while a deletion is not confirmed', () {
      final open = status(
        account(lastBackup: last, deletion: DeletionState.unconfirmed),
      );
      expect(open.state, BackupState.attention);
      expect(open.title, 'Account deletion not confirmed');
      final failed = status(
        account(lastBackup: last, deletion: DeletionState.failed),
      );
      expect(failed.title, "Your account wasn't deleted");
    });

    test('says so when earlier records cannot be opened', () {
      for (final snapshot in [
        account(unopened: true, lastBackup: last),
        account(unopened: true, isGuest: true),
      ]) {
        expect(status(snapshot).state, BackupState.attention);
        expect(status(snapshot).title, "Some records can't be opened");
      }
    });

    test('names the results that the account does not take', () {
      final current = status(account(lastBackup: last, resultsKeptHere: 1));
      expect(current.title, contains('except some Motion Coach results'));
      expect(current.detail, contains('1 result from before you signed in is'));
    });

    test('puts refused changes ahead of being offline', () {
      expect(status(account(online: false, refused: 3)).short, 'Incomplete');
    });

    test('lets a long address and alias wrap at natural places', () {
      expect(
        withSoftBreaks('a.b@example.com'),
        'a\u200B.b\u200B@example\u200B.com',
      );
      expect(withSoftBreaks('Member-123456'), 'Member-\u200B123456');
      expect(withSoftBreaks('Janet Rivera'), 'Janet Rivera');
    });

    test('joins what a restore replaces into one phrase', () {
      expect(joinWords([]), '');
      expect(joinWords(['1 medication']), '1 medication');
      expect(joinWords(['a', 'b']), 'a and b');
      expect(joinWords(['a', 'b', 'c']), 'a, b, and c');
    });
  });

  group('the pages', () {
    for (final (name, page) in <(String, Widget)>[
      ('account', AccountPage(readAccount: () => account(signedIn: false))),
      ('appearance', const AppearancePage()),
      ('reminders', const RemindersPage()),
      ('backup', BackupPage(readAccount: () => account(refused: 2))),
      ('restore', const RestorePage()),
      ('erase', const ErasePage(isGuest: false)),
      ('coaching', const CoachingPage()),
      ('help', const HelpPage()),
      ('community privacy', const CommunityPrivacyPage()),
    ]) {
      testWidgets('$name fits a small phone with double-size text', (
        tester,
      ) async {
        await pump(tester, page, size: const Size(320, 640), textScale: 2);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('appearance applies a choice at once', (tester) async {
    addTearDown(singleton.useSystemTheme);
    await pump(tester, const AppearancePage());
    bool chosen(String label) => tester
        .widgetList<Semantics>(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == label,
          ),
        )
        .any((w) => w.properties.selected == true);
    expect(chosen('Same as device'), isTrue);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(singleton.hasExplicitTheme, isTrue);
    expect(singleton.colorMode, 1);
    expect(chosen('Dark'), isTrue);
    expect(chosen('Same as device'), isFalse);

    await tester.tap(find.text('Same as device'));
    await tester.pumpAndSettle();
    expect(singleton.hasExplicitTheme, isFalse);
  });

  group('Motion Coach consent', () {
    testWidgets('can be withdrawn', (tester) async {
      await acceptance.give(LegalConsent.motionCoach);
      await pump(tester, const CoachingPage());
      await tester.ensureVisible(find.text('Withdraw Motion Coach consent'));
      await tester.pump();
      await tester.tap(find.text('Withdraw Motion Coach consent'));
      await tester.pumpAndSettle();
      expect(acceptance.has(LegalConsent.motionCoach), isFalse);
      expect(find.text('Withdraw Motion Coach consent'), findsNothing);
      expect(find.textContaining('Consent withdrawn'), findsOneWidget);
    });

    test('ends with sign-out', () async {
      await acceptance.give(LegalConsent.motionCoach);
      await acceptance.give(LegalConsent.aiSummary);
      await singleton.signOut();
      expect(acceptance.toRecord(), isEmpty);
    });
  });

  group('the backup page', () {
    Finder main(String text) => find.widgetWithText(ModernButton, text);
    bool isFilled(WidgetTester tester, String text) =>
        !tester.widget<ModernButton>(main(text)).isOutlined;

    testWidgets('offers a guest the file first and an account second', (
      tester,
    ) async {
      await pump(tester, BackupPage(readAccount: () => account(isGuest: true)));
      expect(isFilled(tester, 'Export a backup file'), isTrue);
      expect(isFilled(tester, 'Create an account'), isFalse);
      expect(
        tester.getTopLeft(main('Create an account')).dy,
        greaterThan(tester.getBottomLeft(main('Export a backup file')).dy),
      );
      expect(
        find.textContaining("ParkiWell doesn't receive your health records."),
        findsOneWidget,
      );
      // A guest learns before the move that records do not move.
      expect(find.text('If this device is lost or reset'), findsOneWidget);
      expect(
        find.text(
          "Your records won't transfer automatically. Before you switch, "
          'export a backup file or create an account.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the way to keep them first at large text', (
      tester,
    ) async {
      await pump(
        tester,
        BackupPage(readAccount: () => account(isGuest: true)),
        size: const Size(375, 667),
        textScale: 3.12,
      );
      expect(
        tester
            .getTopLeft(
              find.textContaining("doesn't receive", skipOffstage: false),
            )
            .dy,
        greaterThan(tester.getBottomLeft(main('Create an account')).dy),
      );
    });

    testWidgets('leads with the file where there are no accounts', (
      tester,
    ) async {
      await pump(
        tester,
        BackupPage(
          readAccount: () => account(isGuest: true, accountsAvailable: false),
        ),
      );
      expect(find.text('Create an account'), findsNothing);
      expect(isFilled(tester, 'Export a backup file'), isTrue);
      expect(find.textContaining('or create an account'), findsNothing);
    });

    testWidgets('leads with the file while nothing can be saved', (
      tester,
    ) async {
      for (final isGuest in [true, false]) {
        await pump(
          tester,
          BackupPage(
            readAccount: () => account(isGuest: isGuest, saveFailed: true),
          ),
        );
        expect(isFilled(tester, 'Export a backup file'), isTrue);
        expect(find.text('Export a backup file'), findsOneWidget);
        expect(find.byType(ModernButton), findsOneWidget);
      }
    });

    for (final (state, snapshot, action) in [
      ('changes wait', account(waiting: 2), 'Back up now'),
      ('changes were refused', account(refused: 2), 'Try again'),
      ('the session ended', account(signedIn: false), 'Sign in again'),
      (
        'the consent is missing',
        account(storageAllowed: false),
        'Turn on online backup',
      ),
      (
        'the account is gone',
        account(deletion: DeletionState.gone),
        'Continue without an account',
      ),
    ]) {
      testWidgets('has one main action when $state', (tester) async {
        await pump(tester, BackupPage(readAccount: () => snapshot));
        expect(find.byType(ModernButton), findsOneWidget);
        expect(isFilled(tester, action), isTrue);
        // The file is always here too.
        expect(find.text('Export a backup file'), findsOneWidget);
        expect(find.text('Restore from a backup file'), findsOneWidget);
      });
    }

    testWidgets('asks for the consent before it sends anything', (
      tester,
    ) async {
      await acceptance.clear();
      await pump(
        tester,
        BackupPage(
          readAccount: () =>
              account(storageAllowed: acceptance.allowsAccountStorage),
        ),
      );
      await tester.tap(find.text('Turn on online backup'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Agree and continue'));
      await tester.tap(find.text('Agree and continue'));
      await tester.pumpAndSettle();
      expect(acceptance.hasHealthConsent, isFalse);

      for (final box in ['I consent to', 'I am 18 or older']) {
        await tester.ensureVisible(find.textContaining(box));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining(box));
        await tester.pump();
      }
      await tester.ensureVisible(find.text('Agree and continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Agree and continue'));
      await tester.pumpAndSettle();
      expect(acceptance.allowsAccountStorage, isTrue);
      expect(find.text('Turn on online backup'), findsNothing);
    });
  });

  testWidgets('backup says to everybody who can read the records', (
    tester,
  ) async {
    for (final snapshot in [
      account(),
      account(isGuest: true, signedIn: false),
      account(signedIn: false),
      account(saveFailed: true),
      account(deletion: DeletionState.gone, mayLeaveAccount: true),
    ]) {
      for (final (size, textScale) in const [
        (Size(402, 1400), 1.0),
        (Size(320, 568), 3.12),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          BackupPage(readAccount: () => snapshot),
          size: size,
          textScale: textScale,
        );
        expect(
          find.text(
            'They can open ParkiWell and see your records.',
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  group('continuing without an account', () {
    const action = 'Continue without an account';

    testWidgets('is offered when nobody can sign in, and explained', (
      tester,
    ) async {
      await pump(
        tester,
        BackupPage(
          readAccount: () => account(signedIn: false, mayLeaveAccount: true),
        ),
      );
      expect(find.text('Sign in again'), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          "If your account still exists, this won't delete it.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('is the answer to an account that is gone', (tester) async {
      await pump(
        tester,
        BackupPage(
          readAccount: () =>
              account(deletion: DeletionState.gone, mayLeaveAccount: true),
        ),
      );
      expect(find.text('Your account is no longer available'), findsOneWidget);
      expect(find.text(action), findsOneWidget);
      expect(find.text('Back up now'), findsNothing);
      expect(find.text(withdrawHealthConsentLabel), findsNothing);
    });

    testWidgets('is not offered while the account works', (tester) async {
      await pump(tester, const BackupPage(readAccount: account));
      expect(find.text(action), findsNothing);
    });
  });

  group('the account page', () {
    testWidgets('keeps the two ways to end the account apart', (tester) async {
      await pump(tester, const AccountPage(readAccount: account));
      expect(find.text('Signed in'), findsOneWidget);
      expect(find.text('janet@example.com'), findsOneWidget);
      expect(find.text('Sign in again'), findsNothing);
      // Signing out opens a question, and deleting opens a page.
      expect(
        tester.getTopLeft(find.text('Delete account')).dy -
            tester
                .getBottomLeft(find.textContaining('Removes your records'))
                .dy,
        greaterThan(AppSpace.section),
      );
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(find.byType(ErasePage), findsOneWidget);
      expect(find.text('Type DELETE to confirm'), findsOneWidget);
    });

    testWidgets('helps someone whose session ended', (tester) async {
      await pump(
        tester,
        AccountPage(readAccount: () => account(signedIn: false)),
      );
      expect(find.text('Signed out'), findsOneWidget);
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppTopBar, 'Sign in'), findsOneWidget);
    });

    testWidgets('offers no second deletion of an account that is gone', (
      tester,
    ) async {
      await pump(
        tester,
        AccountPage(
          readAccount: () =>
              account(signedIn: false, deletion: DeletionState.gone),
        ),
      );
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Sign in again'), findsNothing);
      await tester.tap(find.text('Continue without an account'));
      await tester.pumpAndSettle();
      expect(find.text('Continue without an account?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Erase all data'));
      await tester.pumpAndSettle();
      expect(find.text('Type DELETE to confirm'), findsOneWidget);
      expect(find.textContaining('online'), findsNothing);
      expect(find.text('Sign-in details and community posts'), findsNothing);
    });

    testWidgets('closes once the records go on without the account', (
      tester,
    ) async {
      var isGuest = false;
      await pump(tester, const Scaffold(body: Text('Profile page')));
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .push(
              MaterialPageRoute<void>(
                builder: (_) => AccountPage(
                  readAccount: () => account(
                    isGuest: isGuest,
                    deletion: DeletionState.gone,
                    mayLeaveAccount: true,
                  ),
                ),
              ),
            ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No account'), findsOneWidget);

      isGuest = true;
      singleton.notifyListenersSafe();
      await tester.pumpAndSettle();
      expect(find.byType(AccountPage), findsNothing);
      expect(find.text('Profile page'), findsOneWidget);
    });
  });

  group('sign out', () {
    testWidgets('offers no backup to someone who has not agreed', (
      tester,
    ) async {
      await acceptance.clear();
      await pump(tester, AccountPage(readAccount: () => account(waiting: 2)));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Back up first'), findsNothing);
      expect(
        find.textContaining('To keep them, export a backup file first.'),
        findsOneWidget,
      );
    });

    testWidgets('does not promise records of a deleted account', (
      tester,
    ) async {
      await pump(
        tester,
        AccountPage(
          readAccount: () => account(deletion: DeletionState.unconfirmed),
        ),
      );
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your account may already be deleted.'),
        findsOneWidget,
      );
      expect(find.textContaining('when you sign back in'), findsNothing);
    });

    for (final (description, snapshot, text, keep, destroy) in [
      (
        'names records that cannot be opened',
        account(unopened: true, waiting: 1),
        'Signing out permanently deletes them.',
        'Stay signed in',
        'Sign out and delete records',
      ),
      (
        'names the way to keep the records of a deleted account',
        account(deletion: DeletionState.gone, waiting: 2),
        'this device has the only copy of your records',
        'Continue without an account',
        'Sign out and delete records',
      ),
      (
        'names the way to keep records whose account may be deleted',
        account(deletion: DeletionState.unconfirmed),
        'signing out permanently deletes the only copy of your records',
        'Export a backup file',
        'Sign out and delete records',
      ),
      (
        'names results that are only here',
        account(resultsKeptHere: 3),
        '3 Motion Coach results from before you signed in',
        'Export a backup file',
        'Sign out and delete results',
      ),
    ]) {
      testWidgets(description, (tester) async {
        await pump(tester, AccountPage(readAccount: () => snapshot));
        await tester.ensureVisible(find.text('Sign out'));
        await tester.pump();
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();
        expect(find.textContaining(text), findsOneWidget);
        expect(find.text('Back up first'), findsNothing);
        // The first answer keeps the records, and the last one names the loss.
        expect(find.widgetWithText(FilledButton, keep), findsOneWidget);
        expect(find.widgetWithText(TextButton, destroy), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Sign out'), findsNothing);
        expect(
          find.textContaining('Signing out removes all records'),
          description.contains('account') ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('names the changes it would destroy', (tester) async {
      final symptoms = CustomSymptomStore.shared;
      await tester.runAsync(() => symptoms.add('Hand cramps'));
      addTearDown(symptoms.clear);
      await pump(
        tester,
        AccountPage(readAccount: () => account(waiting: 2, refused: 1)),
      );
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      // These are in no account, so the dialog must not promise them back.
      expect(find.text("3 changes that aren't backed up"), findsOneWidget);
      expect(find.text('All records on this device'), findsNothing);
      expect(
        find.text("Custom symptoms you haven't used in an entry"),
        findsOneWidget,
      );
      for (final setting in [
        'Weekly goals',
        'Home screen order',
        'Profile photo',
      ]) {
        expect(find.text(setting), findsOneWidget);
      }
      expect(
        find.text(
          'A backup file can restore your weekly goals and custom symptoms.',
        ),
        findsOneWidget,
      );
      expect(find.text("3 changes haven't been backed up"), findsOneWidget);
      expect(find.textContaining('permanently lost'), findsOneWidget);
      expect(find.text('Back up first'), findsOneWidget);
      expect(find.text('Sign out without backing up'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(singleton.log, isNotEmpty);
    });

    testWidgets('names every record when the account is gone, on a small phone '
        'too', (tester) async {
      final symptoms = CustomSymptomStore.shared;
      await tester.runAsync(() => symptoms.add('Hand cramps'));
      addTearDown(symptoms.clear);
      for (final textScale in [1.0, 3.12]) {
        await tester.pumpWidget(const SizedBox());
        await pump(
          tester,
          AccountPage(
            readAccount: () =>
                account(deletion: DeletionState.gone, waiting: 2),
          ),
          size: const Size(320, 568),
          textScale: textScale,
        );
        await tester.ensureVisible(find.text('Sign out'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sign out'));
        await tester.pumpAndSettle();
        for (final text in [
          'All records on this device',
          "Custom symptoms you haven't used in an entry",
          'A backup file can restore your records, weekly goals, and custom '
              'symptoms.',
          'Continue without an account',
          'Sign out and delete records',
        ]) {
          await tester.ensureVisible(find.text(text).last);
          await tester.pumpAndSettle();
          expect(
            find.text(text).last.hitTestable(),
            findsOneWidget,
            reason: '$text at $textScale',
          );
        }
        expect(find.text("2 changes that aren't backed up"), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('says that reminders and drafts go too', (tester) async {
      await pump(tester, const AccountPage(readAccount: account));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Medication reminders'), findsNothing);
      expect(find.textContaining('unfinished community'), findsNothing);
      expect(find.text("You'll permanently lose:"), findsNothing);

      final reminders = MedicationReminderService();
      await reminders.setRemindersEnabled(true);
      await tester.runAsync(
        () => singleton.saveCommunityDraft('post', 'Not finished'),
      );
      addTearDown(() async {
        await reminders.setRemindersEnabled(false);
        await singleton.saveCommunityDraft('post', '');
      });
      await tester.pumpWidget(const SizedBox());
      await pump(tester, const AccountPage(readAccount: account));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(
        find.text('Medication reminders, which will be turned off'),
        findsOneWidget,
      );
      expect(find.text("You'll permanently lose:"), findsOneWidget);
      expect(
        find.textContaining('unfinished community posts and comments'),
        findsOneWidget,
      );
    });

    testWidgets('names a single change, and none when all are backed up', (
      tester,
    ) async {
      await pump(tester, AccountPage(readAccount: () => account(waiting: 1)));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text("1 change hasn't been backed up"), findsOneWidget);
      expect(find.text("1 change that isn't backed up"), findsOneWidget);
      expect(find.textContaining("This change isn't in"), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pump(tester, const AccountPage(readAccount: account));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out?'), findsOneWidget);
      expect(find.text('Sign out without backing up'), findsNothing);
      expect(find.textContaining('permanently lost'), findsNothing);
    });

    testWidgets('warns about results that were never backed up', (
      tester,
    ) async {
      final coaching = MotionCoachPreferences.shared;
      await coaching.load();
      await coaching.setSyncResultsEnabled(false);
      addTearDown(() => coaching.setSyncResultsEnabled(true));
      final history = MotionSessionHistory.shared;
      await history.load();
      await history.mergeFromCloud([
        MotionSessionRecord(
          id: 'a',
          completedAt: DateTime(2026, 12, 1),
          routineId: 'arm-raise',
          routineName: 'Arm raise',
          engineVersion: '1',
          overallScore: 80,
          assessedSteps: 1,
          totalSteps: 1,
          strengths: const [],
          focusAreas: const [],
          steps: const [],
        ),
      ]);
      addTearDown(history.clear);

      await pump(tester, const AccountPage(readAccount: account));
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('because their backup is off'),
        findsOneWidget,
      );
      expect(
        find.text(
          'To keep your Motion Coach results and weekly goals, export a backup '
          'file first.',
        ),
        findsOneWidget,
      );
    });
  });

  group('erasing', () {
    Finder button(String label) => find.widgetWithText(FilledButton, label);

    testWidgets('offers the file first and the deletion after the word', (
      tester,
    ) async {
      for (final (isGuest, action) in [
        (true, 'Erase all data'),
        (false, 'Delete account'),
      ]) {
        await pump(tester, ErasePage(isGuest: isGuest));
        double top(Finder finder) => tester.getTopLeft(finder).dy;
        final file = top(find.text('Export a backup file first'));
        expect(file, greaterThan(top(find.text('This cannot be undone'))));
        expect(file, lessThan(top(find.textContaining('What will be'))));
        expect(
          top(button(action)),
          greaterThan(tester.getBottomLeft(find.byType(TextField)).dy),
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('says that an account from before keeps its records', (
      tester,
    ) async {
      final onlyHere = find.textContaining('has no other copy');
      final inAccount = find.textContaining("online records won't be erased");
      await pump(tester, const ErasePage(isGuest: true));
      expect(onlyHere, findsOneWidget);
      expect(inAccount, findsNothing);
      await tester.pumpWidget(const SizedBox());

      await pump(
        tester,
        ErasePage(isGuest: true, mayHaveAccountRecords: () => true),
      );
      expect(onlyHere, findsNothing);
      expect(inAccount, findsOneWidget);
    });

    testWidgets('keeps its button in reach above the keyboard', (tester) async {
      await pump(
        tester,
        const ErasePage(isGuest: true),
        size: const Size(375, 667),
      );
      await tester.ensureVisible(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 291);
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byType(TextField));
      final erase = tester.getRect(button('Erase all data'));
      expect(field.top, greaterThan(kAppTopBarHeight));
      expect(erase.bottom, lessThanOrEqualTo(667 - 291));
    });

    testWidgets('sends someone without a session to sign in first', (
      tester,
    ) async {
      await pump(tester, ErasePage(isGuest: false, erase: () async => false));
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      await tester.tap(button('Delete account'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sign in again'), findsOneWidget);
    });

    bool enabled(WidgetTester tester, String label) =>
        tester.widget<FilledButton>(button(label)).onPressed != null;

    testWidgets('waits for the typed word and runs once', (tester) async {
      var erasures = 0;
      var restarts = 0;
      final done = Completer<bool>();
      await pump(
        tester,
        ErasePage(
          isGuest: true,
          erase: () {
            erasures += 1;
            return done.future;
          },
          restart: () async => restarts += 1,
        ),
      );
      expect(find.text('Export a backup file first'), findsOneWidget);
      expect(enabled(tester, 'Erase all data'), isFalse);
      await tester.enterText(find.byType(TextField), 'DELET');
      await tester.pump();
      expect(enabled(tester, 'Erase all data'), isFalse);

      await tester.enterText(find.byType(TextField), 'delete');
      await tester.pump();
      final position = tester.getCenter(button('Erase all data'));
      await tester.tapAt(position);
      await tester.tapAt(position);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(erasures, 1);

      // Neither a tap outside nor the back gesture closes the progress.
      await tester.tapAt(const Offset(5, 5));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Erasing your data…'), findsOneWidget);
      expect(restarts, 0);

      done.complete(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(restarts, 1);
      expect(erasures, 1);
    });

    testWidgets('keeps the person on the page when it fails', (tester) async {
      var restarts = 0;
      await pump(
        tester,
        ErasePage(
          isGuest: false,
          erase: () async => false,
          restart: () async => restarts += 1,
        ),
      );
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      await tester.tap(button('Delete account'));
      await tester.pumpAndSettle();

      expect(find.textContaining("wasn't deleted"), findsOneWidget);
      expect(find.text('Deleting your account…'), findsNothing);
      expect(button('Delete account'), findsOneWidget);
      expect(restarts, 0);
    });

    testWidgets('says so when the sign-in details remain', (tester) async {
      var restarts = 0;
      await pump(
        tester,
        ErasePage(
          isGuest: false,
          erase: () async => singleton.accountDeletionWasPartial = true,
          restart: () async => restarts += 1,
        ),
      );
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      await tester.tap(button('Delete account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.textContaining("but your sign-in details weren't"),
        findsOneWidget,
      );
      expect(restarts, 0, reason: 'The message needs time to be read.');
      await tester.pump(const Duration(seconds: 3));
      expect(restarts, 1);
    });
  });

  group('reminders', () {
    testWidgets('stay off and point to device settings when refused', (
      tester,
    ) async {
      await pump(
        tester,
        RemindersPage(
          readPermission: () async => true,
          requestPermission: () async => false,
        ),
      );
      final before = tester.getTopLeft(find.byType(Switch).first);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      expect(find.text('Open device settings').hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.byType(Switch).first), before);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isFalse);
      expect(await MedicationReminderService().remindersEnabled(), isFalse);
    });

    testWidgets('have their switch above the explanation at large text', (
      tester,
    ) async {
      await pump(
        tester,
        RemindersPage(readPermission: () async => true),
        size: const Size(375, 667),
        textScale: 3.12,
      );
      final toggle = tester.getRect(find.byType(Switch).first);
      expect(toggle.bottom, lessThan(667));
      expect(
        tester.getTopLeft(find.textContaining('get a notification')).dy,
        greaterThanOrEqualTo(toggle.bottom),
      );
    });

    testWidgets('count only medications that get the default time', (
      tester,
    ) async {
      await MedicationReminderService().setRemindersEnabled(true);
      final schedule = Singleton().schedule;
      final before = [...schedule];
      addTearDown(
        () => schedule
          ..clear()
          ..addAll(before),
      );
      schedule
        ..clear()
        ..addAll([
          ['Rescue', '', MedicationRow.asNeeded],
          MedicationRow.of(
            name: 'Old',
            details: '',
            days: 'Everyday',
            times: '',
            endsAt: DateTime(2026),
          ),
        ]);
      await pump(tester, RemindersPage(readPermission: () async => true));
      expect(find.text('For medications without a set time'), findsOneWidget);
      expect(
        find.textContaining('are taken as needed'),
        findsOneWidget,
        reason: 'It says why there is no next reminder.',
      );
    });

    testWidgets('keep every row in place when they are turned on', (
      tester,
    ) async {
      await pump(
        tester,
        RemindersPage(
          readPermission: () async => true,
          requestPermission: () async => true,
        ),
      );
      List<double> tops() => [
        for (final text in [
          'Remind me about my medications',
          'Default reminder time',
          'Next reminder',
          'Hide medication names',
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      final before = tops();
      expect(find.text('None while reminders are off'), findsOneWidget);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.text('None while reminders are off'), findsNothing);
      // The next reminder is the last row, because its text gets longer.
      expect(tops().take(3), before.take(3));
    });

    testWidgets('turn on in place and name the next dose', (tester) async {
      await pump(
        tester,
        RemindersPage(
          readPermission: () async => true,
          requestPermission: () async => true,
        ),
      );
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
      expect(find.textContaining('Levodopa\nTo'), findsOneWidget);
      expect(
        find.text('Used for 1 medication without a set time'),
        findsOneWidget,
      );
      expect(find.text('9:00\u00A0AM'), findsOneWidget);
      expect(await MedicationReminderService().remindersEnabled(), isTrue);
    });
  });
}
