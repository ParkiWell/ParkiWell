import 'dart:math';

import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/encrypted_mutation_journal_store.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/set_aside.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Turns changes to health records into entries of the offline queue.
///
/// [OfflineSyncEngine] stores and sends the entries. This class gives each one
/// its id, its content, and a time that is later than every time seen before.
class ChangeQueue {
  ChangeQueue(
    Future<SharedPreferences> prefs,
    EncryptedCacheStore cacheStore,
    SetAside setAside,
  ) : this._(
        setAside,
        EncryptedMutationJournalStore(
          SharedPreferencesMutationJournalStore(prefs),
          cacheStore,
          setAside: (raw) => setAside.keep(SetAside.journalsKey, raw),
        ),
      );

  ChangeQueue._(this._setAside, this._store)
    : engine = OfflineSyncEngine(_store);

  final SetAside _setAside;
  final EncryptedMutationJournalStore _store;
  final OfflineSyncEngine engine;
  final Uuid _uuid = const Uuid();
  int _lastMutationMicros = 0;

  /// The time for a new entry. It is later than the one of every other entry,
  /// also when the clock of the device was set back.
  DateTime nextTimestamp() {
    final nowMicros = DateTime.now().toUtc().microsecondsSinceEpoch;
    _lastMutationMicros = max(nowMicros, _lastMutationMicros + 1);
    return DateTime.fromMicrosecondsSinceEpoch(
      _lastMutationMicros,
      isUtc: true,
    );
  }

  void observeTimestamp(DateTime timestamp) {
    _lastMutationMicros = max(
      _lastMutationMicros,
      timestamp.toUtc().microsecondsSinceEpoch,
    );
  }

  void observeCloudVersions(Iterable<Map<String, dynamic>> records) {
    for (final record in records) {
      final timestamp = DateTime.tryParse(
        record['client_updated_at']?.toString() ?? '',
      );
      if (timestamp != null) observeTimestamp(timestamp);
    }
  }

  /// When each record was changed last, by [SyncMutation.entityKey]. The
  /// server compares this time when a record comes to an account again. Dose
  /// records carry their own time and are not here.
  final Map<String, DateTime> versions = {};

  /// Notes the times of [changes] that are newer than the known ones.
  void noteVersions(Iterable<SyncMutation> changes) {
    for (final change in changes) {
      final key = change.entityKey;
      if (change.operation == SyncMutationOperation.delete) {
        versions.remove(key);
      } else if (!(versions[key]?.isAfter(change.clientUpdatedAt) ?? false)) {
        versions[key] = change.clientUpdatedAt;
      }
    }
  }

  /// Removes every change from memory at once. [OfflineSyncEngine.clear] then
  /// removes the stored ones.
  void forget() {
    versions.clear();
    _store.forgetUnopened();
    engine.forget();
  }

  /// Stores one change to a health record in the queue.
  Future<void> add({
    required SyncEntityType entityType,
    required String entityId,
    required SyncMutationOperation operation,
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) async {
    final change = await engine.enqueue(
      mutationId: _uuid.v4(),
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: _queuePayload(entityType, payload),
      clientUpdatedAt: nextTimestamp(),
    );
    noteVersions([change]);
    if (operation == SyncMutationOperation.delete) {
      await _setAside.noteDeletion('${entityType.name}:$entityId');
    }
  }

  /// Stores [changes] with one write: all of them, or none when it fails.
  Future<void> addAll(List<SyncMutation> changes) async {
    await engine.enqueueAll(changes);
    noteVersions(changes);
    for (final change in changes) {
      if (change.operation == SyncMutationOperation.delete) {
        await _setAside.noteDeletion(change.entityKey);
      }
    }
  }

  /// The removal of a record, for [addAll].
  SyncMutation deletion(SyncEntityType type, String id) => SyncMutation(
    mutationId: _uuid.v4(),
    entityType: type,
    entityId: id,
    operation: SyncMutationOperation.delete,
    payload: const {},
    clientUpdatedAt: nextTimestamp(),
    // The queue numbers it.
    sequence: 0,
  );

  /// An entry for [OfflineSyncEngine.enqueueAll]. [at] is its time when that is
  /// not now, and [symptomNames] has custom symptoms that are not stored yet.
  SyncMutation upsert(
    SyncEntityType type,
    String id,
    Map<String, dynamic> payload, {
    DateTime? at,
    Iterable<String> symptomNames = const [],
  }) => SyncMutation(
    mutationId: _uuid.v4(),
    entityType: type,
    entityId: id,
    operation: SyncMutationOperation.upsert,
    payload: _queuePayload(type, payload, symptomNames),
    clientUpdatedAt: at ?? nextTimestamp(),
    // The queue numbers it.
    sequence: 0,
  );

  /// The field of a symptom entry that holds the name of a custom symptom.
  static const String symptomNameField = 'custom_symptom';

  /// What is queued for [payload]. The account keeps the text of a symptom
  /// entry as it is, so the name of a custom symptom travels with it.
  Map<String, dynamic> _queuePayload(
    SyncEntityType type,
    Map<String, dynamic> payload, [
    Iterable<String> symptomNames = const [],
  ]) {
    if (type != SyncEntityType.log || payload['symptom'] is! String) {
      return payload;
    }
    final name = splitSymptom(payload['symptom'], also: symptomNames).symptom;
    return name == null || commonSymptoms.contains(name)
        ? payload
        : <String, dynamic>{...payload, symptomNameField: name};
  }
}
