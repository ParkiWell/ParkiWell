import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The device refuses the key at launch and gives it out while the app runs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('set aside records return without a restart', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = EncryptedCacheStore();
    Map<String, Object?> log(String id) => {
      'id': id,
      'time': '09:00, 1 July 2026',
      'symptom': 'Entry $id',
      'severity': 'Mild',
    };
    final symptoms = CustomSymptomStore.shared;
    SharedPreferences.setMockInitialValues({
      'parkiwell_account_mode_v1': 'guest',
      'userID': 'local',
      CustomSymptomStore.storageKey: await store.seal(
        jsonEncode({
          'names': ['Hand cramps'],
          'removed': ['Drooling'],
        }),
      ),
      'parkiwell_community_cache_v1': await store.seal(
        jsonEncode({
          'drafts': {'post': 'Half a post', 'comment:a': 'Old words'},
        }),
      ),
      'parkiwell_local_cache_v1': await store.seal(
        jsonEncode({
          'version': 1,
          'cached_at': '2026-12-28T10:00:00.000',
          'profile': {'name': 'Ada'},
          'recovery_progress': {'sessions': <Object?>[]},
          'logs': [log('early'), log('unwanted')],
          'schedules': <Object?>[],
          'medication_events': <Object?>[],
        }),
      ),
      'parkiwell_pending_mutations_v1': await store.seal(
        jsonEncode({
          'version': 1,
          'next_sequence': 9,
          'dead_lettered': <Object?>[],
          'mutations': [
            for (final id in ['change-1', 'change-2'])
              SyncMutation(
                mutationId: id,
                entityType: SyncEntityType.log,
                entityId: id,
                operation: SyncMutationOperation.upsert,
                payload: log(id),
                clientUpdatedAt: DateTime.utc(2026, 7),
                sequence: 1,
              ).toJson(),
          ],
        }),
      ),
    });

    final platform = FlutterSecureStoragePlatform.instance;
    FlutterSecureStoragePlatform.instance = _LockedKeychain();
    final singleton = Singleton();
    await singleton.initialize();
    expect(singleton.log, isEmpty);
    expect(symptoms.names, isEmpty);
    BackupStatus status() =>
        describeBackup(readAccountSnapshot(), DateTime.now(), is24Hour: false);
    expect(status().title, "Some records can't be opened");
    // Writing now must not replace the drafts that cannot be opened yet.
    await singleton.saveCommunityDraft('comment:a', 'New words');
    expect(singleton.communityDraft('post'), isEmpty);

    FlutterSecureStoragePlatform.instance = platform;
    await symptoms.add('Dizziness');
    // A deletion of this run counts for what comes back later.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('parkiwell_deleted_while_unopened_v1', [
      'log:unwanted',
    ]);
    await singleton.syncPendingMutations();

    expect(singleton.logIDs.toSet(), {'early', 'change-1', 'change-2'});
    expect(singleton.communityDraft('post'), 'Half a post');
    expect(singleton.communityDraft('comment:a'), 'New words');
    expect(symptoms.names.toSet(), {'Hand cramps', 'Dizziness'});
    expect(symptoms.known, contains('Drooling'));
    expect(status().title, 'Records stored on this device');
    expect(prefs.getKeys().where((key) => key.contains('unopened')), isEmpty);
  });
}

class _LockedKeychain extends FlutterSecureStoragePlatform {
  Never _refuse() => throw PlatformException(code: 'locked');

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => _refuse();
  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async => _refuse();
  @override
  Future<void> deleteAll({required Map<String, String> options}) async =>
      _refuse();
  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => _refuse();
  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => _refuse();
  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => _refuse();
}
