import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A launch after one at which the key could not be read. The earlier records
/// and the changes that waited were set aside then.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('records and changes that were set aside return', () async {
    FlutterSecureStorage.setMockInitialValues({});
    Map<String, Object?> session(String id) => {
      'id': id,
      'type': 'physical',
      'video_id': 'QbWyxn8XE-I',
      'title': 'A session',
      'completed_at': '2026-11-01T10:00:00.000',
    };
    String cache(
      Map<String, String> logs, {
      List<Object?> sessions = const [],
    }) => jsonEncode({
      'version': 1,
      'cached_at': '2026-12-01T10:00:00.000',
      'profile': {'name': 'Janet'},
      'recovery_progress': {'sessions': sessions},
      'logs': [
        for (final MapEntry(key: id, value: symptom) in logs.entries)
          {
            'id': id,
            'time': '08:00, 1 March 2026',
            'symptom': symptom,
            'severity': 'Mild',
          },
      ],
      'schedules': <Object?>[],
      'medication_events': <Object?>[],
    });
    SyncMutation change(String id, int minute, {String? symptom}) =>
        SyncMutation(
          mutationId: '$id-$minute',
          entityType: SyncEntityType.log,
          entityId: id,
          operation: symptom == null
              ? SyncMutationOperation.delete
              : SyncMutationOperation.upsert,
          payload: {
            if (symptom != null) ...{
              'time': '08:00, 1 March 2026',
              'symptom': symptom,
              'severity': 'Mild',
            },
          },
          clientUpdatedAt: DateTime.utc(2026, 12, 1, 9, minute),
          sequence: 0,
        );
    Future<String> queue(
      List<SyncMutation> changes, {
      List<SyncMutation> refused = const [],
    }) async {
      final engine = OfflineSyncEngine(_Memory());
      await engine.enqueueAll(changes);
      engine.deadLetteredMutations.addAll(refused);
      return engine.encodeJournal();
    }

    final store = EncryptedCacheStore();
    SharedPreferences.setMockInitialValues({
      'parkiwell_account_mode_v1': 'account',
      'userID': 'member',
      'parkiwell_local_cache_v1': await store.seal(
        cache({
          'new': 'New',
          'edited': 'Before the edit',
          'deleted': 'Deleted offline',
          'later': 'Newest text',
          'refused-edit': 'Newer than the refused text',
        }),
      ),
      'parkiwell_pending_mutations_v1': await store.seal(
        await queue(
          [
            change('later', 30, symptom: 'Newest text'),
            change('deleted-since', 31),
            SyncMutation(
              mutationId: 'session',
              entityType: SyncEntityType.recoverySession,
              entityId: 'deleted-session',
              operation: SyncMutationOperation.delete,
              payload: const {},
              clientUpdatedAt: DateTime.utc(2026, 12, 2),
              sequence: 0,
            ),
          ],
          refused: [
            change('refused-edit', 1, symptom: 'Old refused text'),
            change('refused-gone', 1, symptom: 'Deleted long ago'),
          ],
        ),
      ),
      'parkiwell_unopened_caches_v1': [
        await store.seal(
          cache(
            {'old': 'Old', 'deleted-since': 'Gone', 'sent-deletion': 'Gone'},
            sessions: [session('deleted-session'), session('old-session')],
          ),
        ),
      ],
      // The account has accepted this deletion, so the queue forgot it.
      'parkiwell_deleted_while_unopened_v1': ['log:sent-deletion'],
      'parkiwell_unopened_journals_v1': [
        await store.seal(
          await queue([
            change('edited', 10, symptom: 'After the edit'),
            change('deleted', 11),
            change('added', 12, symptom: 'Added offline'),
            change('later', 13, symptom: 'Older text'),
          ]),
        ),
      ],
    });
    final singleton = Singleton();
    await singleton.initialize();
    expect(
      {
        for (final (index, id) in singleton.logIDs.indexed)
          id: singleton.log[index][1],
      },
      {
        'new': 'New',
        'old': 'Old',
        'edited': 'After the edit',
        'added': 'Added offline',
        'later': 'Newest text',
        'refused-edit': 'Newer than the refused text',
      },
    );
    expect(singleton.recoverySessions.single['id'], 'old-session');
    // The person still finds both refused changes on their page.
    expect(singleton.deadLetteredMutations.map((change) => change.entityId), [
      'refused-edit',
      'refused-gone',
    ]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('parkiwell_unopened_caches_v1'), isNull);
    expect(prefs.getStringList('parkiwell_unopened_journals_v1'), isNull);
  });
}

class _Memory implements MutationJournalStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String encodedJournal) async {}
  @override
  Future<void> clear() async {}
}
