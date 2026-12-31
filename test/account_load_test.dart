import 'dart:convert';

import 'package:flutter/material.dart' show MaterialApp, Size, SizedBox;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_document.dart'
    show withdrawHealthConsentLabel;
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/settings/backup_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'account_fixture.dart';
import 'stores.dart';

/// What happens to the records on the device when the account is loaded, and
/// when the account is deleted afterwards.
///
/// Run with the backend settings, because a build without them has no accounts:
///   flutter test test/account_load_test.dart
///     --dart-define=BACKEND_PROVIDER=supabase
///     --dart-define=SUPABASE_URL=https://example.supabase.co
///     --dart-define=SUPABASE_ANON_KEY=placeholder
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('account load', () {}, skip: 'Needs the backend settings.');
    return;
  }

  final server = AccountServer();
  late final Singleton singleton;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await connectTo(server);
    singleton = Singleton();
    await singleton.initialize();
  });

  Future<void> signIn() async {
    await LegalAcceptance.shared.acceptTerms();
    await LegalAcceptance.shared.consentToHealthData();
    await singleton.signInWithEmailPassword(
      email: 'ada@example.com',
      password: 'long enough',
    );
    expect(
      await singleton.createOrSyncAuthenticatedUser(
        displayName: 'Ada',
        userEmail: 'ada@example.com',
      ),
      isTrue,
    );
  }

  setUp(() async {
    server.reset();
    await singleton.signOut();
  });

  test('a complete load is copied before the account is deleted', () async {
    server.rows['medication_events'] = [for (var i = 0; i < 40; i++) _dose(i)];
    await signIn();
    server.requests.clear();

    expect(await singleton.stopOnlineStorage(), isTrue);

    expect(server.deletions, 1);
    expect(singleton.accountCopyFailed, isFalse);
    expect(singleton.medicationEvents, hasLength(40));
    expect(singleton.isGuest, isTrue);
  });

  test('a load that fails deletes nothing', () async {
    server.rows['medication_events'] = [for (var i = 0; i < 40; i++) _dose(i)];
    await signIn();
    server.failing.add('medication_events');

    expect(await singleton.stopOnlineStorage(), isFalse);

    expect(server.deletions, 0);
    expect(singleton.accountCopyFailed, isTrue);
    expect(singleton.hasFullAccount, isTrue);
    expect(singleton.medicationEvents, hasLength(40));
  });

  test('a history longer than one response is copied completely', () async {
    server
      ..rowLimit = 400
      ..rows['medication_events'] = [for (var i = 1000; i >= 0; i--) _dose(i)];
    await signIn();
    expect(await singleton.stopOnlineStorage(), isTrue);

    expect(server.deletions, 1);
    expect(singleton.medicationEvents, hasLength(1001));
    expect(
      singleton.medicationEvents.map((event) => event['id']),
      contains('dose-0'),
    );
  });

  test('a server that repeats a page ends in an error', () async {
    server.rows['logs'] = [
      {'id': 'log-1', 'data': '{}', 'symptom': 'Tremor', 'severity': 'Mild'},
    ];
    await signIn();
    server.repeatsPages = true;
    expect(await singleton.stopOnlineStorage(), isFalse);
    expect(server.deletions, 0);
    expect(singleton.log, hasLength(1));
  });

  test('Motion Coach results that cannot be copied stop the '
      'deletion', () async {
    await signIn();
    server.failing.add('get_my_motion_session_deletions');
    expect(await singleton.stopOnlineStorage(), isFalse);
    expect(server.deletions, 0);
    expect(singleton.accountCopyFailed, isTrue);
  });

  // Someone who does not agree to new documents still has the right to leave
  // with their records.
  test('records can be kept without a current consent', () async {
    server.rows['medication_events'] = [_dose(1)];
    server.rows['motion_sessions'] = [
      {'id': 'online', 'record': _result('online').toJson()},
    ];
    await signIn();
    final history = MotionSessionHistory.shared;
    await history.clear();
    await history.add(_result('here'));
    await LegalAcceptance.shared.merge({
      'health_consent_version': '2020-01-01',
      'health_consent_at': DateTime.now()
          .add(const Duration(minutes: 1))
          .toIso8601String(),
    });
    expect(LegalAcceptance.shared.allowsAccountStorage, isFalse);
    server.requests.clear();

    expect(await singleton.stopOnlineStorage(), isTrue);

    expect(server.deletions, 1);
    expect(singleton.medicationEvents, hasLength(1));
    expect(history.entries.map((entry) => entry.id), {'online', 'here'});
    // Nothing went to the account on the way.
    expect(
      server.requests.where((r) => r.body.contains('"motionSession"')),
      isEmpty,
    );
  });

  group('older results that do not fit here', () {
    const limit = MotionSessionHistory.maximumEntries;

    setUp(() {
      server.rows['motion_sessions'] = [
        for (var i = 0; i < limit + 2; i++)
          {
            'id': 'result-$i',
            'record': _result(
              'result-$i',
              at: DateTime.utc(2020).add(Duration(hours: i)),
            ).toJson(),
          },
      ];
    });
    tearDown(MotionSessionHistory.shared.clear);

    test('need an answer before the account is deleted', () async {
      await signIn();

      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(server.deletions, 0);
      expect(singleton.resultsLeftOut, 2);
      expect(singleton.hasFullAccount, isTrue);

      // Anything else that is missing still stops the deletion.
      server.failing.add('medication_events');
      expect(await singleton.stopOnlineStorage(losesOldResults: true), isFalse);
      expect(server.deletions, 0);
      expect(singleton.resultsLeftOut, 0);
      server.failing.clear();

      expect(await singleton.stopOnlineStorage(losesOldResults: true), isTrue);
      expect(server.deletions, 1);
      final history = MotionSessionHistory.shared;
      expect(history.entries, hasLength(limit));
      expect(history.byId('result-1'), isNull);
      expect(history.byId('result-2'), isNotNull);
    });

    test('count the ones of this device too', () async {
      server.rows['motion_sessions']!.removeRange(0, 3);
      await signIn();
      // A result that was never backed up, and is older than all others.
      await MotionSessionHistory.shared.add(
        _result('here', at: DateTime.utc(2019)),
      );
      server.rows['motion_sessions']!.add({
        'id': 'newest',
        'record': _result('newest', at: DateTime.utc(2025)).toJson(),
      });

      expect(await singleton.stopOnlineStorage(), isFalse);
      expect(server.deletions, 0);
      expect(singleton.resultsLeftOut, 1);
    });

    testWidgets('are named in a question of their own', (tester) async {
      await tester.runAsync(signIn);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme(), home: const BackupPage()),
      );

      final question = find.text('Delete older Motion Coach results?');
      Future<void> ask() async {
        await tapAndWait(tester, find.text(withdrawHealthConsentLabel));
        expect(question, findsNothing);
        await tapAndWait(tester, find.text(withdrawHealthConsentLabel).last);
        expect(question, findsOneWidget);
        expect(
          find.textContaining(
            'your latest 1,000 Motion Coach results. The 2 older results will '
            'be permanently deleted.',
          ),
          findsOneWidget,
        );
      }

      await ask();
      await tapAndWait(tester, find.text('Keep account'));
      expect(question, findsNothing);
      expect(server.deletions, 0);
      expect(singleton.hasFullAccount, isTrue);

      await ask();
      await tapAndWait(tester, find.text(withdrawHealthConsentLabel).last);
      expect(server.deletions, 1);
      expect(singleton.isGuest, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    });
  });

  testWidgets('someone who does not agree to new documents can go on without '
      'the account', (tester) async {
    server.rows['medication_events'] = [_dose(1)];
    await tester.runAsync(() async {
      await signIn();
      await LegalAcceptance.shared.clear();
    });
    var isComplete = false;
    // The font of the tests is wide, so the page is long.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(402, 6000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: LegalUpdateScreen(onComplete: () => isComplete = true),
      ),
    );
    await tapAndWait(tester, find.text(withdrawHealthConsentLabel));
    await tapAndWait(tester, find.text(withdrawHealthConsentLabel).last);
    expect(server.deletions, 1);
    expect(singleton.isGuest, isTrue);
    expect(singleton.medicationEvents, hasLength(1));
    // A guest still has to agree to the Terms.
    expect(isComplete, isFalse);
    expect(find.text('Erase all data'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  test('records that this device cannot store stop the deletion', () async {
    server.rows['logs'] = [
      {
        'id': 'log-1',
        'data': '{}',
        'event_time': '09:00, 1 July 2026',
        'symptom': 'Tremor',
        'severity': 'Mild',
      },
    ];
    await signIn();
    final working = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = FullStore(working);
    addTearDown(() => SharedPreferencesStorePlatform.instance = working);

    expect(await singleton.stopOnlineStorage(), isFalse);

    expect(server.deletions, 0);
    expect(singleton.accountCopyFailed, isTrue);
    expect(singleton.localPersistenceFailed, isTrue);
  });

  group('while the account loads', () {
    /// Starts a load whose rows were read before [during] runs.
    Future<bool> loadWith(Future<void> Function() during) async {
      server.hold('recovery_sessions');
      final load = singleton.loadUser();
      while (!server.isHolding) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await during();
      // Lets the queue reach the server and empty before the load goes on.
      await singleton.syncPendingMutations();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      server.release();
      return load;
    }

    final now = DateTime(2026, 12, 23, 12);
    final slot = DateTime(2026, 12, 23, 8);

    setUp(() async {
      server.rows['schedules'] = [
        {
          'id': 'med',
          'title': 'Levodopa',
          'data': jsonEncode({
            'name': 'Levodopa',
            'details': '',
            'days': 'Everyday',
            'times': '08:00',
          }),
          'days': 'Everyday',
        },
      ];
      server.rows['logs'] = [
        {
          'id': 'log-1',
          'data': '{}',
          'event_time': '09:00, 1 July 2026',
          'symptom': 'Tremor',
          'severity': 'Mild',
        },
      ];
      await signIn();
    });

    test('new records of every kind stay and exist once', () async {
      expect(
        await loadWith(() async {
          final dose = await singleton.recordDose(
            'med',
            mark: DoseMark.taken,
            now: now,
            slot: slot,
          );
          expect(dose.result, DoseResult.saved);
          expect(
            await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild'),
            isNotNull,
          );
          expect(
            await singleton.saveSchedule('Amantadine', '', 'Everyday'),
            isNotNull,
          );
          await singleton.recordPhysicalExerciseSession('AZV3_NfcpVs');
        }),
        isTrue,
      );

      expect(singleton.pendingMutationCount, 0);
      expect(singleton.medicationEvents, hasLength(1));
      expect(singleton.log.map((entry) => entry[1]), ['Sleep', 'Tremor']);
      expect(singleton.schedule.map((entry) => entry[0]), [
        'Levodopa',
        'Amantadine',
      ]);
      expect(singleton.recoverySessions, hasLength(1));

      final again = await singleton.recordDose(
        'med',
        mark: DoseMark.skipped,
        now: now,
        slot: slot,
      );
      expect(again.result, DoseResult.alreadyRecorded);
    });

    test('a deleted record does not come back', () async {
      await loadWith(() async => singleton.deleteLogById('log-1'));
      expect(singleton.log, isEmpty);
      expect(singleton.logIDs, isEmpty);
      expect(await singleton.loadUser(), isTrue);
      expect(singleton.log, isEmpty);
    });

    test('a load that fails keeps the new record', () async {
      server.failing.add('motion_sessions');
      expect(
        await loadWith(
          () async => singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild'),
        ),
        isFalse,
      );
      expect(singleton.log, hasLength(2));
    });

    test('a later change on another device wins over the queue', () async {
      await loadWith(() async {
        await singleton.saveLogs({
          'log-1': SymptomRow.of(
            time: '09:00, 1 July 2026',
            symptom: 'Tremor',
            severity: 'Severe',
          ),
        });
      });
      expect(singleton.log.single[2], 'Severe');
      // The row that the load reads has a newer time than the change.
      server.rows['logs']!.single
        ..['severity'] = 'Moderate'
        ..['client_updated_at'] = '2099-01-01T00:00:00Z';
      expect(await singleton.loadUser(), isTrue);
      expect(singleton.log.single[2], 'Moderate');
    });

    test('a second load shares the first one', () async {
      late Future<bool> second;
      server.requests.clear();
      await loadWith(() async {
        second = singleton.loadUser();
      });
      expect(await second, isTrue);
      expect(
        server.requests.where(
          (request) =>
              request.url.path == '/rest/v1/recovery_sessions' &&
              request.url.queryParameters['id'] == null,
        ),
        hasLength(1),
      );
    });

    test('signing out ends the load and leaves nothing behind', () async {
      expect(await loadWith(singleton.signOut), isFalse);
      expect(singleton.log, isEmpty);
      expect(singleton.schedule, isEmpty);
      expect(singleton.lastSyncAt, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('parkiwell_local_cache_v1'), isNull);
    });

    test('a restored record stays', () async {
      final backup = await singleton.exportBackupJson();
      final text = backup
          .replaceAll('log-1', 'log-2')
          .replaceAll('Tremor', 'Stiffness');
      final preview = RestorePreview(
        plan: planRestore(
          parseBackup(text),
          const DeviceRecords(
            records: {
              RecordKind.symptoms: [],
              RecordKind.medications: [],
              RecordKind.doses: [],
              RecordKind.practice: [],
              RecordKind.motion: [],
            },
          ),
        ),
        isComparedWithAccount: true,
      );
      await loadWith(() async {
        expect(await singleton.restoreBackup(preview), isNotNull);
      });
      expect(singleton.logIDs.toSet(), {'log-1', 'log-2'});
      expect(singleton.logIDs, hasLength(2));
    });
  });

  group('a backup file in an account', () {
    const empty = {
      RecordKind.symptoms: <Map<String, dynamic>>[],
      RecordKind.medications: <Map<String, dynamic>>[],
      RecordKind.doses: <Map<String, dynamic>>[],
      RecordKind.practice: <Map<String, dynamic>>[],
      RecordKind.motion: <Map<String, dynamic>>[],
    };
    BackupContents file({
      String? accountId,
      String exportedAt = '2026-12-01',
      String symptom = 'Sleep',
      List<String> customSymptoms = const [],
      List<String> removedCustomSymptoms = const [],
    }) => BackupContents(
      version: 2,
      exportedAt: DateTime.parse(exportedAt),
      accountId: accountId,
      name: 'Grace',
      email: 'grace@example.com',
      age: 80,
      image: null,
      weeklySpeechGoal: null,
      weeklyPhysicalGoal: null,
      isComplete: true,
      records: {
        ...empty,
        RecordKind.symptoms: [
          {
            'id': 'log-a',
            'time': '09:00, 1 July 2026',
            'symptom': symptom,
            'severity': 'Mild',
          },
        ],
        RecordKind.medications: [
          {
            'id': 'med-a',
            'name': 'Amantadine',
            'details': '',
            'days': 'Everyday',
            'times': '',
          },
        ],
        RecordKind.doses: [
          {
            'id': 'dose-a',
            'schedule_id': 'med-a',
            'medication_name': 'Amantadine',
            'scheduled_at': '2026-07-20T12:00:00.000Z',
            'taken_at': null,
            'status': 'skipped',
          },
        ],
      },
      unreadable: {for (final kind in RecordKind.values) kind: 0},
      customSymptoms: customSymptoms,
      removedCustomSymptoms: removedCustomSymptoms,
    );

    for (final isRemoved in [false, true]) {
      test('keeps the name of a custom symptom in the account, removed: '
          '$isRemoved', () async {
        await signIn();
        const names = ['Dizziness', 'Dizzi'];
        await singleton.restoreBackup(
          await singleton.previewRestore(
            file(
              symptom: 'dizziness: on the stairs',
              customSymptoms: isRemoved ? const [] : names,
              removedCustomSymptoms: isRemoved ? names : const [],
            ),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await singleton.syncPendingMutations();
        await singleton.signOut();
        expect(CustomSymptomStore.shared.known, isEmpty);

        await signIn();
        expect(CustomSymptomStore.shared.known, ['Dizziness']);
        expect(splitSymptom(singleton.log.single[1]), (
          symptom: 'Dizziness',
          note: 'on the stairs',
        ));
      });
    }

    test('from another account is accepted by the server', () async {
      await signIn();
      // The server gives each id to one account.
      server.foreignIds.addAll(['log-a', 'med-a', 'dose-a']);
      final preview = await singleton.previewRestore(file(accountId: 'other'));
      expect(preview.plan.isFromOtherAccount, isTrue);
      expect(await singleton.restoreBackup(preview), isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await singleton.syncPendingMutations();

      expect(singleton.pendingMutationCount, 0);
      expect(singleton.deadLetteredMutations, isEmpty);
      expect(server.rows['logs'], hasLength(1));
      expect(
        server.rows['medication_events']!.single['schedule_id'],
        server.rows['schedules']!.single['id'],
      );
      expect(singleton.name, 'Ada');
      expect(singleton.email, 'ada@example.com');

      // After a fresh load, the same file adds nothing.
      final again = await singleton.previewRestore(file(accountId: 'other'));
      expect(again.plan.changesAnything, isFalse);
    });

    test('brings back what was deleted from the account', () async {
      await signIn();
      final contents = file(accountId: adaId);
      await singleton.restoreBackup(await singleton.previewRestore(contents));
      await singleton.deleteLogById('log-a');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await singleton.syncPendingMutations();
      expect(server.rows['logs'], isEmpty);

      await singleton.restoreBackup(await singleton.previewRestore(contents));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await singleton.syncPendingMutations();
      expect(server.rows['logs']!.single['id'], 'log-a');
    });

    test('does not replace a newer version that could not be '
        'compared', () async {
      await signIn();
      server
        ..rows['logs'] = [
          {
            'id': 'log-a',
            'data': '{}',
            'event_time': '09:00, 1 July 2026',
            'symptom': 'Sleep',
            'severity': 'Severe',
            'client_updated_at': '2026-12-05T00:00:00.000Z',
          },
        ]
        ..failing.add('logs');
      final preview = await singleton.previewRestore(file(accountId: adaId));
      expect(preview.isComparedWithAccount, isFalse);
      expect(await singleton.restoreBackup(preview), isNotNull);
      server.failing.clear();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await singleton.syncPendingMutations();
      expect(server.rows['logs']!.single['severity'], 'Severe');
      expect(await singleton.loadUser(), isTrue);
      expect(singleton.log.single[2], 'Severe');
      expect(singleton.schedule.single.first, 'Amantadine');
    });
  });

  test('a failed backup keeps the time of the last one', () async {
    await signIn();
    final last = singleton.lastSyncAt;
    expect(last, isNotNull);
    server.failing.addAll(['logs', 'users']);
    expect(await singleton.syncNow(), isFalse);
    expect(singleton.lastSyncAt, last);
  });

  test('a dose adds to a long history and removes nothing', () async {
    server.rows['medication_events'] = [
      for (var i = 0; i < 3000; i++) _dose(i),
    ];
    server.rows['schedules'] = [
      {'id': 'med', 'title': 'Levodopa', 'data': '{}', 'days': 'Everyday'},
    ];
    await signIn();
    expect(singleton.medicationEvents, hasLength(3000));
    await singleton.recordDose(
      'med',
      mark: DoseMark.taken,
      now: DateTime(2026, 12, 23, 12),
    );
    expect(singleton.medicationEvents, hasLength(3001));
    expect(singleton.historyMayBeTruncated, isFalse);
  });

  test('custom symptoms come back after signing in again', () async {
    await signIn();
    final names = CustomSymptomStore.shared;
    await names.add('Hand cramps');
    await singleton.saveLog(
      '10:00, 2 July 2026',
      'Hand cramps: left hand',
      'Mild',
    );
    // A note with a colon is no custom symptom.
    await singleton.saveLog('11:00, 2 July 2026', 'Lunch: late', 'Mild');
    await singleton.syncPendingMutations();
    await singleton.signOut();
    expect(names.known, isEmpty);

    await signIn();
    expect(names.names, ['Hand cramps']);
    expect(splitSymptom('Hand cramps: left hand').note, 'left hand');
  });

  test('a refused record stays on the device', () async {
    await signIn();
    server.refused.add('log');
    await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
    for (var pass = 0; pass < 3; pass++) {
      // The save starts an upload of its own, and two never overlap.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await singleton.syncPendingMutations();
    }
    expect(singleton.deadLetteredMutations, hasLength(1));
    expect(await singleton.loadUser(), isTrue);
    expect(singleton.log, hasLength(1));

    // A backup that cannot start says so, and leaves the change where it is.
    final device = SharedPreferencesStorePlatform.instance;
    FullStore.install(refused: 'mutations');
    expect(await singleton.backUpNow(), isFalse);
    SharedPreferencesStorePlatform.instance = device;
    expect(singleton.deadLetteredMutations, hasLength(1));

    // Giving the change up is not a backup.
    final last = singleton.lastSyncAt;
    await singleton.discardDeadLetteredMutations();
    expect(singleton.lastSyncAt, last);
  });

  test('a guest who creates an account keeps records from before the '
      'queue', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    singleton.log.add(['08:00, 1 March 2026', 'Tremor', 'Mild']);
    singleton.logIDs.add('early');
    await signIn();
    expect(singleton.logIDs, ['early']);
    expect(server.rows['logs']!.single['id'], 'early');
  });

  test('a load during a save adds no second copy and moves no '
      'change to another record', () async {
    await signIn();
    for (final name in ['A', 'B', 'C']) {
      await singleton.saveLog('09:00, 1 July 2026', name, 'Mild');
      await singleton.saveSchedule(name, '', 'Everyday');
    }
    String idOf(
      List<List<String>> rows,
      List<String> ids,
      int cell,
      String x,
    ) => ids[rows.indexWhere((row) => row[cell] == x)];
    String entry(String x) => idOf(singleton.log, singleton.logIDs, 1, x);
    String medication(String x) =>
        idOf(singleton.schedule, singleton.scheduleIDs, 0, x);
    await singleton.syncPendingMutations();

    server.hold('logs');
    final load = singleton.loadUser();
    while (!server.isHolding) {
      await Future<void>.delayed(Duration.zero);
    }
    final working = SharedPreferencesStorePlatform.instance;
    final slow = SlowQueueStore(working);
    SharedPreferencesStorePlatform.instance = slow;
    addTearDown(() => SharedPreferencesStorePlatform.instance = working);
    final changes = Future.wait([
      singleton.deleteLogById(entry('A')),
      singleton.saveLogs({
        entry('B'): SymptomRow.of(
          time: '09:00, 1 July 2026',
          symptom: 'B2',
          severity: '3',
        ),
      }),
      singleton.saveLog('09:00, 1 July 2026', 'D', 'Mild'),
      singleton.deleteScheduleEntryById(medication('A')),
      singleton.updateScheduleEntryById(medication('B'), 'B2', '', 'Everyday'),
      singleton.saveSchedule('D', '', 'Everyday'),
    ]);
    // The load applies the queued changes before the saves have finished.
    server.release();
    expect(await load, isTrue);
    slow.open.complete();
    expect(await changes, everyElement(anyOf(isTrue, isA<String>())));

    const expected = ['B2', 'C', 'D'];
    expect([for (final row in singleton.log) row[1]]..sort(), expected);
    expect([for (final row in singleton.schedule) row[0]]..sort(), expected);
    expect(singleton.logIDs.toSet(), hasLength(3));
    expect(singleton.scheduleIDs.toSet(), hasLength(3));
  });

  test(
    'a load keeps the local time that the account does not return',
    () async {
      await signIn();
      await singleton.saveSchedule(
        'Levodopa',
        '',
        'Everyday',
        doseTimes: '22:00',
      );
      final slot = DateTime(2026, 7, 1, 22);
      await singleton.recordDose(
        singleton.scheduleIDs.single,
        mark: DoseMark.taken,
        now: slot,
        slot: slot,
      );
      await singleton.syncPendingMutations();
      server.rows['medication_events'] = [
        for (final row in server.rows['medication_events']!)
          {...row}..remove('scheduled_local'),
      ];
      expect(await singleton.loadUser(), isTrue);
      expect(
        singleton.medicationEvents.single['scheduled_local'],
        '2026-07-01T22:00:00.000',
      );
    },
  );

  test('the account keeps the dates of a schedule', () async {
    await signIn();
    final added = DateTime(2026, 12, 1, 8);
    await singleton.saveSchedule(
      'Levodopa',
      '',
      'Everyday',
      doseTimes: '08:00',
      now: added,
    );
    final id = singleton.scheduleIDs.single;
    final now = DateTime(2026, 12, 23, 12);
    await singleton.updateScheduleEntryById(
      id,
      'Levodopa',
      '',
      'Everyday',
      doseTimes: '09:00',
      now: now,
    );
    await singleton.stopMedication(id, now: now);
    final row = [...singleton.schedule.single];
    expect(row, hasLength(7));

    await singleton.syncPendingMutations();
    singleton.schedule.clear();
    expect(await singleton.loadUser(), isTrue);
    expect(singleton.schedule.single, row);

    // An earlier version of the app edits it and stores only what it knows.
    server.rows['schedules']!.single['data'] = jsonEncode({
      'name': 'Levodopa',
      'details': '',
      'days': 'Everyday',
      'times': '10:00',
    });
    expect(await singleton.loadUser(), isTrue);
    expect(singleton.schedule.single, ['Levodopa', '', 'Everyday', '10:00']);
  });

  test('a record deleted on another device leaves this one', () async {
    server.rows['medication_events'] = [_dose(0), _dose(1)];
    await signIn();
    server.rows['medication_events'] = [_dose(1)];
    expect(await singleton.loadUser(), isTrue);
    expect(singleton.medicationEvents.single['id'], 'dose-1');
  });
}

/// Taps [finder] and lets the answers of the server arrive.
Future<void> tapAndWait(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.runAsync(() async {
    await tester.tap(finder);
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 100));
    }
  });
}

MotionSessionRecord _result(String id, {DateTime? at}) =>
    MotionSessionRecord.fromMotionCheck(
      id: id,
      exerciseId: 'seated_bilateral_forward_reach',
      exerciseTitle: 'Forward reach',
      completedAt: at ?? DateTime.utc(2024, 1, id.length),
      assessed: true,
      coverage: 1,
      targetRepetitions: 3,
      engineVersion: '0.6.0',
      repetitions: const [],
    );

Map<String, Object?> _dose(int i) => {
  'id': 'dose-$i',
  'schedule_id': 'schedule-1',
  'medication_name': 'Levodopa',
  'scheduled_at': DateTime.utc(2024, 1, 1, i).toIso8601String(),
  'taken_at': DateTime.utc(2024, 1, 1, i).toIso8601String(),
  'status': 'taken',
  'client_updated_at': DateTime.utc(2024, 1, 1, i).toIso8601String(),
};
