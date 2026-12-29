import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/auth_failure.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_fixture.dart';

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
      describeBackup(readAccountSnapshot(), DateTime.now());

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
      expect(prefs.getStringList(marker), [adaId, 'keep', 'asked']);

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
      await prefs.setString('userID', 'an-earlier-id');
      await singleton.setUID('an-earlier-id');
      server.rows.clear();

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

    test('brings back rows that a half deletion removed', () async {
      expect(await signIn(), isTrue);
      await saveLogs(3);
      server
        ..hasDeletionFunction = false
        ..failingAfterDeletion.add('schedules');
      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(server.rows['logs'], isNull);
      server.failing.clear();
      expect(await singleton.loadUser(), isTrue);
      expect(singleton.log, hasLength(3));
      expect(server.rows['logs'], hasLength(3));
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

  group('Motion Coach results', () {
    Future<void> make(String id) async {
      final result = _result(id);
      await history.add(result);
      await singleton.queueMotionSessionSync(
        record: result,
        evaluation: const {},
      );
      await settle();
    }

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
    expect(prefs.getStringList(marker), [adaId, 'erase', 'gone']);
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

MotionSessionRecord _result(String id) => MotionSessionRecord(
  id: id,
  completedAt: DateTime.now(),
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

class _NoClearStore extends _PassingStore {
  _NoClearStore(super.inner);

  @override
  Future<bool> clear() async => throw StateError('locked');

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async =>
      throw StateError('locked');
}
