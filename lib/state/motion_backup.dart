import 'dart:async';
import 'dart:convert';

import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_state.dart';
import 'change_queue.dart';

/// Backs up Motion Coach results to the account, and keeps deleted results
/// deleted on both sides.
///
/// [MotionSessionHistory] stores the results on this device. Their backup has
/// its own consent and its own rules, because the history keeps a limited
/// number of results and a deletion can cover all of them at once.
class MotionBackup {
  MotionBackup({
    required CloudBackendService cloud,
    required Future<SharedPreferences> prefs,
    required AccountState account,
    required ChangeQueue queue,
    required Future<bool> Function() syncPendingMutations,
  }) : _cloud = cloud,
       _prefs = prefs,
       _account = account,
       _queue = queue,
       _syncPendingMutations = syncPendingMutations;

  final CloudBackendService _cloud;
  final Future<SharedPreferences> _prefs;
  final AccountState _account;
  final ChangeQueue _queue;
  final Future<bool> Function() _syncPendingMutations;
  final AppLogger _logger = AppLogger();

  /// Queue a full motion session result (scores and repetition evidence,
  /// never video or pose landmarks) for account backup.
  ///
  /// Best-effort by design: local history is the authoritative record and
  /// is already written before this runs. Respects the person's sync
  /// toggle, and anonymous sessions never replay health mutations, so
  /// nothing here can upload under a bootstrap identity.
  Future<void> queueMotionSessionSync({
    required MotionSessionRecord record,
    required Map<String, Object?> evaluation,
  }) async {
    final String? owner = _account.motionOwner;
    final payload = await payloadFor(record, evaluation);
    if (payload == null) return;
    try {
      if (_account.motionOwner != owner ||
          !MotionCoachPreferences.shared.syncResultsEnabled) {
        return;
      }
      await _queue.add(
        entityType: SyncEntityType.motionSession,
        entityId: record.id,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );
      unawaited(_syncPendingMutations());
    } catch (error, stackTrace) {
      _logger.warning('Motion session sync enqueue failed', error, stackTrace);
    }
  }

  /// What the account stores for [record], or null when it must not go there.
  Future<Map<String, dynamic>?> payloadFor(
    MotionSessionRecord record, [
    Map<String, Object?> evaluation = const <String, Object?>{},
  ]) async {
    final String? owner = _account.motionOwner;
    if (owner == null) return null;
    final MotionCoachPreferences preferences = MotionCoachPreferences.shared;
    if (!preferences.isLoaded) await preferences.load();
    if (!preferences.syncResultsEnabled) return null;
    final DateTime? deletionCutoff = deletionCutoffOf(await _prefs, owner);
    if (deletionCutoff != null && !record.completedAt.isAfter(deletionCutoff)) {
      return null;
    }

    final payload = <String, dynamic>{
      'routine_id': record.routineId,
      'routine_name': record.routineName,
      'engine_version': record.engineVersion,
      'completed_at': record.completedAt.toUtc().toIso8601String(),
      'overall_score': record.overallScore,
      'record': record.toJson(),
      'evaluation': evaluation,
    };
    // The backend caps the evidence document; a payload that would be
    // rejected on every replay must not enter the journal, or it
    // dead-letters forever. Dropping the raw evaluation keeps the parsed
    // record (everything the app renders) syncable.
    if (utf8.encode(jsonEncode(payload)).length > 120000) {
      _logger.warning(
        'Motion session ${record.id} evaluation too large to sync; '
        'keeping parsed record only',
      );
      payload['evaluation'] = const <String, Object?>{};
    }
    if (utf8.encode(jsonEncode(payload['record'])).length > 60000) {
      // The backend caps the parsed record independently; a payload that
      // would be rejected on every replay must never enter the journal.
      _logger.warning(
        'Motion session ${record.id} record too large to sync; kept locally',
      );
      return null;
    }
    return payload;
  }

  /// Persisted marker that a full-history deletion still needs the
  /// server-side sweep (device was offline when the person deleted).
  static const String legacyBulkDeletePendingKey =
      'parkiwell_motion_bulk_delete_pending_v1';
  static const String _motionBulkDeletePendingKey =
      'parkiwell_motion_bulk_delete_pending_v2';
  static const String _motionBulkDeleteThroughKey =
      'parkiwell_motion_bulk_delete_through_v1';

  DateTime? deletionCutoffOf(SharedPreferences preferences, String owner) =>
      DateTime.tryParse(
        preferences.getString('$_motionBulkDeleteThroughKey:$owner') ?? '',
      );

  bool hasSweepPending(SharedPreferences preferences) {
    final String? owner = _account.backupOwner;
    return owner != null &&
        preferences.getBool('$_motionBulkDeletePendingKey:$owner') == true;
  }

  /// Delete every motion session locally AND from the account.
  ///
  /// "Delete history" must mean deleted. Local ids get tombstone mutations
  /// (works offline, replays later), and a server-side sweep removes
  /// account rows older than the device's capped local window. If the
  /// sweep cannot run now, a persisted marker retries it on later syncs
  /// and blocks restores from resurrecting anything in the meantime.
  Future<void> deleteAllMotionSessions({MotionSessionHistory? history}) async {
    final MotionSessionHistory store = history ?? MotionSessionHistory.shared;
    final DateTime through = DateTime.now().toUtc();
    final String? owner = _account.motionDeletionOwner;
    if (owner == null) {
      final List<String> ids = await store.removeThrough(through);
      await store.clear();
      for (final String id in ids) {
        await _dequeueMotionSession(id);
      }
      return;
    }
    final prefs = await _prefs;
    // Block reads before clearing local history. Keep the cutoff after a
    // successful sweep so an in-flight restore cannot reintroduce old data.
    await prefs.setString(
      '$_motionBulkDeleteThroughKey:$owner',
      through.toIso8601String(),
    );
    await prefs.setBool('$_motionBulkDeletePendingKey:$owner', true);
    final List<String> ids = await store.removeThrough(through);
    for (final String id in ids) {
      if (_account.motionDeletionOwner != owner) return;
      try {
        await _queue.add(
          entityType: SyncEntityType.motionSession,
          entityId: id,
          operation: SyncMutationOperation.delete,
        );
      } catch (error, stackTrace) {
        _logger.warning(
          'Motion session delete enqueue failed',
          error,
          stackTrace,
        );
      }
    }
    await completeSweep();
    if (ids.isNotEmpty) unawaited(_syncPendingMutations());
  }

  /// Run the server-side deletion sweep if one is still owed.
  Future<void> completeSweep() async {
    final prefs = await _prefs;
    final String? owner = _account.backupOwner;
    if (owner == null || !hasSweepPending(prefs)) return;
    final DateTime? through = deletionCutoffOf(prefs, owner);
    if (through != null &&
        await _cloud.deleteAllMotionSessionsRemote(through: through) &&
        through == deletionCutoffOf(prefs, owner)) {
      await prefs.remove('$_motionBulkDeletePendingKey:$owner');
    }
  }

  /// Keeps a result that a guest deletes from reaching an account they create
  /// later. It is still in the queue when it was made under an account that
  /// they have deleted since.
  Future<void> _dequeueMotionSession(String id) async {
    final bool isQueued = _queue.engine.pendingMutations
        .followedBy(_queue.engine.deadLetteredMutations)
        .any(
          (mutation) =>
              mutation.entityType == SyncEntityType.motionSession &&
              mutation.entityId == id,
        );
    if (!isQueued) return;
    await _queue.add(
      entityType: SyncEntityType.motionSession,
      entityId: id,
      operation: SyncMutationOperation.delete,
    );
  }

  /// Delete one synced motion session locally and from the account.
  Future<bool> deleteMotionSession(String id) async {
    final String? owner = _account.motionDeletionOwner;
    final bool removed = await MotionSessionHistory.shared.removeById(id);
    deletedLocally.add(id);
    if (owner == null) await _dequeueMotionSession(id);
    if (owner == null || _account.motionDeletionOwner != owner) return removed;
    try {
      await _queue.add(
        entityType: SyncEntityType.motionSession,
        entityId: id,
        operation: SyncMutationOperation.delete,
      );
      unawaited(_syncPendingMutations());
    } catch (error, stackTrace) {
      _logger.warning(
        'Motion session delete enqueue failed',
        error,
        stackTrace,
      );
    }
    return removed;
  }

  final Set<String> deletedLocally = <String>{};

  /// The motion results deleted here that the account may still have.
  Set<String> deletedHere() => <String>{
    ...deletedLocally,
    for (final mutation in _queue.engine.pendingMutations.followedBy(
      _queue.engine.deadLetteredMutations,
    ))
      if (mutation.entityType == SyncEntityType.motionSession &&
          mutation.operation == SyncMutationOperation.delete)
        mutation.entityId,
  };

  /// Whether the results of [owner] may be copied to this device. That needs no
  /// current consent to online storage: a person who withdraws it copies their
  /// records here before the account is deleted.
  bool _mayReceive(String owner) =>
      _account.loadOwner == owner &&
      !_account.isAccountGone &&
      !_account.needsNewIds;

  /// How many results the last [mergeFromAccount] left out because there is no
  /// room for more on this device. They are the oldest ones of the account and
  /// of this device.
  int resultsLeftOut = 0;

  /// Adds the motion results of the account to the ones on this device.
  ///
  /// Returns whether every result of [rows] that was not deleted is stored
  /// here now. Records without a readable result do not count, because no
  /// device can show them.
  Future<bool> mergeFromAccount(
    List<Map<String, dynamic>> rows, {
    required String owner,
  }) async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    resultsLeftOut = 0;
    if (!_mayReceive(owner)) return false;
    try {
      if (!history.isLoaded) await history.load();
    } on Object catch (error, stackTrace) {
      _logger.warning('Motion history could not be loaded', error, stackTrace);
      return false;
    }
    final ({DateTime? cutoff, Set<String> deletedIds}) remote;
    try {
      // A session that the account just returned was not deleted there, so
      // only the others need the question.
      final Set<Object?> stored = <Object?>{for (final row in rows) row['id']};
      remote = await _cloud.getMotionSessionDeletions(<String>[
        for (final entry in history.entries)
          if (!stored.contains(entry.id)) entry.id,
      ]);
    } on Object catch (error, stackTrace) {
      _logger.warning(
        'Motion deletion state could not be loaded',
        error,
        stackTrace,
      );
      return false;
    }
    final prefs = await _prefs;
    if (!_mayReceive(owner)) return false;
    DateTime? cutoff = deletionCutoffOf(prefs, owner);
    final DateTime? remoteCutoff = remote.cutoff;
    if (remoteCutoff != null &&
        (cutoff == null || remoteCutoff.isAfter(cutoff))) {
      cutoff = remoteCutoff;
    }
    final Set<String> deletedIds = <String>{
      ...deletedHere(),
      ...remote.deletedIds,
    };
    final List<MotionSessionRecord> records = <MotionSessionRecord>[];
    for (final row in rows) {
      try {
        if (deletedIds.contains(row['id'])) continue;
        final Object? record = row['record'];
        if (record is! Map<String, dynamic> || record.isEmpty) continue;
        final MotionSessionRecord entry = MotionSessionRecord.fromJson(
          Map<String, Object?>.from(record),
        );
        if (cutoff != null && !entry.completedAt.isAfter(cutoff)) continue;
        records.add(entry);
      } catch (error, stackTrace) {
        // One unreadable cloud row must never abort the whole restore.
        _logger.warning(
          'Dropped one unreadable cloud motion session',
          error,
          stackTrace,
        );
      }
    }
    final Set<String> keptHere = <String>{
      for (final String id in _guestResults)
        if (history.byId(id) case final MotionSessionRecord entry
            when cutoff != null && !entry.completedAt.isAfter(cutoff))
          id,
    };
    final List<String> wereHere = <String>[
      for (final MotionSessionRecord entry in history.entries)
        if (!deletedIds.contains(entry.id) &&
            (cutoff == null ||
                keptHere.contains(entry.id) ||
                entry.completedAt.isAfter(cutoff)))
          entry.id,
    ];
    final int added = await history.mergeFromCloud(
      records,
      deletedIds: deletedIds,
      deletedThrough: cutoff,
      kept: keptHere,
    );
    await _keepHere(keptHere);
    if (added > 0) {
      _logger.info('Restored $added motion sessions from account backup');
    }
    // A result can be here without ever having been queued: it was made or
    // restored without a session or with its backup off, or the app stopped
    // too early.
    final Set<Object?> known = <Object?>{
      for (final row in rows) row['id'],
      for (final mutation in _queue.engine.pendingMutations.followedBy(
        _queue.engine.deadLetteredMutations,
      ))
        if (mutation.entityType == SyncEntityType.motionSession)
          mutation.entityId,
    };
    final List<SyncMutation> missing = await mutationsFor(<MotionSessionRecord>[
      for (final entry in history.entries)
        if (!known.contains(entry.id) && !keptHere.contains(entry.id)) entry,
    ]);
    if (!_mayReceive(owner)) return false;
    // Nothing goes to an account without the consent to store it there.
    if (_account.backupOwner == owner && missing.isNotEmpty) {
      await _queue.engine.enqueueAll(missing);
    }
    final int missingHere = <String>{
      for (final MotionSessionRecord record in records) record.id,
      ...wereHere,
    }.where((String id) => history.byId(id) == null).length;
    if (history.entries.length >= MotionSessionHistory.maximumEntries) {
      resultsLeftOut = missingHere;
    }
    return missingHere == 0;
  }

  static const String guestResultsKey = 'parkiwell_motion_kept_here_v1';

  /// The results that were made without the account in use.
  ///
  /// "Delete history" in an account covers every result up to that moment,
  /// and the server refuses those. The person deleted the results of the
  /// account then, and never these, so they stay on this device. After a load,
  /// only the ones that the account does not take are left here.
  Set<String> _guestResults = const <String>{};

  /// How many results are here that the account does not take.
  int get keptHereCount {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    return _guestResults.where((id) => history.byId(id) != null).length;
  }

  Future<void> load() async {
    final prefs = await _prefs;
    _guestResults = <String>{...?prefs.getStringList(guestResultsKey)};
  }

  Future<void> _keepHere(Set<String> ids) async {
    if (ids.isEmpty && _guestResults.isEmpty) return;
    final prefs = await _prefs;
    final bool isStored = ids.isEmpty
        ? await prefs.remove(guestResultsKey)
        : await prefs.setStringList(guestResultsKey, <String>[...ids]);
    // Without the list, the next load would remove the results.
    if (!isStored && ids.isNotEmpty) {
      throw StateError('The results of a guest were not noted');
    }
    _guestResults = ids;
  }

  /// Forgets which results the last account did not take.
  Future<void> forgetAccount() => _keepHere(const <String>{});

  /// Queues motion results saved before the account existed. The other
  /// records are already in the mutation journal. Motion results enter it
  /// only under an account because their backup has its own preference.
  Future<void> queueGuestSessions() async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    await _keepHere(<String>{for (final entry in history.entries) entry.id});
    await _queue.engine.enqueueAll(await mutationsFor(history.entries));
  }

  Future<List<SyncMutation>> mutationsFor(
    Iterable<MotionSessionRecord> records,
  ) async => <SyncMutation>[
    for (final record in records)
      if (await payloadFor(record) case final payload?)
        _queue.upsert(SyncEntityType.motionSession, record.id, payload),
  ];

  /// Removes the results in memory too when the stored ones cannot be removed.
  Future<void> clearHistory() async {
    try {
      await MotionSessionHistory.shared.clear();
    } finally {
      deletedLocally.clear();
      _guestResults = const <String>{};
      await (await _prefs).remove(guestResultsKey);
      await MotionSessionHistory.shared.load();
    }
  }
}
