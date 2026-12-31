import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_save.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/auth_failure.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_fixture.dart';
import 'stores.dart';

/// Which account the records on this device belong to, and what happens to
/// them when it is deleted, when its session ends, and when someone else signs
/// in. Run with the backend settings, as account_load_test.dart describes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('account ownership', () {}, skip: 'Needs the backend settings.');
    return;
  }

  const marker = 'parkiwell_account_deletion_v1';
  final server = AccountServer();
  final history = MotionSessionHistory.shared;
  final symptoms = CustomSymptomStore.shared;
  late final Singleton singleton;
  late final SharedPreferences prefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await connectTo(server);
    singleton = Singleton();
    await singleton.initialize();
    prefs = await SharedPreferences.getInstance();
  });

  Future<bool> signIn([String person = 'ada']) async {
    await LegalAcceptance.shared.acceptTerms();
    await LegalAcceptance.shared.consentToHealthData();
    await singleton.signInWithEmailPassword(
      email: '$person@example.com',
      password: 'long enough',
    );
    return singleton.createOrSyncAuthenticatedUser(
      displayName: person,
      userEmail: '$person@example.com',
    );
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 80));

  Future<void> dropSession() async {
    await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    expect(singleton.hasFullAccount, isFalse);
  }

  Future<void> saveLogs(int count) async {
    for (var i = 0; i < count; i++) {
      await singleton.saveLog('09:0$i, 1 July 2026', 'Tremor', 'Mild');
    }
    await settle();
    await singleton.syncPendingMutations();
  }

  BackupStatus status() =>
      describeBackup(readAccountSnapshot(), DateTime.now(), is24Hour: false);

  setUp(() async {
    server.reset();
    await singleton.signOut();
    server.requests.clear();
  });

  group('a deletion whose answer is lost', () {
    test('ends as a guest who has every record', () async {
      expect(await signIn(), isTrue);
      await saveLogs(5);
      server.losesDeletionAnswer = true;

      expect(await singleton.stopOnlineStorage(), isTrue);
      expect(singleton.isGuest, isTrue);
      expect(singleton.log, hasLength(5));
      expect(prefs.containsKey(marker), isFalse);

      // The new account of the same person gets all of them.
      expect(await signIn(), isTrue);
      await singleton.syncPendingMutations();
      expect(singleton.log, hasLength(5));
      expect(server.rows['logs'], hasLength(5));
    });

    test('changes nothing until the account can be checked', () async {
      expect(await signIn(), isTrue);
      await saveLogs(5);
      server
        ..losesDeletionAnswer = true
        ..failingAfterDeletion.add('users');

      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(singleton.isAccountDeletionUnconfirmed, isTrue);
      expect(status().title, 'Account deletion not confirmed');
      expect(prefs.getStringList(marker)!.take(3), [adaId, 'keep', 'asked']);

      server.requests.clear();
      await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
      await settle();
      expect(await singleton.loadUser(), isFalse);
      expect(singleton.log, hasLength(6));
      expect(
        server.requests.where((r) => r.method == 'POST'),
        isEmpty,
        reason: 'A new row would look like an account that still exists.',
      );

      server.failing.clear();
      expect(await singleton.loadUser(), isTrue);
      expect(singleton.isGuest, isTrue);
      expect(singleton.log, hasLength(6));
      expect(singleton.pendingMutationCount, 6);

      expect(await signIn('ben'), isTrue);
      expect(singleton.log, hasLength(6));
      expect(server.rows['logs'], hasLength(6));
    });

    test('is over when the same address has a new account', () async {
      expect(await signIn(), isTrue);
      await saveLogs(3);
      // The account was deleted on another device.
      server.rows.clear();
      server
        ..hasProfile = false
        ..adaAccount = '00000000-0000-0000-0000-000000000003';

      expect(await signIn(), isTrue);
      await singleton.syncPendingMutations();
      expect(singleton.log, hasLength(3));
      expect(server.rows['logs'], hasLength(3));
    });

    test('says that nothing was deleted when that is so', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      server.failing.add('delete_account');

      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(singleton.isAccountDeletionUnconfirmed, isFalse);
      expect(singleton.accountCopyFailed, isFalse);
      expect(prefs.containsKey(marker), isFalse);
      expect(singleton.hasFullAccount, isTrue);
      await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
      await settle();
      expect(server.rows['logs'], hasLength(3));
    });

    test('erases this device when the person asked for that', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      server.losesDeletionAnswer = true;
      expect(await singleton.deleteAccount(), isTrue);
      expect(singleton.log, isEmpty);
      expect(singleton.hasProfile, isFalse);
      expect(prefs.getKeys().where((key) => key.contains('cache')), isEmpty);
      expect(prefs.containsKey(marker), isFalse);
    });

    test('is not taken for a deletion without a session', () async {
      expect(await signIn(), isTrue);
      await saveLogs(1);
      await dropSession();
      expect(await singleton.deleteAccount(), isFalse);
      expect(prefs.containsKey(marker), isFalse);
      expect(singleton.log, hasLength(1));
    });

    test('without the function removes the profile and all rows in one '
        'step', () async {
      expect(await signIn(), isTrue);
      await saveLogs(3);
      server
        ..hasDeletionFunction = false
        ..onRequest = (request) {
          if (request.method == 'DELETE') throw http.ClientException('Refused');
        };
      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(server.rows['logs'], hasLength(3), reason: 'Nothing was deleted.');

      server
        ..onRequest = null
        ..requests.clear();
      expect(await singleton.stopOnlineStorage(), isTrue);
      expect(singleton.accountDeletionWasPartial, isTrue);
      // Another device that loads the account between two requests would
      // otherwise find it empty.
      expect(
        server.requests
            .where((r) => r.method == 'DELETE')
            .map((r) => r.url.path),
        ['/rest/v1/users'],
      );
      expect(server.rows, isEmpty);
      expect(singleton.log, hasLength(3));
    });
  });

  group('another account', () {
    test('changes nothing on this device and receives nothing', () async {
      expect(await signIn(), isTrue);
      await saveLogs(1);
      await dropSession();
      await singleton.saveLog('10:00, 2 July 2026', 'Private', 'Severe');
      await symptoms.add('Hand cramps');
      await history.add(_result('ada-1'));
      server.rows.clear();
      server.requests.clear();

      expect(await signIn('ben'), isFalse);
      await singleton.loadUser();
      await singleton.syncPendingMutations();
      await settle();

      expect(singleton.signInFailure, AuthFailure.otherAccount);
      expect(singleton.hasFullAccount, isFalse);
      expect(server.rows, isEmpty);
      expect(
        server.requests.where((r) => r.url.path.startsWith('/rest/')),
        isEmpty,
      );
      expect(await singleton.getUID(), adaId);
      expect(singleton.log, hasLength(2));
      expect(singleton.name, 'Ada');
      expect(singleton.pendingMutationCount, 1);
      expect(history.entries.single.id, 'ada-1');
      expect(symptoms.names, ['Hand cramps']);

      // The owner can still sign in, and gets everything there.
      expect(await signIn(), isTrue);
      expect(singleton.signInFailure, isNull);
      await singleton.syncPendingMutations();
      expect(server.rows['motion_sessions']!.single['id'], 'ada-1');
    });

    test('receives nothing while its sign-in is not complete', () async {
      expect(await signIn(), isTrue);
      await dropSession();
      await singleton.saveLog('10:00, 2 July 2026', 'Private', 'Severe');
      server.rows.clear();
      await singleton.signInWithEmailPassword(
        email: 'ben@example.com',
        password: 'long enough',
      );
      await singleton.syncPendingMutations();
      await singleton.loadUser();
      expect(server.rows, isEmpty);
      expect(singleton.log, hasLength(1));
      expect(await singleton.getUID(), adaId);
    });
  });

  test('a guest whose records cannot be queued stays a guest', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    // A record from before guests had a queue.
    singleton.log.add(['09:00, 1 July 2026', 'Tremor', 'Mild']);
    singleton.logIDs.add('early');
    final platform = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _NoQueueStore(platform);
    expect(await signIn(), isFalse);
    // The account screen ends the session after this. A load can come first.
    await singleton.loadUser();
    expect(singleton.logIDs, ['early']);
    SharedPreferencesStorePlatform.instance = platform;
    await dropSession();
    expect(singleton.isGuest, isTrue);

    expect(await signIn(), isTrue);
    await singleton.syncPendingMutations();
    expect(singleton.logIDs, ['early']);
    expect(server.rows['logs']!.single['id'], 'early');
  });

  group('the sign-in address', () {
    test('and not the one in the profile opens the records', () async {
      expect(await signIn(), isTrue);
      await saveLogs(1);
      // A carer looks after the profile.
      expect(await singleton.updateUser(userEmail: 'ben@example.com'), isTrue);
      await dropSession();
      await singleton.saveLog('10:00, 2 July 2026', 'Private', 'Severe');
      server.rows.clear();

      expect(await signIn('ben'), isFalse);
      expect(singleton.signInFailure, AuthFailure.otherAccount);
      expect(server.rows, isEmpty);
      expect(singleton.log, hasLength(2));
      expect(await signIn(), isTrue);
    });

    test('is unknown on a device from before it was stored', () async {
      expect(await signIn(), isTrue);
      await singleton.setUID('an-earlier-id');
      await dropSession();
      expect(await signIn(), isFalse);
      expect(singleton.signInFailure, AuthFailure.otherAccount);
    });

    test('is not stored as text', () async {
      expect(await signIn(), isTrue);
      expect(
        prefs.getString('parkiwell_sign_in_mark_v1'),
        allOf(isNotNull, isNot(contains('ada'))),
      );
      await singleton.signOut();
      expect(prefs.getString('parkiwell_sign_in_mark_v1'), isNull);
    });
  });

  group('a link for a new password of another account', () {
    Future<void> openRecoveryLink(String account) async {
      server.user = account;
      await Supabase.instance.client.auth.verifyOTP(
        type: OtpType.recovery,
        tokenHash: 'token',
      );
      await settle();
    }

    test('leaves no session that this app uses', () async {
      expect(await signIn(), isTrue);
      await saveLogs(1);
      server.requests.clear();
      await openRecoveryLink(benId);

      expect(singleton.hasFullAccount, isFalse);
      expect(singleton.isPasswordRecoveryPending, isTrue);
      expect(await singleton.deleteAccount(), isFalse);
      expect(await singleton.stopOnlineStorage(), isFalse);
      await singleton.saveLog('10:00, 2 July 2026', 'Private', 'Severe');
      await singleton.loadUser();
      expect(server.deletions, 0);
      expect(
        server.requests.where((r) => r.url.path.startsWith('/rest/')),
        isEmpty,
      );

      expect(await singleton.updatePassword('a new password'), isTrue);
      await singleton.endPasswordRecovery();
      expect(Supabase.instance.client.auth.currentSession, isNull);
      expect(singleton.log, hasLength(2));
      expect(singleton.isGuest, isFalse);
    });

    test('and one of the member brings the session back', () async {
      expect(await signIn(), isTrue);
      await dropSession();
      await openRecoveryLink(adaId);
      expect(await singleton.updatePassword('a new password'), isTrue);
      await singleton.endPasswordRecovery();
      expect(singleton.hasFullAccount, isTrue);
    });
  });

  test('a deletion always carries the token of its own account', () async {
    expect(await signIn(), isTrue);
    server.onRequest = (request) {
      if (request.url.path != '/functions/v1/delete_account') return;
      final token = request.headers['Authorization']!.split('.')[1];
      final claims =
          jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token))))
              as Map;
      expect(claims['sub'], adaId);
    };
    expect(await singleton.stopOnlineStorage(), isTrue);
    expect(server.deletions, 1);
  });

  group('an account that is deleted', () {
    void deleteElsewhere() {
      server.rows.clear();
      server.hasProfile = false;
    }

    test('while its rows are read replaces nothing', () async {
      expect(await signIn(), isTrue);
      await saveLogs(3);
      server.onRequest = (request) {
        if (request.url.path == '/rest/v1/logs') deleteElsewhere();
      };
      expect(await singleton.loadUser(), isFalse);
      expect(singleton.log, hasLength(3));
      expect(singleton.isAccountGone, isTrue);
    });

    test('late, after a lost answer, is still noticed', () async {
      expect(await signIn(), isTrue);
      await saveLogs(3);
      server.onRequest = (request) {
        // The server still works on it when the connection breaks.
        if (request.url.path.endsWith('delete_account')) {
          throw const FormatException('Connection closed');
        }
      };
      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(singleton.isAccountDeletionUnconfirmed, isTrue);
      server.onRequest = null;
      expect(await singleton.loadUser(), isFalse);
      expect(singleton.isAccountDeletionUnconfirmed, isTrue);

      deleteElsewhere();
      expect(await singleton.stopOnlineStorage(), isTrue);
      expect(singleton.isGuest, isTrue);
      expect(singleton.log, hasLength(3));
    });

    test('elsewhere leaves a way to go on', () async {
      expect(await signIn(), isTrue);
      await saveLogs(3);
      expect(singleton.mayContinueAsGuest, isFalse);
      expect(await singleton.continueWithoutAccount(), isFalse);
      deleteElsewhere();
      await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
      expect(await singleton.syncNow(includeCommunity: false), isFalse);
      expect(server.hasProfile, isFalse, reason: 'No new row was made.');
      expect(status().title, 'Your account is no longer available');

      expect(await singleton.continueWithoutAccount(), isTrue);
      expect(singleton.isGuest, isTrue);
      expect(singleton.log, hasLength(4));
      expect(singleton.pendingMutationCount, 4);
      expect(await signIn('ben'), isTrue);
      expect(server.rows['logs'], hasLength(4));
    });

    test(
      'elsewhere can be erased from this device without a session',
      () async {
        for (final hasSession in [true, false]) {
          server.hasProfile = true;
          expect(await signIn(), isTrue);
          await saveLogs(2);
          deleteElsewhere();
          expect(await singleton.loadUser(), isFalse);
          expect(singleton.isAccountGone, isTrue);
          if (!hasSession) await CloudBackendService().endSessionOnDevice();

          final deletions = server.deletions;
          expect(await singleton.deleteAccount(), isTrue);
          expect(singleton.log, isEmpty);
          expect(singleton.isAccountGone, isFalse);
          expect(
            server.deletions,
            deletions,
            reason: 'Nothing is left online.',
          );
        }
      },
    );

    testWidgets('elsewhere and made again there keeps its records when this '
        'device is erased', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(402, 3000);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        expect(await signIn(), isTrue);
        await saveLogs(2);
        deleteElsewhere();
        expect(await singleton.loadUser(), isFalse);
        expect(singleton.isAccountGone, isTrue);
      });
      await tester.pumpWidget(
        MaterialApp(home: ErasePage(isGuest: true, restart: () async {})),
      );
      final inAccount = find.textContaining("online records won't be erased");
      expect(inAccount, findsOneWidget);

      await tester.runAsync(() async {
        server.hasProfile = true;
        await singleton.loadUser();
        expect(singleton.isAccountGone, isFalse);
      });
      expect(server.rows['logs'], hasLength(2));
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      expect(inAccount, findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Erase all data'));
        await settle();
      });
      await tester.pumpAndSettle();

      expect(server.deletions, 0);
      expect(server.rows['logs'], hasLength(2));
      expect(singleton.log, isEmpty);
      expect(singleton.hasProfile, isFalse);
      expect(singleton.hasFullAccount, isFalse);
    });

    test('elsewhere is not forgotten by a load that fails', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      deleteElsewhere();
      expect(await singleton.loadUser(), isFalse);
      expect(status().title, 'Your account is no longer available');

      server.failing.add('users');
      await singleton.loadUser();
      await singleton.previewRestore(
        parseBackup(await singleton.exportBackupJson()),
      );
      expect(status().title, 'Your account is no longer available');
      expect(prefs.getString('parkiwell_account_gone_v1'), adaId);
      await singleton.signOut();
      expect(prefs.containsKey('parkiwell_account_gone_v1'), isFalse);
    });

    test('elsewhere and made again there gets the records here', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      deleteElsewhere();
      expect(await singleton.loadUser(), isFalse);
      server.hasProfile = true;
      await singleton.loadUser();
      expect(singleton.isAccountGone, isFalse);
      expect(singleton.log, hasLength(2));
      expect(server.rows['logs'], hasLength(2));
    });

    test('elsewhere is not made again by a change of the profile', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      deleteElsewhere();
      expect(await singleton.updateUser(userName: 'Ada B'), isFalse);
      expect(server.hasProfile, isFalse);
      expect(status().title, 'Your account is no longer available');
      await singleton.loadUser();
      expect(singleton.log, hasLength(2));
    });

    test('with an ended session leaves a way to go on', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      server
        ..losesDeletionAnswer = true
        ..failingAfterDeletion.add('users');
      expect(await singleton.deleteAccount(), isFalse);
      await dropSession();
      expect(readAccountSnapshot().mayLeaveAccount, isTrue);
      expect(status().detail, contains('continue without an account'));
      expect(await singleton.continueWithoutAccount(), isTrue);
      expect(singleton.log, hasLength(2));
      expect(prefs.containsKey(marker), isFalse);
    });

    test('row by row keeps the records at the next sign-in', () async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      deleteElsewhere();
      await dropSession();
      expect(await signIn(), isTrue);
      await singleton.syncPendingMutations();
      expect(singleton.log, hasLength(2));
      expect(server.rows['logs'], hasLength(2));
    });
  });

  group('an account that was left', () {
    const at = '2026-07-01T08:00:00.000';

    /// Makes one record of each kind under the account of Ada, and leaves it
    /// while it still exists.
    Future<void> leave() async {
      expect(await signIn(), isTrue);
      await saveLogs(2);
      await singleton.saveSchedule(
        'Levodopa',
        '100 mg',
        'Everyday',
        doseTimes: '08:00',
      );
      await singleton.recordDose(
        singleton.scheduleIDs.single,
        mark: DoseMark.taken,
        now: DateTime.parse(at),
        slot: DateTime.parse(at),
      );
      await singleton.recordPhysicalExerciseSession('QbWyxn8XE-I');
      await history.add(_result('00000000-0000-4000-8000-0000000000aa'));
      await settle();
      await singleton.loadUser();
      expect(server.rows, hasLength(5));
      await dropSession();
      expect(await singleton.continueWithoutAccount(), isTrue);
      await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
    }

    List<Object?> ids() => [
      ...singleton.logIDs,
      ...singleton.scheduleIDs,
      for (final event in singleton.medicationEvents) event['id'],
      for (final session in singleton.recoverySessions) session['id'],
      for (final entry in history.entries) entry.id,
    ];

    /// The rows of Ada stay hers.
    void keepRowsOfAda() {
      for (final row in server.rows.values.expand((rows) => rows)) {
        server.foreignIds.add(row['id']! as String);
      }
      server.rows.clear();
    }

    test('keeps its records, and a new one gets copies with ids of its '
        'own', () async {
      await leave();
      keepRowsOfAda();
      final before = ids();
      final file = parseBackup(await singleton.exportBackupJson());

      expect(await signIn('ben'), isTrue);
      await singleton.syncPendingMutations();
      expect(singleton.deadLetteredMutations, isEmpty);
      expect(singleton.pendingMutationCount, 0);
      expect(server.rows['logs'], hasLength(3));
      expect(server.rows['schedules'], hasLength(1));
      expect(server.rows['recovery_sessions'], hasLength(1));
      expect(ids().toSet().intersection(before.toSet()), isEmpty);
      expect(ids(), hasLength(before.length));

      final medication = singleton.scheduleIDs.single;
      expect(server.rows['schedules']!.single['id'], medication);
      expect(
        server.rows['medication_events']!.single['schedule_id'],
        medication,
      );
      expect(singleton.medicationEvents.single['schedule_id'], medication);
      final result = server.rows['motion_sessions']!.single;
      expect(result['id'], history.entries.single.id);
      expect((result['record']! as Map)['id'], result['id']);
      expect(status().title, 'Records backed up');

      // A second launch and a file from before have nothing to add.
      final stored = ids();
      await singleton.loadUser();
      expect(ids().toSet(), stored.toSet());
      final preview = await singleton.previewRestore(file);
      expect(preview.plan.addedRecords, 0);
    });

    test('gets its records back from another one without a second '
        'copy', () async {
      await leave();
      final before = ids();
      final rows = {
        for (final MapEntry(:key, :value) in server.rows.entries)
          key: [...value],
      };
      keepRowsOfAda();
      expect(await signIn('ben'), isTrue);
      await singleton.syncPendingMutations();
      await singleton.saveLog('11:00, 3 July 2026', 'Pain', 'Mild');
      await settle();
      expect(await singleton.stopOnlineStorage(), isTrue);

      // Her records now have the ids of the second account.
      expect(prefs.getString('parkiwell_left_account_v1'), benId);
      server
        ..foreignIds.clear()
        ..hasProfile = true
        ..rows.addAll(rows);
      expect(await signIn(), isTrue);
      await singleton.syncPendingMutations();
      expect(singleton.deadLetteredMutations, isEmpty);
      expect(ids(), hasLength(before.length + 1));
      expect(ids(), containsAll(before));
      expect(server.rows['logs'], hasLength(4));
      for (final table in [
        'schedules',
        'medication_events',
        'recovery_sessions',
        'motion_sessions',
      ]) {
        expect(server.rows[table], hasLength(1), reason: table);
      }
      // The dose that is recorded still blocks a second record of it.
      final again = await singleton.recordDose(
        singleton.scheduleIDs.single,
        mark: DoseMark.taken,
        now: DateTime.parse(at),
        slot: DateTime.parse(at),
      );
      expect(again.result, DoseResult.alreadyRecorded);
    });

    for (final (name, delete) in [
      (
        'one result',
        () => singleton.deleteMotionSession(history.entries.single.id),
      ),
      ('all results', () => singleton.deleteAllMotionSessions()),
    ]) {
      test('learns that $name was deleted since', () async {
        await leave();
        expect(server.rows['motion_sessions'], hasLength(1));
        await delete();
        expect(await signIn(), isTrue);
        await singleton.syncPendingMutations();
        expect(history.entries, isEmpty);
        expect(server.rows['motion_sessions'], isEmpty);
      });
    }

    test('has the same records after the next sign-in to it', () async {
      await leave();
      final before = ids();
      expect(await signIn(), isTrue);
      await singleton.syncPendingMutations();
      expect(ids().toSet(), before.toSet());
      expect(server.rows['logs'], hasLength(3));
      expect(server.rows['medication_events'], hasLength(1));
    });

    test('sends nothing to a new one before the ids are new', () async {
      await leave();
      server.rows.clear();
      await LegalAcceptance.shared.acceptTerms();
      await LegalAcceptance.shared.consentToHealthData();
      await singleton.signInWithEmailPassword(
        email: 'ben@example.com',
        password: 'long enough',
      );
      await singleton.syncPendingMutations();
      expect(server.rows, isEmpty);
    });

    test('changes no store when one of them cannot be written', () async {
      await leave();
      keepRowsOfAda();
      final before = ids();
      final platform = SharedPreferencesStorePlatform.instance;
      final full = _NoQueueStore(platform);
      SharedPreferencesStorePlatform.instance = full;
      expect(await signIn('ben'), isFalse);
      SharedPreferencesStorePlatform.instance = platform;
      expect(ids(), before);
      expect(prefs.getString('parkiwell_left_account_v1'), adaId);
      expect(
        prefs.getKeys().where((key) => key.contains('restore_undo')),
        isEmpty,
      );

      // Trying again moves all of them.
      expect(await signIn('ben'), isTrue);
      await singleton.syncPendingMutations();
      expect(server.rows['logs'], hasLength(3));
      expect(server.rows['medication_events'], hasLength(1));
      expect(singleton.deadLetteredMutations, isEmpty);
    });
  });

  group('an answer that comes after signing out', () {
    test('to a change of the profile is not used', () async {
      expect(await signIn(), isTrue);
      server.hold('users');
      final save = singleton.updateUser(
        userName: 'Ada Lovelace',
        age: 71,
        userEmail: 'ada.private@example.com',
      );
      await settle();
      expect(server.isHolding, isTrue);
      await singleton.signOut();
      server.release();
      expect(await save, isFalse);
      expect(singleton.hasProfile, isFalse);
      expect(singleton.age, 0);
      expect(prefs.containsKey('parkiwell_local_cache_v1'), isFalse);
    });

    test('with the community feed is not used', () async {
      server.rows['community_posts'] = [
        {'id': 'post', 'user_id': adaId, 'content': 'Hello'},
      ];
      expect(await signIn(), isTrue);
      server.hold('community_posts');
      final load = singleton.loadCommunityPosts();
      await settle();
      expect(server.isHolding, isTrue);
      await singleton.signOut();
      server.release();
      await load;
      expect(singleton.communityPosts, isEmpty);
      expect(singleton.postNum, 0);
    });
  });

  test('an answer from before the profile row existed is ignored', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    await singleton.saveLog('09:00, 1 July 2026', 'Tremor', 'Mild');
    server.hasProfile = false;
    await LegalAcceptance.shared.acceptTerms();
    await LegalAcceptance.shared.consentToHealthData();
    await singleton.signInWithEmailPassword(
      email: 'ada@example.com',
      password: 'long enough',
    );
    server.hold('users');
    final sync = singleton.syncPendingMutations();
    await settle();
    expect(server.isHolding, isTrue);
    expect(
      await singleton.createOrSyncAuthenticatedUser(
        displayName: 'Ada',
        userEmail: 'ada@example.com',
      ),
      isTrue,
    );
    server.release();
    await sync;
    expect(singleton.isAccountGone, isFalse);
    await singleton.saveLog('10:00, 1 July 2026', 'Tremor', 'Mild');
    await settle();
    expect(singleton.pendingMutationCount, 0);
  });

  test('a record deleted elsewhere does not stay after an edit '
      'here', () async {
    expect(await signIn(), isTrue);
    await singleton.saveSchedule(
      'Levodopa',
      '100 mg',
      'Everyday',
      doseTimes: '08:00',
    );
    await settle();
    await singleton.syncPendingMutations();
    final id = singleton.scheduleIDs.single;
    await dropSession();
    await singleton.updateScheduleEntryById(
      id,
      'Levodopa',
      '200 mg',
      'Everyday',
      doseTimes: '08:00',
    );
    server.rows['schedules']!.clear();
    server.tombstones.add(id);
    expect(await signIn(), isTrue);
    expect(singleton.schedule, isEmpty);
  });

  group('Motion Coach results', () {
    test('of a guest stay when the account deleted its history', () async {
      await singleton.createLocalOnlyUser(displayName: 'Ada');
      await history.add(_result('guest', DateTime.utc(2026, 6)));
      server.resultsDeletedThrough = DateTime.utc(2026, 7);
      expect(await signIn(), isTrue);
      expect(history.entries.single.id, 'guest');
      await singleton.syncNow(includeCommunity: false);
      expect(history.entries.single.id, 'guest');
      expect(singleton.pendingMutationCount, 0);
      expect(server.rows['motion_sessions'], isNull);
      expect(status().title, contains('except some Motion Coach results'));

      // Another result of the account from that time is still removed.
      await history.add(_result('own', DateTime.utc(2026, 6, 2)));
      await singleton.loadUser();
      expect(history.entries.single.id, 'guest');
    });

    Future<void> make(String id) async {
      final result = _result(id);
      await history.add(result);
      await singleton.queueMotionSessionSync(
        record: result,
        evaluation: const {},
      );
      await settle();
    }

    group('of a session with a pause', () {
      MotionRecordBuilder counted(int repetitions) =>
          ({required String id, required DateTime completedAt}) =>
              countOfExercise(
                seatedArmRaiseExercise,
                repetitions: repetitions,
                endedEarly: true,
                id: id,
                completedAt: completedAt,
              );
      int sent() => MotionSessionRecord.fromJson(
        server.rows['motion_sessions']!.single['record']
            as Map<String, dynamic>,
      ).completedRepetitions;

      test('reach the account at the end, once', () async {
        expect(await signIn(), isTrue);
        final keeper = MotionSessionKeeper(history: history);
        await keeper.keep(counted(2));
        await settle();
        await singleton.syncPendingMutations();
        expect(server.rows['motion_sessions'], isNull);
        final id = history.entries.single.id;
        expect(server.rows['recovery_sessions']!.single['id'], id);

        await keeper.finish(counted(5));
        await settle();
        await singleton.syncPendingMutations();
        expect(singleton.pendingMutationCount, 0);
        expect(server.rows['motion_sessions']!.single['id'], id);
        expect(sent(), 5);
        expect(server.rows['recovery_sessions'], hasLength(1));
        expect(await singleton.loadUser(), isTrue);
        expect(history.entries.single.completedRepetitions, 5);
        expect(singleton.recoverySessions, hasLength(1));
      });

      test('reach it with a load when the end never comes', () async {
        expect(await signIn(), isTrue);
        final keeper = MotionSessionKeeper(history: history);
        await keeper.keep(counted(2));
        await settle();
        expect(await singleton.loadUser(), isTrue);
        await singleton.syncPendingMutations();
        expect(sent(), 2);

        // The end replaces what a load during the pause has sent.
        await keeper.finish(counted(4));
        await settle();
        await singleton.syncPendingMutations();
        expect(sent(), 4);
        expect(await singleton.loadUser(), isTrue);
        expect(history.entries.single.completedRepetitions, 4);
      });

      test('do not come back once it was discarded', () async {
        expect(await signIn(), isTrue);
        final keeper = MotionSessionKeeper(history: history);
        await keeper.keep(counted(2));
        await settle();
        expect(await singleton.loadUser(), isTrue);
        await singleton.syncPendingMutations();
        expect(server.rows['motion_sessions'], hasLength(1));

        await keeper.discard();
        await settle();
        await singleton.syncPendingMutations();
        expect(await singleton.loadUser(), isTrue);
        expect(history.entries, isEmpty);
        expect(singleton.recoverySessions, isEmpty);
        expect(server.rows['motion_sessions'] ?? const [], isEmpty);
        expect(server.rows['recovery_sessions'] ?? const [], isEmpty);
      });
    });

    test('without a session reach the account later', () async {
      expect(await signIn(), isTrue);
      await dropSession();
      await make('m-1');
      expect(readAccountSnapshot().waiting, 1);
      expect(await signIn(), isTrue);
      expect(server.rows['motion_sessions']!.single['id'], 'm-1');
      expect(status().title, 'Records backed up');
    });

    test('that were never queued reach the account with a load', () async {
      expect(await signIn(), isTrue);
      await history.add(_result('m-1'));
      await history.add(_result('m-2'));
      server.deletedResults.add('m-2');
      expect(await singleton.syncNow(includeCommunity: false), isTrue);
      expect(server.rows['motion_sessions']!.single['id'], 'm-1');
      expect(history.entries.single.id, 'm-1');
    });

    test('stay here while their backup is off, and the status says '
        'so', () async {
      expect(await signIn(), isTrue);
      await MotionCoachPreferences.shared.setSyncResultsEnabled(false);
      await make('m-1');
      expect(await singleton.syncNow(includeCommunity: false), isTrue);
      expect(singleton.pendingMutationCount, 0);
      expect(server.rows['motion_sessions'], isNull);
      expect(status().title, contains('except Motion Coach results'));

      await MotionCoachPreferences.shared.setSyncResultsEnabled(true);
      await settle();
      await singleton.loadUser();
      expect(server.rows['motion_sessions'], hasLength(1));
      expect(status().title, 'Records backed up');
    });

    test('that were deleted without a session do not return', () async {
      expect(await signIn(), isTrue);
      await make('m-1');
      await make('m-2');
      await singleton.syncPendingMutations();
      expect(server.rows['motion_sessions'], hasLength(2));
      await dropSession();
      await singleton.deleteMotionSession('m-1');
      expect(history.entries.single.id, 'm-2');
      await singleton.deleteAllMotionSessions();
      expect(history.entries, isEmpty);

      expect(await signIn(), isTrue);
      expect(history.entries, isEmpty);
      expect(server.rows['motion_sessions'] ?? const [], isEmpty);
    });

    test('that a guest deleted do not reach a later account', () async {
      expect(await signIn(), isTrue);
      server.failing.add('apply_health_mutations');
      await make('m-1');
      await make('m-2');
      expect(await singleton.stopOnlineStorage(), isTrue);
      server.failing.clear();
      await singleton.deleteMotionSession('m-1');
      await singleton.deleteAllMotionSessions();
      expect(await signIn('ben'), isTrue);
      await singleton.syncPendingMutations();
      expect(server.rows['motion_sessions'] ?? const [], isEmpty);
      expect(history.entries, isEmpty);
    });
  });

  test('the reminders go before everything else that is stored', () async {
    final platform = SharedPreferencesStorePlatform.instance;
    for (final leave in [singleton.signOut, singleton.deleteAccount]) {
      expect(await signIn(), isTrue);
      await saveLogs(1);
      final removals = <String>[];
      SharedPreferencesStorePlatform.instance = _RecordingStore(
        platform,
        removals,
      );
      await leave();
      SharedPreferencesStorePlatform.instance = platform;
      final reminders = removals.indexWhere(
        (key) => key.contains(MedicationReminderService.enabledKey),
      );
      final records = removals.indexWhere(
        (key) => key == 'everything' || key.contains('parkiwell_local_cache'),
      );
      expect(reminders, isNonNegative);
      expect(reminders, lessThan(records));
      server.reset();
    }
  });

  group('signing out', () {
    test('finishes when one store fails', () async {
      expect(await signIn(), isTrue);
      await saveLogs(1);
      await symptoms.add('Hand cramps');
      final platform = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _NoSymptomsStore(platform);
      await singleton.signOut();
      SharedPreferencesStorePlatform.instance = platform;
      expect(symptoms.known, isEmpty);
      expect(prefs.containsKey('userID'), isFalse);
      expect(prefs.containsKey('parkiwell_local_cache_v1'), isFalse);
    });

    test('forgets the names while they are being stored', () async {
      server.rows['logs'] = [
        {
          'id': 'log-1',
          'data': '{"custom_symptom":"Hand cramps"}',
          'event_time': '09:00, 1 July 2026',
          'symptom': 'Hand cramps: left',
          'severity': 'Mild',
        },
      ];
      expect(await signIn(), isTrue);
      await symptoms.clear();
      server.hold('logs');
      final load = singleton.loadUser();
      while (!server.isHolding) {
        await Future<void>.delayed(Duration.zero);
      }
      final open = Completer<void>();
      var isWaiting = false;
      final platform = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _SlowSymptomsStore(
        platform,
        () async {
          isWaiting = true;
          await open.future;
        },
      );
      server.release();
      while (!isWaiting) {
        await Future<void>.delayed(Duration.zero);
      }
      final out = singleton.signOut();
      await settle();
      open.complete();
      await out;
      await load;
      SharedPreferencesStorePlatform.instance = platform;
      expect(symptoms.known, isEmpty);
      await prefs.reload();
      expect(prefs.containsKey(CustomSymptomStore.storageKey), isFalse);
    });
  });

  test('a deletion is reported as done when its cleanup fails', () async {
    expect(await signIn(), isTrue);
    await saveLogs(1);
    final platform = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _NoClearStore(platform);
    expect(await singleton.deleteAccount(), isTrue);
    SharedPreferencesStorePlatform.instance = platform;
    expect(singleton.log, isEmpty);
    // The next launch erases the rest.
    expect(prefs.getStringList(marker)!.take(3), [adaId, 'erase', 'gone']);
  });

  test('a guest who restores the file of an account keeps it in a new '
      'one', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    final file = parseBackup(
      jsonEncode({
        'backup_version': 2,
        'exported_at': '2026-12-01T10:00:00.000Z',
        'account_id': 'an-other-account',
        'history_complete': true,
        'custom_symptoms': <Object?>[],
        'custom_symptoms_removed': <Object?>[],
        'motion_sessions': [_result('m-foreign').toLocalJson()],
        'record_counts': {
          'symptoms': 1,
          'medications': 0,
          'doses': 0,
          'practice': 0,
          'motion': 1,
        },
        'snapshot': {
          'version': 1,
          'profile': <String, Object?>{},
          'recovery_progress': {'sessions': <Object?>[]},
          'schedules': <Object?>[],
          'medication_events': <Object?>[],
          'logs': [
            {
              'id': 'log-foreign',
              'time': '09:00, 1 July 2026',
              'symptom': 'Tremor',
              'severity': 'Mild',
            },
          ],
        },
      }),
    );
    Future<bool> restoreChanges() async {
      final preview = await singleton.previewRestore(file);
      await singleton.restoreBackup(preview);
      return preview.plan.changesAnything;
    }

    expect(await restoreChanges(), isTrue);
    expect(await restoreChanges(), isFalse);

    server.foreignIds.addAll(['log-foreign', 'm-foreign']);
    expect(await signIn(), isTrue);
    for (var pass = 0; pass < 4; pass++) {
      await settle();
      await singleton.syncPendingMutations();
    }
    expect(singleton.deadLetteredMutations, isEmpty);
    expect(server.rows['logs'], hasLength(1));
    expect(server.rows['motion_sessions'], hasLength(1));
    // The same file adds nothing after the account exists either.
    expect(await restoreChanges(), isFalse);
  });
}

MotionSessionRecord _result(String id, [DateTime? at]) => MotionSessionRecord(
  id: id,
  completedAt: at ?? DateTime.now(),
  routineId: 'routine',
  routineName: 'Routine',
  engineVersion: '1',
  overallScore: 80,
  assessedSteps: 0,
  totalSteps: 0,
  strengths: const [],
  focusAreas: const [],
  steps: const [],
);

/// Passes everything to the platform.
class _PassingStore extends FullStore {
  _PassingStore(super.inner);

  @override
  Future<bool> setValue(String type, String key, Object value) =>
      inner.setValue(type, key, value);
}

class _NoQueueStore extends _PassingStore {
  _NoQueueStore(super.inner);

  @override
  Future<bool> setValue(String type, String key, Object value) async =>
      !key.contains('pending_mutations') &&
      await super.setValue(type, key, value);
}

class _NoSymptomsStore extends _PassingStore {
  _NoSymptomsStore(super.inner);

  @override
  Future<bool> setValue(String type, String key, Object value) async =>
      !key.contains('custom_symptoms') &&
      await super.setValue(type, key, value);

  @override
  Future<bool> remove(String key) async {
    if (key.contains('custom_symptoms')) throw StateError('locked');
    return super.remove(key);
  }
}

class _SlowSymptomsStore extends _PassingStore {
  _SlowSymptomsStore(super.inner, this.wait);

  final Future<void> Function() wait;

  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (key.contains('local_cache')) await wait();
    return super.setValue(type, key, value);
  }
}

class _RecordingStore extends _PassingStore {
  _RecordingStore(super.inner, this.removals);

  final List<String> removals;

  @override
  Future<bool> remove(String key) {
    removals.add(key);
    return super.remove(key);
  }

  @override
  Future<bool> clear() {
    removals.add('everything');
    return super.clear();
  }
}

class _NoClearStore extends _PassingStore {
  _NoClearStore(super.inner);

  @override
  Future<bool> clear() async => throw StateError('locked');

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async =>
      throw StateError('locked');
}
