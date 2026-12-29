import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/settings.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/settings/appearance_page.dart';
import 'package:parkiwell/settings/backup_file.dart';
import 'package:parkiwell/settings/backup_page.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/settings/friendly_dates.dart';
import 'package:parkiwell/settings/reminders_page.dart';
import 'package:parkiwell/settings/restore_page.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountSnapshot account({
  bool isGuest = false,
  bool accountsAvailable = true,
  bool signedIn = true,
  bool online = true,
  bool syncing = false,
  DateTime? lastBackup,
  int waiting = 0,
  int refused = 0,
}) => (
  isGuest: isGuest,
  accountsAvailable: accountsAvailable,
  signedIn: signedIn,
  name: 'Janet Rivera',
  email: isGuest ? null : 'janet@example.com',
  online: online,
  syncing: syncing,
  lastBackup: lastBackup,
  waiting: waiting,
  refused: refused,
  olderHistoryHidden: false,
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final singleton = Singleton();
  final messenger = binding.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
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
      expect(clockTime(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
      expect(clockTime(DateTime(2026, 1, 1, 12)), '12:00 PM');
      expect(clockTime(DateTime(2026, 1, 1, 14, 40)), '2:40 PM');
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
        describeBackup(snapshot, now);

    test('tells a guest where their records are', () {
      expect(status(account(isGuest: true)).title, 'Saved on this phone');
    });

    test('gives the time only of a backup that happened', () {
      expect(
        status(account(lastBackup: last)).title,
        'Backed up today at 2:40 PM',
      );
      expect(status(account()).title, 'Not backed up yet');
    });

    test('never claims a backup while changes are missing from it', () {
      for (final snapshot in [
        account(lastBackup: last, waiting: 2),
        account(lastBackup: last, refused: 1),
        account(lastBackup: last, signedIn: false),
        account(lastBackup: last, online: false, waiting: 1),
      ]) {
        expect(status(snapshot).state, isNot(BackupState.upToDate));
        expect(status(snapshot).title, isNot(startsWith('Backed up')));
      }
      expect(
        status(account(lastBackup: last, waiting: 1)).title,
        '1 change waiting to back up',
      );
    });

    test('puts refused changes ahead of being offline', () {
      expect(
        status(account(online: false, refused: 3)).title,
        '3 changes could not be backed up',
      );
    });
  });

  group('the settings list', () {
    testWidgets('offers a guest an account and no account actions', (
      tester,
    ) async {
      await pump(
        tester,
        SettingsScreen(readAccount: () => account(isGuest: true)),
      );
      expect(find.text('Saved on this phone'), findsOneWidget);
      expect(find.text('Create an account'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Erase everything on this phone'), findsOneWidget);
      expect(find.text('Sign out'), findsNothing);
      expect(find.text('Delete account'), findsNothing);
      expect(find.text('Community privacy'), findsNothing);
    });

    testWidgets('offers no account in a build without accounts', (
      tester,
    ) async {
      await pump(
        tester,
        SettingsScreen(
          readAccount: () => account(isGuest: true, accountsAvailable: false),
        ),
      );
      expect(find.text('Create an account'), findsNothing);
      expect(find.text('Sign in'), findsNothing);
    });

    testWidgets('shows a member their backup and account actions', (
      tester,
    ) async {
      await pump(
        tester,
        SettingsScreen(readAccount: () => account(lastBackup: DateTime.now())),
      );
      expect(find.text('janet@example.com'), findsOneWidget);
      expect(find.textContaining('Backed up today at'), findsOneWidget);
      expect(find.text('Up to date'), findsOneWidget);
      expect(find.text('Community privacy'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Delete account'), findsOneWidget);
      expect(find.text('Create an account'), findsNothing);
    });

    testWidgets('meets tap target and contrast guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        SettingsScreen(readAccount: () => account(isGuest: true)),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });

    for (final (name, page) in <(String, Widget)>[
      ('settings', SettingsScreen(readAccount: () => account(refused: 2))),
      ('appearance', const AppearancePage()),
      ('reminders', const RemindersPage()),
      ('backup', BackupPage(readAccount: () => account(refused: 2))),
      ('restore', const RestorePage()),
      ('erase', const ErasePage(isGuest: false)),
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
    expect(find.text('Matches your phone'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(singleton.hasExplicitTheme, isTrue);
    expect(singleton.colorMode, 1);
    expect(find.text('Always dark'), findsOneWidget);

    await tester.tap(find.text('Automatic'));
    await tester.pumpAndSettle();
    expect(singleton.hasExplicitTheme, isFalse);
  });

  group('sign out', () {
    testWidgets('names the changes it would destroy', (tester) async {
      await pump(
        tester,
        SettingsScreen(readAccount: () => account(waiting: 2, refused: 1)),
      );
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      expect(find.text('3 changes are not backed up'), findsOneWidget);
      expect(find.text('Back up first'), findsOneWidget);
      expect(find.text('Sign out anyway'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(singleton.log, isNotEmpty);
    });
  });

  group('erasing', () {
    Finder button(String label) => find.widgetWithText(FilledButton, label);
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
      expect(find.text('Save a copy first'), findsOneWidget);
      expect(enabled(tester, 'Erase everything'), isFalse);
      await tester.enterText(find.byType(TextField), 'DELET');
      await tester.pump();
      expect(enabled(tester, 'Erase everything'), isFalse);

      await tester.enterText(find.byType(TextField), 'delete');
      await tester.pump();
      final position = tester.getCenter(button('Erase everything'));
      await tester.tapAt(position);
      await tester.tapAt(position);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(erasures, 1);

      // Neither a tap outside nor the back gesture closes the progress.
      await tester.tapAt(const Offset(5, 5));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Erasing your records'), findsOneWidget);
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
      await tester.tap(button('Delete my account'));
      await tester.pumpAndSettle();

      expect(find.textContaining('was not deleted'), findsOneWidget);
      expect(find.text('Deleting your account'), findsNothing);
      expect(button('Delete my account'), findsOneWidget);
      expect(restarts, 0);
    });

    testWidgets('says so when the sign-in record remains', (tester) async {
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
      await tester.tap(button('Delete my account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.textContaining('sign-in record shortly'), findsOneWidget);
      expect(restarts, 0, reason: 'The message needs time to be read.');
      await tester.pump(const Duration(seconds: 3));
      expect(restarts, 1);
    });
  });

  group('restoring', () {
    void setClipboard(String? text) => messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData' && text != null
          ? <String, Object?>{'text': text}
          : null,
    );
    tearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    test('reads the summary of a real copy and refuses other text', () async {
      final summary = BackupSummary.tryParse(
        await singleton.exportBackupJson(),
      )!;
      expect(summary.symptoms, 1);
      expect(summary.medications, 1);
      expect(summary.sessions, 0);
      expect(summary.savedAt, isNotNull);

      for (final text in ['', 'hello', '[]', '{"snapshot": 1}', '{"snap']) {
        expect(BackupSummary.tryParse(text), isNull, reason: text);
      }
    });

    testWidgets('explains a wrong paste and changes nothing', (tester) async {
      setClipboard('a shopping list');
      await pump(tester, const RestorePage());
      await tester.tap(find.text('Paste the copy'));
      await tester.pumpAndSettle();
      expect(find.textContaining('not a complete'), findsOneWidget);
      expect(find.text('Restore these records'), findsNothing);
      expect(singleton.log, hasLength(1));
    });

    testWidgets('shows what a copy replaces before it does', (tester) async {
      setClipboard(
        '{"exported_at": "2026-03-04T20:30:00", "snapshot": '
        '{"logs": [1, 2, 3], "schedules": [1]}}',
      );
      await pump(tester, const RestorePage());
      await tester.tap(find.text('Paste the copy'));
      await tester.pumpAndSettle();
      expect(find.text('3 symptom entries'), findsOneWidget);
      expect(find.text('This replaces what is here now'), findsOneWidget);
      expect(find.text('Restore these records'), findsOneWidget);
      expect(singleton.log, hasLength(1), reason: 'Nothing is restored yet.');
    });
  });

  group('reminders', () {
    testWidgets('stay off and point to phone settings when refused', (
      tester,
    ) async {
      await pump(
        tester,
        RemindersPage(
          readPermission: () async => true,
          requestPermission: () async => false,
        ),
      );
      await tester.tap(find.text('Medication reminders'));
      await tester.pumpAndSettle();

      expect(find.text('Open phone settings'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      expect(await MedicationReminderService().remindersEnabled(), isFalse);
    });

    testWidgets('turn on in place and name the next dose', (tester) async {
      await pump(
        tester,
        RemindersPage(
          readPermission: () async => true,
          requestPermission: () async => true,
        ),
      );
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('Your next reminder is for Levodopa.'), findsOneWidget);
      expect(find.text('9:00 AM'), findsOneWidget);
      expect(await MedicationReminderService().remindersEnabled(), isTrue);
    });

    testWidgets('say how many the phone cannot hold', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        MedicationReminderService.enabledKey: true,
      });
      // Nine a day is 63 a week, three over the limit of 60.
      singleton.schedule = [
        for (var i = 0; i < 9; i++) ['Medication $i', '1 mg', 'Everyday'],
      ];
      await pump(tester, RemindersPage(readPermission: () async => true));
      expect(find.text('3 reminders a week cannot be set'), findsOneWidget);
    });
  });
}
