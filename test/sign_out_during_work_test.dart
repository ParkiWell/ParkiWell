import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Someone signs out or erases the device while their records are still being
/// read or restored. The next person must not get any of them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> log(String id) => {
    'id': id,
    'time': '09:00, 1 July 2026',
    'symptom': 'Entry $id',
    'severity': 'Mild',
  };
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  late final Singleton singleton;
  late final SharedPreferences prefs;
  late final _Keychain keychain;

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    keychain = _Keychain(FlutterSecureStoragePlatform.instance);
    FlutterSecureStoragePlatform.instance = keychain;
    prefs = await SharedPreferences.getInstance();
    singleton = Singleton();
    await singleton.initialize();
  });

  Future<void> expectNothingLeft() async {
    expect(singleton.logIDs, isEmpty);
    expect(singleton.pendingMutationCount, 0);
    expect(singleton.hasProfile, isFalse);
    expect(
      prefs.getKeys().where(
        (key) =>
            key.contains('unopened') ||
            key.contains('cache') ||
            key.contains('mutations') ||
            key.startsWith(RestoreGuard.markerKey),
      ),
      isEmpty,
    );
    // The next person starts with nothing, also after a save of their own.
    await singleton.createLocalOnlyUser(displayName: 'Ben');
    await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
    await singleton.syncPendingMutations();
    expect(singleton.logIDs, hasLength(1));
    expect(singleton.pendingMutationCount, 1);
    await singleton.signOut();
  }

  for (final (name, leave) in [
    ('signing out', () => singleton.signOut()),
    ('erasing', () => singleton.deleteAccount()),
  ]) {
    test('$name while set aside records are opened', () async {
      await singleton.createLocalOnlyUser(displayName: 'Ada');
      final store = EncryptedCacheStore();
      await prefs.setStringList('parkiwell_unopened_caches_v1', [
        await store.seal(
          jsonEncode({
            'version': 1,
            'cached_at': '2026-12-28T10:00:00.000',
            'profile': {'name': 'Ada'},
            'recovery_progress': {'sessions': <Object?>[]},
            'logs': [log('early')],
            'schedules': <Object?>[],
            'medication_events': <Object?>[],
          }),
        ),
      ]);
      await prefs.setStringList('parkiwell_unopened_journals_v1', [
        await store.seal(
          jsonEncode({
            'version': 1,
            'next_sequence': 9,
            'mutations': [
              SyncMutation(
                mutationId: 'm-secret',
                entityType: SyncEntityType.log,
                entityId: 'secret',
                operation: SyncMutationOperation.upsert,
                payload: log('secret'),
                clientUpdatedAt: DateTime.utc(2026, 12, 28),
                sequence: 1,
              ).toJson(),
            ],
          }),
        ),
      ]);
      final open = keychain.hold();
      final work = singleton.syncPendingMutations();
      await settle();
      expect(keychain.isWaiting, isTrue);
      final left = leave();
      await settle();
      open();
      await left;
      await work;
      await settle();
      await expectNothingLeft();
    });

    test('$name while a backup file is restored', () async {
      await singleton.createLocalOnlyUser(displayName: 'Ada');
      await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
      final file = jsonDecode(await singleton.exportBackupJson()) as Map;
      ((file['snapshot'] as Map)['logs'] as List).add(log('secret'));
      (file['record_counts'] as Map)['symptoms'] = 2;
      final preview = await singleton.previewRestore(
        parseBackup(jsonEncode(file)),
      );
      final open = keychain.hold();
      final work = singleton.restoreBackup(preview);
      await settle();
      expect(keychain.isWaiting, isTrue);
      final left = leave();
      await settle();
      open();
      await left;
      expect(await work, isNull);
      await settle();
      await expectNothingLeft();
    });
  }

  test('a comparison for one person restores nothing for the next', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    final file = jsonDecode(await singleton.exportBackupJson()) as Map;
    ((file['snapshot'] as Map)['logs'] as List).add(log('secret'));
    (file['record_counts'] as Map)['symptoms'] = 1;
    final preview = await singleton.previewRestore(
      parseBackup(jsonEncode(file)),
    );
    await singleton.signOut();
    await singleton.createLocalOnlyUser(displayName: 'Ben');
    expect(await singleton.restoreBackup(preview), isNull);
    expect(singleton.logIDs, isEmpty);
    await singleton.signOut();
  });
}

/// A keychain that can wait before it gives out the key.
class _Keychain extends FlutterSecureStoragePlatform {
  _Keychain(this._inner);

  final FlutterSecureStoragePlatform _inner;
  Completer<void>? _gate;
  bool isWaiting = false;

  /// Holds back every key until the returned function runs.
  void Function() hold() {
    final gate = _gate = Completer<void>();
    isWaiting = false;
    return () {
      _gate = null;
      gate.complete();
    };
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    if (_gate case final gate?) {
      isWaiting = true;
      await gate.future;
    }
    return _inner.read(key: key, options: options);
  }

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) => _inner.containsKey(key: key, options: options);
  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) => _inner.delete(key: key, options: options);
  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      _inner.deleteAll(options: options);
  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      _inner.readAll(options: options);
  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) => _inner.write(key: key, value: value, options: options);
}
