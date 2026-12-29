import 'dart:async';
import 'dart:convert';

import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/health_sync_coordinator.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'account_state.dart';
import 'change_queue.dart';
import 'community_store.dart';
import 'health_records.dart';
import 'motion_backup.dart';
import 'practice_log.dart';
import 'sync_status.dart';

/// Keeps the four copies of the health records in step: the lists in memory,
/// the encrypted cache, the queue of changes, and the account.
///
/// Loading, sending, and restoring all replace or extend the same lists, and
/// each depends on the order of its steps, so they are together here:
///
/// - A change enters the queue before memory or the cache. After a crash the
///   queue still has it.
/// - A list is replaced without an await in between, so no other code sees half
///   of it.
/// - A load or a write that began under one person never stores anything for
///   the next one.
class RecordSync {
  RecordSync({
    required CloudBackendService cloud,
    required Future<SharedPreferences> prefs,
    required EncryptedCacheStore cacheStore,
    required AccountState account,
    required HealthRecords records,
    required PracticeLog practice,
    required ChangeQueue queue,
    required SyncStatus status,
    required MotionBackup motion,
    required CommunityStore community,
    required Future<void> Function() settleAccountDeletion,
    required void Function() notify,
  }) : _cloud = cloud,
       _prefs = prefs,
       _cacheStore = cacheStore,
       _account = account,
       _records = records,
       _practice = practice,
       _queue = queue,
       _status = status,
       _motion = motion,
       _community = community,
       _settleAccountDeletion = settleAccountDeletion,
       _notify = notify;

  static const String localCacheKey = 'parkiwell_local_cache_v1';

  final CloudBackendService _cloud;
  final Future<SharedPreferences> _prefs;
  final EncryptedCacheStore _cacheStore;
  final AccountState _account;
  final HealthRecords _records;
  final PracticeLog _practice;
  final ChangeQueue _queue;
  final SyncStatus _status;
  final MotionBackup _motion;
  final CommunityStore _community;

  /// Finds out how an unanswered deletion of the account ended. It comes first,
  /// because nothing may go to an account that is being deleted.
  final Future<void> Function() _settleAccountDeletion;
  final void Function() _notify;
  final AppLogger _logger = AppLogger();
  final Uuid _uuid = const Uuid();
  final HealthSyncCoordinator _healthSyncCoordinator =
      const HealthSyncCoordinator();

  /// True once the cache of this device was read into memory.
  bool hasHydratedLocalCache = false;

  // Cache on this device.

  /// Reads the cache of this device into memory.
  Future<void> hydrate() async {
    try {
      final prefs = await _prefs;
      final raw = prefs.getString(localCacheKey);
      if (raw == null || raw.isEmpty) return;
      final wasPlaintext = !raw.startsWith(EncryptedCacheStore.payloadPrefix);
      final opened = await _cacheStore.open(raw);
      if (opened == null) {
        if (_cacheStore.keystoreUnavailable) {
          // The key exists and cannot be read right now. The next write would
          // replace these records, so they are set aside for a later launch.
          localPersistenceFailed = true;
          await _setAside(unopenedCachesKey, raw);
        }
        return;
      }
      final decoded = jsonDecode(opened);
      if (decoded is! Map<String, dynamic>) return;
      _records.applySnapshot(decoded);
      // Snapshots of earlier versions carried community content inline. It has
      // a key of its own now.
      if (decoded.containsKey('community_posts')) {
        _community.applySnapshot(decoded);
      }
      await _community.hydrateCache();
      hasHydratedLocalCache = true;
      _logger.info('Local cache hydrated');
      if (wasPlaintext && !_cacheStore.keystoreUnavailable) {
        // Migrate a legacy plaintext snapshot to sealed storage.
        await persist();
      }
      _notify();
    } catch (e, stackTrace) {
      _logger.warning('Unable to hydrate local cache', e, stackTrace);
    }
  }

  /// Encrypted caches that could not be opened at an earlier launch.
  static const String unopenedCachesKey = 'parkiwell_unopened_caches_v1';

  /// The same for the queue of changes.
  static const String unopenedJournalsKey = 'parkiwell_unopened_journals_v1';

  /// Keeps [raw] under [key] for a later launch. The same text can come again,
  /// because it also stays in its own place until something replaces it.
  Future<void> _setAside(String key, String raw) async {
    final prefs = await _prefs;
    final waiting = prefs.getStringList(key) ?? const <String>[];
    if (!waiting.contains(raw)) {
      await prefs.setStringList(key, <String>[...waiting, raw]);
    }
  }

  /// Sets the queue aside when it cannot be opened now, or adds the ones that
  /// were set aside to it. The newest change of each record wins.
  Future<void> recoverUnopenedJournals() async {
    if (_queue.journalStore.unopened case final raw?) {
      return _setAside(unopenedJournalsKey, raw);
    }
    final prefs = await _prefs;
    final journals = prefs.getStringList(unopenedJournalsKey);
    if (journals == null) return;
    final waiting = <String>[];
    for (final raw in journals) {
      final opened = await _cacheStore.open(raw);
      if (opened == null) {
        if (_cacheStore.keystoreUnavailable) waiting.add(raw);
        continue;
      }
      try {
        await _queue.engine.mergeEncoded(opened);
      } on FormatException catch (error, stackTrace) {
        _logger.error('A set aside queue is unreadable', error, stackTrace);
      } catch (error, stackTrace) {
        _logger.error('A set aside queue was not added', error, stackTrace);
        waiting.add(raw);
      }
    }
    if (waiting.isEmpty) {
      await prefs.remove(unopenedJournalsKey);
    } else {
      await prefs.setStringList(unopenedJournalsKey, waiting);
    }
  }

  /// Adds the records that [hydrate] set aside to the ones on this device.
  Future<void> recoverUnopenedCaches() async {
    final prefs = await _prefs;
    final caches = prefs.getStringList(unopenedCachesKey);
    if (caches == null) return;
    final waiting = <String>[];
    for (final raw in caches) {
      try {
        final opened = await _cacheStore.open(raw);
        if (opened == null) {
          if (_cacheStore.keystoreUnavailable) waiting.add(raw);
          continue;
        }
        final snapshot = jsonDecode(opened) as Map<String, dynamic>;
        // A record that the person deleted since then must not come back.
        for (final (key, type) in const [
          ('logs', SyncEntityType.log),
          ('schedules', SyncEntityType.schedule),
          ('medication_events', SyncEntityType.medicationEvent),
        ]) {
          (snapshot[key] as List?)?.removeWhere(
            (record) =>
                record is Map && _queue.isDeletionQueued(type, record['id']),
          );
        }
        final file = parseBackup(
          jsonEncode(<String, dynamic>{
            'backup_version': 1,
            // Without a time, any version in the account wins.
            if (_account.isGuest) 'exported_at': snapshot['cached_at'],
            'snapshot': snapshot,
          }),
        );
        final preview = RestorePreview(
          plan: planRestore(file, deviceRecords()),
          isComparedWithAccount: _account.isGuest,
        );
        if (await restoreBackup(preview) == null) waiting.add(raw);
      } catch (error, stackTrace) {
        _logger.error('A set aside cache is unreadable', error, stackTrace);
      }
    }
    if (waiting.isEmpty) {
      await prefs.remove(unopenedCachesKey);
    } else {
      await prefs.setStringList(unopenedCachesKey, waiting);
    }
  }

  Future<void> _persistTail = Future<void>.value();

  /// Serializes snapshot writes: each request runs after the previous write
  /// finishes, so overlapping full-state serializations can never race or
  /// land out of order. A wedged predecessor (for example a stalled keystore
  /// call) is abandoned after a short grace period rather than blocking all
  /// future persistence. [_writeLocalCacheSnapshot] never throws, keeping
  /// the chain unbroken.
  ///
  /// A write that is queued and has not started yet covers every change made
  /// before it runs, so callers in that window share it.
  Future<void> persist() {
    final queued = _queuedPersist;
    if (queued != null) return queued;
    final next = _persistTail
        .timeout(const Duration(seconds: 5), onTimeout: () {})
        .then((_) {
          _queuedPersist = null;
          return _writeLocalCacheSnapshot();
        });
    _queuedPersist = next;
    _persistTail = next;
    return next;
  }

  Future<void>? _queuedPersist;

  /// True when the last local-cache write failed, meaning changes made in
  /// this session survive only in memory. Surfaced as a warning banner so a
  /// wedged keystore is never a silent data loss.
  bool localPersistenceFailed = false;

  int _persistGeneration = 0;

  /// Completes when a running restore ends. Null when none runs. No other
  /// write of the cache may land between the steps of a restore.
  Future<void>? _restoreRunning;

  Future<void> _writeLocalCacheSnapshot() async {
    while (_restoreRunning != null) {
      await _restoreRunning;
    }
    // The persist tail abandons a wedged predecessor after a timeout but
    // cannot cancel it; the generation stamp keeps that late writer from
    // clobbering a newer snapshot when it finally completes.
    final generation = ++_persistGeneration;
    try {
      final prefs = await _prefs;
      final snapshot = _records.toSnapshot();
      final sealed = await _cacheStore.seal(jsonEncode(snapshot));
      if (generation != _persistGeneration) return;
      if (!await prefs.setString(localCacheKey, sealed)) {
        throw StateError('The local cache was not stored');
      }
      if (localPersistenceFailed) {
        localPersistenceFailed = false;
        _notify();
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to persist local cache', e, stackTrace);
      if (!localPersistenceFailed) {
        localPersistenceFailed = true;
        _notify();
      }
    }
  }

  // Queue and account.

  /// Health changes the server refused after repeated attempts. Exposed
  /// so settings can show WHAT could not sync, not just a count.
  List<SyncMutation> get deadLetteredMutations =>
      List.unmodifiable(_queue.engine.deadLetteredMutations);

  /// Puts every dead-lettered change back in the queue and kicks a sync.
  Future<int> retryDeadLetteredMutations() async {
    final requeued = await _queue.engine.requeueDeadLetters();
    if (requeued > 0) {
      await _status.markPending('$requeued changes queued for retry');
      unawaited(syncPendingMutations());
      _notify();
    }
    return requeued;
  }

  Future<void> discardDeadLetteredMutations() async {
    await _queue.engine.discardDeadLetters();
    _notify();
  }

  /// True when the account may hold Motion Coach results that this device
  /// does not show.
  bool historyMayBeTruncated = false;

  /// True when the last [loadUser] copied everything in the account to this
  /// device and stored it here. Only then may the account be deleted while
  /// the person keeps their records.
  bool accountCopyIsComplete = false;

  bool _isSyncInProgress = false;
  bool get isSyncInProgress => _isSyncInProgress;

  Future<int> replayPendingMutations() async {
    // Health records stay queued on the device until there is an account that
    // may receive them.
    await _settleAccountDeletion();
    final String? owner = _account.backupOwner;
    if (owner == null) return 0;
    await _motion.completeSweep();
    if (_account.backupOwner != owner || _queue.engine.pendingCount == 0) {
      return 0;
    }

    if (!await _account.ensureCloudUserRecord(owner) ||
        _account.backupOwner != owner) {
      await _status.markPending(
        '${_queue.engine.pendingCount} changes pending',
      );
      return 0;
    }

    final preferences = MotionCoachPreferences.shared;
    if (!preferences.isLoaded) await preferences.load();
    if (_account.backupOwner != owner) return 0;
    final acknowledged = await _queue.engine.replay((mutations) async {
      final Set<String> skipped = <String>{};
      final List<Map<String, dynamic>> batch = [];
      for (final mutation in mutations) {
        if (!preferences.syncResultsEnabled &&
            mutation.entityType == SyncEntityType.motionSession &&
            mutation.operation == SyncMutationOperation.upsert) {
          skipped.add(mutation.mutationId);
        } else {
          batch.add(mutation.toRpcJson());
        }
      }
      if (batch.isEmpty) return skipped;
      return skipped..addAll(
        await _cloud.applyHealthMutations(batch, expectedUserId: owner),
      );
    });
    final deadLettered = _queue.engine.deadLetteredMutations.length;
    if (deadLettered > 0) {
      // Quarantined after repeated server rejections: unblocks the rest
      // of the journal, but the loss must never be silent.
      await _status.markFailure(
        '$deadLettered ${deadLettered == 1 ? 'change' : 'changes'} could '
        'not be synced',
      );
    } else if (_queue.engine.pendingCount == 0) {
      await _status.markSuccess('All changes synced');
    } else {
      await _status.markPending(
        '${_queue.engine.pendingCount} changes pending',
      );
    }
    return acknowledged;
  }

  Future<bool> syncPendingMutations() async {
    final bool motionDeletePending = _motion.hasSweepPending(await _prefs);
    if (_queue.engine.pendingCount == 0 && !motionDeletePending) {
      return true;
    }
    if (!_cloud.isEnabled) {
      await _status.markPending(
        '${_queue.engine.pendingCount} changes pending',
      );
      return false;
    }

    await replayPendingMutations();
    _notify();
    return _queue.engine.pendingCount == 0 &&
        !_motion.hasSweepPending(await _prefs);
  }

  /// True only when the last [loadUser] call reached the cloud and the
  /// profile row was definitively absent. Transient failures leave this
  /// false so boot logic never discards a stored user ID on a flaky call.
  bool profileConfirmedAbsent = false;

  Future<bool> loadUser() async {
    final key = '${_account.epoch}:${_account.backupOwner}';
    while (true) {
      final running = _accountLoad;
      if (running == null) break;
      if (running.key == key) return running.result;
      // It belongs to an account that is not in use anymore.
      await running.result;
      if (identical(_accountLoad?.result, running.result)) _accountLoad = null;
    }
    final result = _loadUser();
    final load = _accountLoad = (key: key, result: result);
    try {
      return await result;
    } finally {
      if (identical(_accountLoad?.result, load.result)) _accountLoad = null;
    }
  }

  /// The load in progress. A second call for the same account shares it.
  ({String key, Future<bool> result})? _accountLoad;

  Future<bool> _loadUser() async {
    profileConfirmedAbsent = false;
    accountCopyIsComplete = false;
    // A record can be saved and sent while the rows arrive, and is then
    // missing from rows that were read before it.
    final changes = _queue.engine.startRecording();
    try {
      await _settleAccountDeletion();
      // A guest has no cloud profile to load.
      // During a sign-in the session already exists, and the records of the
      // guest may not be queued yet.
      if (_account.mode == AccountState.guestMode ||
          (_account.hasProfile && _account.isGuest)) {
        await _status.markPending('Saved on this device');
        return true;
      }
      if (!_cloud.isEnabled) {
        _logger.warning('Cloud backend is not available for user loading.');
        await _status.markPending('Cloud unavailable - showing local cache');
        return _hasCachedData;
      }

      final uid = await _account.resolveUserId();
      // The rows of an account that is being deleted must not replace the
      // records here.
      if (uid == null || _account.deletion != null) {
        _logger.debug('No account to load');
        return false;
      }

      final String? expectedOwner = _account.backupOwner;
      final epoch = _account.epoch;
      bool isCurrent() =>
          epoch == _account.epoch && _account.backupOwner == expectedOwner;
      await replayPendingMutations();
      if (!isCurrent()) return false;
      final snapshot = await _healthSyncCoordinator.loadParallel(
        user: () => _cloud.getUser(uid),
        logs: () => _cloud.getLogs(uid),
        schedules: () => _cloud.getSchedules(uid),
        recoverySessions: () => _cloud.getRecoverySessions(uid),
        medicationEvents: () => _cloud.getMedicationEvents(uid),
        motionSessions: () => _cloud.getMotionSessions(uid),
      );
      if (!isCurrent()) return false;
      final userData = snapshot.user;
      if (userData == null) {
        // getUser rethrows on failure, so reaching null here means the
        // query succeeded and the row genuinely does not exist. Only a
        // full-account session can confirm absence: an anonymous session
        // querying a real account's row always sees nothing (RLS).
        profileConfirmedAbsent = _cloud.hasFullAccount;
        _logger.debug('User not found in cloud database');
        await _status.markFailure('Cloud user profile not found');
        return false;
      }

      final userName = userData['name']?.toString().trim() ?? '';
      final userEmail = userData['email']?.toString().trim() ?? '';
      final userImage = userData['profile_image']?.toString().trim() ?? '';

      _account.name = userName.isEmpty ? '[Name]' : userName;
      _account.email = userEmail.isEmpty ? '[Email]' : userEmail;
      _account.age = (userData['age'] as num?)?.toInt() ?? 0;
      final cloudImage = userImage.isEmpty ? 'images/711128.png' : userImage;
      // The cloud row never stores device file paths, so a locally picked
      // photo must survive sync instead of being reset to the default.
      final localIsDevicePhoto =
          _account.image.isNotEmpty && !_account.image.startsWith('images/');
      if (!(cloudImage == 'images/711128.png' && localIsDevicePhoto)) {
        _account.image = cloudImage;
      }

      // The server reserves one community alias per account (identity
      // trigger); adopting it here keeps the member's public identity
      // stable across devices and reinstalls.
      final cloudAlias = userData['community_alias']?.toString().trim() ?? '';
      if (cloudAlias.isNotEmpty) {
        final aliasPrefs = await _prefs;
        await aliasPrefs.setString('community_alias', cloudAlias);
      }

      _queue.observeCloudVersions(snapshot.logs);
      _queue.observeCloudVersions(snapshot.schedules);
      _queue.observeCloudVersions(snapshot.recoverySessions);
      _queue.observeCloudVersions(snapshot.medicationEvents);
      _queue.observeCloudVersions(snapshot.motionSessions);
      final waiting = _queue.engine.pendingCount;
      final motionComplete = await _motion.mergeFromAccount(
        snapshot.motionSessions,
        owner: uid,
      );
      if (!isCurrent()) return false;
      if (_queue.engine.pendingCount > waiting) {
        await replayPendingMutations();
        if (!isCurrent()) return false;
      }

      // The other lists are complete, because the backend service throws when
      // it cannot read every row.
      historyMayBeTruncated = !motionComplete;

      final versions = <String, DateTime?>{
        for (final (type, rows) in [
          (SyncEntityType.log, snapshot.logs),
          (SyncEntityType.schedule, snapshot.schedules),
          (SyncEntityType.recoverySession, snapshot.recoverySessions),
          (SyncEntityType.medicationEvent, snapshot.medicationEvents),
        ])
          for (final row in rows)
            '${type.name}:${row['id']}': doseTime(row, 'client_updated_at'),
      };
      final customSymptoms = <String>{};
      final shown = <String>{
        for (final id in _records.logIDs) '${SyncEntityType.log.name}:$id',
        for (final id in _records.scheduleIDs)
          '${SyncEntityType.schedule.name}:$id',
        for (final session in _practice.recoverySessions)
          '${SyncEntityType.recoverySession.name}:${session['id']}',
        for (final event in _records.medicationEvents)
          '${SyncEntityType.medicationEvent.name}:${event['id']}',
      };
      final refused = <SyncMutation>[
        for (final change in _queue.engine.deadLetteredMutations)
          if (shown.contains(change.entityKey) &&
              !versions.containsKey(change.entityKey))
            change,
      ];

      _records.log.clear();
      _records.logIDs.clear();
      for (final logEntry in snapshot.logs) {
        final parsedData = _decodeDataField(logEntry['data']);
        if (parsedData[ChangeQueue.symptomNameField] case final String name) {
          customSymptoms.add(name);
        }
        _records.log.add(
          SymptomRow.of(
            time: (logEntry['event_time'] ?? parsedData['time'] ?? '')
                .toString(),
            symptom:
                (logEntry['symptom'] ??
                        parsedData['symptom'] ??
                        logEntry['title'] ??
                        '')
                    .toString(),
            severity: (logEntry['severity'] ?? parsedData['severity'] ?? '')
                .toString(),
          ),
        );
        _records.logIDs.add((logEntry['id'] ?? '').toString());
      }
      _records.sortTime();

      _records.schedule.clear();
      _records.scheduleIDs.clear();
      for (final scheduleEntry in snapshot.schedules) {
        final parsedData = _decodeDataField(scheduleEntry['data']);
        _records.schedule.add(
          MedicationRow.of(
            name: (parsedData['name'] ?? scheduleEntry['title'] ?? '')
                .toString(),
            details: (scheduleEntry['details'] ?? parsedData['details'] ?? '')
                .toString(),
            days: (scheduleEntry['days'] ?? parsedData['days'] ?? '')
                .toString(),
            times: (parsedData['times'] ?? '').toString(),
          ),
        );
        _records.scheduleIDs.add((scheduleEntry['id'] ?? '').toString());
      }

      _practice.recoverySessions
        ..clear()
        ..addAll(
          snapshot.recoverySessions
              .map(_practice.normalizedRecoverySession)
              .whereType<Map<String, dynamic>>(),
        );
      _practice.exerNum = _practice.totalRecoverySessions;

      final doses = keepLocalDoseTimes(
        snapshot.medicationEvents,
        _records.medicationEvents,
      );
      _records.medicationEvents
        ..clear()
        ..addAll(doses);

      _records.applyChanges(
        pending: _queue.engine.pendingMutations,
        refused: refused,
        changes: changes.values,
        versions: versions,
      );
      _records.invalidateAnalytics();
      await persist();
      if (!isCurrent()) return false;
      await _addSymptomNames(customSymptoms);
      if (!isCurrent()) return false;
      accountCopyIsComplete = !historyMayBeTruncated && !localPersistenceFailed;
      if (_queue.engine.pendingCount == 0) {
        await _status.markSuccess('Synced successfully');
      } else {
        await _status.markPending(
          '${_queue.engine.pendingCount} changes pending',
        );
      }
      _notify();
      _logger.info('User data loaded from cloud successfully');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error loading user', e, stackTrace);
      await _status.markFailure('Sync failed - using local cache');
      return false;
    } finally {
      _queue.engine.stopRecording(changes);
    }
  }

  Map<String, dynamic> _decodeDataField(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Keep empty map when persisted payload is malformed.
      }
    }
    return <String, dynamic>{};
  }

  /// Adds the custom symptoms of the loaded entries to the ones here. Signing
  /// out removes the names, and without them an entry such as "Hand cramps:
  /// left hand" reads as one long note.
  Future<void> _addSymptomNames(Set<String> names) async {
    final store = CustomSymptomStore.shared;
    final known = <String>{for (final name in store.known) name.toLowerCase()};
    final missing = <String>[
      for (final name in names)
        if (!known.contains(name.toLowerCase())) name,
    ];
    if (missing.isEmpty) return;
    try {
      await store.restore(missing);
    } catch (error, stackTrace) {
      _logger.warning('Custom symptoms were not stored', error, stackTrace);
    }
  }

  Future<bool> syncNow({bool includeCommunity = true}) async {
    if (_isSyncInProgress) return false;

    _isSyncInProgress = true;
    _notify();

    try {
      if (!_cloud.isEnabled) {
        await _status.markFailure('Cloud unavailable');
        return false;
      }
      await _settleAccountDeletion();
      if (_account.backupOwner == null) {
        await _status.markPending(
          '${_queue.engine.pendingCount} changes pending',
        );
        return false;
      }

      final userLoaded = await loadUser();
      if (!userLoaded) {
        await _status.markFailure('Sync failed');
        return false;
      }

      if (includeCommunity) {
        await _community.loadCommunityPosts(limit: 100);
      }

      await persist();
      // loadUser may have left mutations queued (for example a replay batch
      // the server rejected); reporting success then would hide unsynced
      // health data behind a green banner.
      if (_queue.engine.pendingCount > 0) {
        await _status.markPending(
          '${_queue.engine.pendingCount} changes pending',
        );
        return false;
      }
      await _status.markSuccess('Synced successfully');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Manual sync failed', e, stackTrace);
      await _status.markFailure('Sync failed');
      return false;
    } finally {
      _isSyncInProgress = false;
      _notify();
    }
  }

  /// Queues each record of this device that has no change in the queue yet, so
  /// that an account receives it. An account that already has a version of the
  /// record keeps its own, because these have the oldest time. A record whose
  /// last change was refused is newer than that, and replaces the refused one.
  Future<void> queueUnqueuedRecords() async {
    void fillIds(List<String> ids, int length) {
      while (ids.length < length) {
        ids.add('');
      }
      for (var i = 0; i < length; i += 1) {
        if (ids[i].trim().isEmpty) ids[i] = _uuid.v4();
      }
    }

    fillIds(_records.logIDs, _records.log.length);
    fillIds(_records.scheduleIDs, _records.schedule.length);
    final queued = <String>{
      for (final mutation in _queue.engine.pendingMutations) mutation.entityKey,
    };
    final refused = <String>{
      for (final mutation in _queue.engine.deadLetteredMutations)
        mutation.entityKey,
    };
    final snapshot = _records.toSnapshot();
    final all = <(SyncEntityType, List<Map<String, dynamic>>)>[
      (SyncEntityType.log, snapshot['logs']),
      (SyncEntityType.schedule, snapshot['schedules']),
      (SyncEntityType.recoverySession, _practice.recoverySessions),
      (
        SyncEntityType.medicationEvent,
        [
          for (final event in _records.medicationEvents)
            storedDoseFields(event),
        ],
      ),
    ];
    await _queue.engine.enqueueAll(<SyncMutation>[
      for (final (type, records) in all)
        for (final record in records)
          if (record['id'] case final String id
              when id.isNotEmpty && !queued.contains('${type.name}:$id'))
            _queue.upsert(
              type,
              id,
              Map<String, dynamic>.from(record),
              at: refused.contains('${type.name}:$id')
                  ? null
                  : DateTime.utc(2000),
            ),
    ]);
  }

  /// Whether there is something to show without the account.
  bool get _hasCachedData =>
      hasHydratedLocalCache ||
      _records.log.isNotEmpty ||
      _records.schedule.isNotEmpty ||
      _account.name != '[Name]';

  // Restore of a backup file.

  /// The records on this device, for a comparison with a backup file.
  DeviceRecords deviceRecords({
    String? accountId,
    bool Function(String id, DateTime completedAt)? isMotionDeleted,
  }) {
    final snapshot = _records.toSnapshot();
    final symptoms = CustomSymptomStore.shared;
    return DeviceRecords(
      records: <RecordKind, List<Map<String, dynamic>>>{
        RecordKind.symptoms: snapshot['logs'],
        RecordKind.medications: snapshot['schedules'],
        RecordKind.doses: _records.medicationEvents,
        RecordKind.practice: _practice.recoverySessions,
        RecordKind.motion: <Map<String, dynamic>>[
          for (final entry in MotionSessionHistory.shared.entries)
            <String, dynamic>{
              'id': entry.id,
              'routine_id': entry.routineId,
              'completed_at': entry.completedAt.toIso8601String(),
            },
        ],
      },
      accountId: accountId,
      accountEmail: _account.email == '[Email]' ? null : _account.email,
      isGuest: _account.isGuest,
      hasName: _account.hasPersonalName,
      hasAge: _account.age > 0,
      // On a profile without a stored mode, an address means an account.
      hasEmail:
          _account.email != '[Email]' ||
          (_account.mode == null && _cloud.isConfigured),
      weeklyGoals: (
        speech: _practice.weeklySpeechExerciseGoal,
        physical: _practice.weeklyPhysicalExerciseGoal,
      ),
      customSymptoms: symptoms.names,
      motionCapacity: MotionSessionHistory.maximumEntries,
      isMotionDeleted: isMotionDeleted ?? (_, _) => false,
    );
  }

  /// Adds the records of a backup file to the ones on this device.
  ///
  /// Every store gets the new records or none does, also when the app stops in
  /// between. Returns what was added, or null when nothing was.
  Future<RestorePlan?> restoreBackup(RestorePreview preview) async {
    final done = Completer<void>();
    final RestorePlan plan;
    try {
      plan = await _queue.engine.exclusively((enqueueAll) async {
        // A write that hangs is abandoned here as in [persist]. The
        // new generation keeps it from landing later.
        await _persistTail.timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
        _restoreRunning = done.future;
        _persistGeneration += 1;
        return _storeRestore(preview, enqueueAll);
      });
    } catch (error, stackTrace) {
      _logger.error('Backup restore failed', error, stackTrace);
      return null;
    } finally {
      _restoreRunning = null;
      done.complete();
    }
    if (plan.changesAnything) {
      if (plan.added[RecordKind.medications]!.isNotEmpty) {
        unawaited(syncMedicationReminders());
      }
      await _status.markPending('Backup restored locally');
      unawaited(syncPendingMutations());
      _notify();
    }
    return plan;
  }

  Future<RestorePlan> _storeRestore(
    RestorePreview preview,
    EnqueueAll enqueueAll,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    // The records may have changed since the person saw the preview.
    final plan = planRestore(
      preview.plan.file,
      deviceRecords(
        accountId: preview.accountId,
        isMotionDeleted: preview.isMotionDeleted,
      ),
    );
    if (!plan.changesAnything) return plan;
    if (_account.isGuest && await _account.getUID() == null) {
      await _account.setUID(preview.accountId!);
    }

    final deleted = <String>{
      for (final mutation in _queue.engine.pendingMutations)
        if (mutation.operation == SyncMutationOperation.delete)
          mutation.entityKey,
    };
    // Without a comparison, the account can hold a newer version of a record.
    // The time of the export then lets that version win.
    var exported = plan.file.exportedAt?.toUtc() ?? DateTime.utc(2000);
    if (exported.isAfter(DateTime.now())) exported = DateTime.now().toUtc();
    SyncMutation upsert(
      SyncEntityType type,
      String id,
      Map<String, dynamic> payload,
    ) {
      final isNew =
          preview.isComparedWithAccount || deleted.contains('${type.name}:$id');
      if (!isNew) exported = exported.add(const Duration(microseconds: 1));
      return _queue.upsert(type, id, payload, at: isNew ? null : exported);
    }

    final records = plan.added;
    final motion = <MotionSessionRecord>[
      for (final record in records[RecordKind.motion]!)
        MotionSessionRecord.fromJson(record),
    ];
    final sessions = <Map<String, dynamic>>[
      for (final record in records[RecordKind.practice]!)
        // This also gives an early record the title of its video.
        ?_practice.normalizedRecoverySession(<String, dynamic>{
          ...record,
          if (record['title'] == '') 'title': null,
        }),
    ];
    final doses = <Map<String, dynamic>>[];
    final mutations = <SyncMutation>[
      for (final record in records[RecordKind.symptoms]!)
        upsert(SyncEntityType.log, record['id'], <String, dynamic>{
          for (final field in const ['time', 'symptom', 'severity'])
            field: record[field],
        }),
      for (final record in records[RecordKind.medications]!)
        upsert(SyncEntityType.schedule, record['id'], <String, dynamic>{
          for (final field in const ['name', 'details', 'days', 'times'])
            field: record[field],
        }),
      for (final session in sessions)
        upsert(SyncEntityType.recoverySession, session['id'], session),
    ];
    for (final record in records[RecordKind.doses]!) {
      final mutation = upsert(
        SyncEntityType.medicationEvent,
        record['id'],
        storedDoseFields(record),
      );
      mutations.add(mutation);
      doses.add(<String, dynamic>{
        ...mutation.payload,
        'client_updated_at': mutation.clientUpdatedAt.toIso8601String(),
      });
    }
    for (final record in motion) {
      if (await _motion.payloadFor(record) case final payload?) {
        mutations.add(upsert(SyncEntityType.motionSession, record.id, payload));
      }
    }

    final snapshot = _records.toSnapshot();
    (snapshot['logs'] as List).addAll(records[RecordKind.symptoms]!);
    (snapshot['schedules'] as List).addAll(records[RecordKind.medications]!);
    (snapshot['medication_events'] as List).addAll(doses);
    final progress = snapshot['recovery_progress'] as Map<String, dynamic>;
    (progress['sessions'] as List).addAll(sessions);
    final speechGoal = plan.usesGoals ? plan.file.weeklySpeechGoal : null;
    final physicalGoal = plan.usesGoals ? plan.file.weeklyPhysicalGoal : null;
    if (speechGoal != null) progress['weekly_speech_goal'] = speechGoal;
    if (physicalGoal != null) progress['weekly_physical_goal'] = physicalGoal;
    final profile = snapshot['profile'] as Map<String, dynamic>;
    if (plan.name != null) profile['name'] = plan.name;
    if (plan.age != null) profile['age'] = plan.age;
    if (plan.email != null) profile['email'] = plan.email;

    final prefs = await _prefs;
    final guard = RestoreGuard(prefs);
    final symptoms = CustomSymptomStore.shared;
    final changesSymptoms =
        plan.customSymptoms.isNotEmpty || plan.formerSymptoms.isNotEmpty;
    try {
      await guard.begin(const <String>[
        localCacheKey,
        SharedPreferencesMutationJournalStore.defaultStorageKey,
        CustomSymptomStore.storageKey,
        MotionSessionHistory.storageKey,
      ]);
      if (motion.isNotEmpty) await history.mergeFromCloud(motion);
      if (changesSymptoms) {
        await symptoms.restore(
          plan.customSymptoms,
          removed: plan.formerSymptoms,
        );
      }
      final sealed = await _cacheStore.seal(jsonEncode(snapshot));
      if (!await prefs.setString(localCacheKey, sealed)) {
        throw StateError('The restored records were not stored');
      }
      await enqueueAll(mutations, commit: guard.commit);
    } catch (_) {
      try {
        await guard.rollBack();
        if (motion.isNotEmpty) await history.load();
        if (changesSymptoms) await symptoms.load();
      } catch (error, stackTrace) {
        _logger.error('The restore was not undone', error, stackTrace);
      }
      rethrow;
    }

    // Everything is stored now. The lists in memory follow in one step.
    if (speechGoal != null) _practice.weeklySpeechExerciseGoal = speechGoal;
    if (physicalGoal != null) {
      _practice.weeklyPhysicalExerciseGoal = physicalGoal;
    }
    _account.name = plan.name ?? _account.name;
    _account.age = plan.age ?? _account.age;
    _account.email = plan.email ?? _account.email;
    hasHydratedLocalCache = true;
    // A result that is back must not be removed as deleted later.
    _motion.deletedLocally.removeAll(motion.map((record) => record.id));
    _records.applyChanges(pending: _queue.engine.pendingMutations);
    return plan;
  }

  /// Sets the reminders again after a change of the schedule. The result is
  /// in [MedicationReminderService.status].
  Future<void> syncMedicationReminders() =>
      MedicationReminderService().syncFromSchedule(_records.schedule);

  /// Keeps a load or a write that began before now from storing records of
  /// the person who used this device.
  void endAccountUse() {
    _account.epoch += 1;
    _persistGeneration += 1;
    historyMayBeTruncated = false;
  }
}
