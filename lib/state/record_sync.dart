import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:parkiwell/legal/legal_acceptance.dart';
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
import 'package:parkiwell/services/medication_schedule.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/open_work.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:parkiwell/services/set_aside.dart';
import 'package:parkiwell/utils/words.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'account_state.dart';
import 'change_queue.dart';
import 'community_store.dart';
import 'health_records.dart';
import 'motion_backup.dart';
import 'practice_log.dart';
import 'sync_status.dart';

/// What stayed on an earlier phone when the person moved to this one.
enum LeftBehind {
  /// Every record of a guest.
  records,

  /// The changes of a member that were not in the account yet.
  changes,
}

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
    required SetAside setAside,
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
       _setAside = setAside,
       _status = status,
       _motion = motion,
       _community = community,
       _settleAccountDeletion = settleAccountDeletion,
       _notify = notify {
    _work.addListener(() {
      if (_refreshIsDue && !_work.isOpen) unawaited(refreshIfStale());
    });
  }

  static const String localCacheKey = 'parkiwell_local_cache_v1';

  final CloudBackendService _cloud;
  final Future<SharedPreferences> _prefs;
  final EncryptedCacheStore _cacheStore;
  final AccountState _account;
  final HealthRecords _records;
  final PracticeLog _practice;
  final ChangeQueue _queue;
  final SetAside _setAside;
  final SyncStatus _status;
  final MotionBackup _motion;
  final CommunityStore _community;

  final OpenWork _work = OpenWork.shared;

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

  /// Reads the caches of this device into memory.
  Future<void> hydrate() async {
    await _hydrateRecords();
    await _community.hydrateCache();
  }

  Future<void> _hydrateRecords() async {
    try {
      final prefs = await _prefs;
      if (prefs.getStringList(loadedKey) case [final uid, final at]) {
        final time = DateTime.tryParse(at);
        if (time != null) _loaded = (uid: uid, at: time);
      }
      await _noteLeftBehind(prefs);
      final raw = prefs.getString(localCacheKey);
      if (raw == null || raw.isEmpty) return;
      _unreadCache = raw;
      final wasPlaintext = !raw.startsWith(EncryptedCacheStore.payloadPrefix);
      final opened = await _cacheStore.open(raw);
      if (opened == null) {
        if (_cacheStore.keystoreUnavailable) {
          // The key exists and cannot be read right now.
          localPersistenceFailed = true;
          await _secureCache();
        } else {
          // Nothing can open this text anymore.
          _unreadCache = null;
        }
        return;
      }
      final decoded = jsonDecode(opened);
      if (decoded is! Map<String, dynamic>) return;
      _records.applySnapshot(decoded);
      if (decoded['versions'] case final Map<String, dynamic> versions) {
        for (final MapEntry(:key, :value) in versions.entries) {
          final at = DateTime.tryParse('$value');
          if (at == null) continue;
          _queue.versions[key] = at;
          _queue.observeTimestamp(at);
        }
      }
      // Snapshots of earlier versions carried community content inline. It has
      // a key of its own now.
      if (decoded.containsKey('community_posts')) {
        _community.applySnapshot(decoded);
      }
      _unreadCache = null;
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

  /// The records in memory in the form of the cache, with the time of the last
  /// change of each. Earlier versions of the app ignore the times.
  Map<String, dynamic> _snapshot() {
    final snapshot = _records.toSnapshot();
    return <String, dynamic>{
      ...snapshot,
      'versions': <String, String>{
        for (final (type, ids) in [
          (SyncEntityType.log, _records.logIDs),
          (SyncEntityType.schedule, _records.scheduleIDs),
          (
            SyncEntityType.recoverySession,
            _practice.recoverySessions.map((session) => session['id']),
          ),
        ])
          for (final id in ids)
            if (_queue.versions['${type.name}:$id'] case final at?)
              '${type.name}:$id': at.toIso8601String(),
      },
    };
  }

  /// Puts the waiting changes of the queue into the lists. They are newer than
  /// the cache.
  void applyQueue() {
    final pending = _queue.engine.pendingMutations;
    _records.applyChanges(pending: pending);
    _queue.noteVersions(pending);
  }

  static const String leftBehindKey = 'parkiwell_left_behind_v1';

  /// What the person should be told about their earlier phone, or null. It is
  /// stored, because the first new record replaces the text it is known from.
  final ValueNotifier<LeftBehind?> leftBehind = ValueNotifier(null);

  /// Finds sealed texts without their key, which is what a move to a new phone
  /// leaves. An empty app would otherwise explain nothing.
  Future<void> _noteLeftBehind(SharedPreferences prefs) async {
    leftBehind.value = LeftBehind.values
        .asNameMap()[prefs.getString(leftBehindKey)];
    if (leftBehind.value != null || !_account.hasProfile) return;
    // The records of a member are in the account, except what still waits.
    final (key, found) = _account.isMember
        ? (
            SharedPreferencesMutationJournalStore.defaultStorageKey,
            LeftBehind.changes,
          )
        : (localCacheKey, LeftBehind.records);
    final isSealed =
        prefs.getString(key)?.startsWith(EncryptedCacheStore.payloadPrefix) ??
        false;
    if (!isSealed || !await _cacheStore.isKeyMissing()) return;
    leftBehind.value = found;
    await prefs.setString(leftBehindKey, found.name);
  }

  Future<void> dismissLeftBehind() async {
    leftBehind.value = null;
    await (await _prefs).remove(leftBehindKey);
  }

  /// The stored cache while its records are neither in memory nor set aside.
  /// Nothing may replace it before one of the two.
  String? _unreadCache;

  Future<void> _secureCache() async {
    if (_unreadCache case final raw?) {
      await _setAside.keep(SetAside.cachesKey, raw);
      _unreadCache = null;
    }
  }

  /// True while earlier records or changes cannot be opened. What they hold is
  /// not known, so no backup is complete and signing out can destroy them.
  bool get hasUnopenedRecords => _setAside.hasAny || _unreadCache != null;

  /// Adds what was set aside to the records and to the queue, as far as it can
  /// be opened now. The device often gives out the key a moment later.
  Future<void> recoverSetAside() =>
      _recovery ??= _recoverSetAside().whenComplete(() => _recovery = null);

  Future<void>? _recovery;

  Future<void> _recoverSetAside() async {
    final removals = _account.removals;
    bool isCurrent() => removals == _account.removals;
    await _community.readUnopened();
    await _setAside.load();
    if (!_setAside.hasAny) return;
    // The deletions are forgotten with the last text.
    final deleted = await _setAside.deletedRecords();
    await _setAside.open(SetAside.journalsKey, (text) async {
      if (!isCurrent()) return false;
      await _queue.engine.mergeEncoded(text, except: deleted);
      return true;
    });
    if (!isCurrent()) return;
    for (final mutation in _queue.engine.pendingMutations) {
      _queue.observeTimestamp(mutation.clientUpdatedAt);
      if (mutation.operation == SyncMutationOperation.delete) {
        deleted.add(mutation.entityKey);
      }
    }
    applyQueue();
    await _setAside.open(
      SetAside.cachesKey,
      (text) async => isCurrent() && await _addEarlierCache(text, deleted),
    );
    if (!isCurrent()) return;
    await CustomSymptomStore.shared.openSetAside();
    if (!isCurrent()) return;
    await _setAside.load();
    await persist();
    _notify();
  }

  /// Adds the records of an earlier cache, except those in [deleted].
  Future<bool> _addEarlierCache(String text, Set<String> deleted) async {
    final snapshot = jsonDecode(text) as Map<String, dynamic>;
    for (final (records, type) in [
      (snapshot['logs'], SyncEntityType.log),
      (snapshot['schedules'], SyncEntityType.schedule),
      (snapshot['medication_events'], SyncEntityType.medicationEvent),
      (
        (snapshot['recovery_progress'] as Map?)?['sessions'],
        SyncEntityType.recoverySession,
      ),
    ]) {
      (records as List?)?.removeWhere(
        (record) =>
            record is Map && deleted.contains('${type.name}:${record['id']}'),
      );
    }
    final BackupContents file;
    try {
      file = parseBackup(
        jsonEncode(<String, dynamic>{
          'backup_version': 1,
          // Without a time, any version in the account wins.
          if (_account.isGuest) 'exported_at': snapshot['cached_at'],
          'snapshot': snapshot,
        }),
      );
    } on BackupException catch (error, stackTrace) {
      _logger.error('An earlier cache has no records', error, stackTrace);
      return true;
    }
    final preview = RestorePreview(
      // Nobody sees this plan, so it must not leave anything out.
      plan: planRestore(file, deviceRecords(), leftOut: const {}),
      isComparedWithAccount: _account.isGuest,
    );
    return await restoreBackup(preview) != null;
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
    _persists += 1;
    unawaited(next.whenComplete(() => _persists -= 1));
    return next;
  }

  int _persists = 0;

  /// True while a change of the person is on its way to the storage of this
  /// device.
  bool get isSaving => _persists > 0 || _queue.engine.isWriting;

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
      await RestoreGuard.finishRollBack();
      await _secureCache();
      final prefs = await _prefs;
      final sealed = await _cacheStore.seal(jsonEncode(_snapshot()));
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

  /// How many old Motion Coach results the last [loadUser] could not copy,
  /// because this device keeps a limited number. It is 0 when anything else is
  /// missing here too.
  int resultsLeftOut = 0;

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
        '${counted(deadLettered, 'change')} could not be synced',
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
    await recoverSetAside();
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

    final mayAsk = _account.backupOwner != null || _account.deletion != null;
    await replayPendingMutations();
    // Without an account that may be asked, nothing has changed.
    if (mayAsk) _notify();
    return _queue.engine.pendingCount == 0 &&
        !_motion.hasSweepPending(await _prefs);
  }

  /// True only when the last [loadUser] call reached the cloud and the
  /// profile row was definitively absent. Transient failures leave this
  /// false so boot logic never discards a stored user ID on a flaky call.
  bool profileConfirmedAbsent = false;

  /// Age at which the app reads the account again by itself.
  static const Duration staleAfter = Duration(minutes: 5);

  /// Replaced in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// The account whose rows were stored on this device last, and when. A new
  /// start of the app reads it, because opening the app twice in a few minutes
  /// must not download every record twice.
  static const String loadedKey = 'parkiwell_account_loaded_v1';
  ({String uid, DateTime at})? _loaded;

  Future<void> _noteLoaded(String uid) async {
    final loaded = _loaded = (uid: uid, at: clock());
    final prefs = await _prefs;
    // The person can have signed out meanwhile.
    if (!identical(loaded, _loaded)) return;
    await prefs.setStringList(loadedKey, <String>[
      loaded.uid,
      loaded.at.toIso8601String(),
    ]);
  }

  Future<void> _forgetLoaded() async {
    _loaded = null;
    await (await _prefs).remove(loadedKey);
  }

  /// When this device last stored what the account in use has, or null.
  DateTime? get accountCheckedAt =>
      _loaded?.uid == _account.loadOwner ? _loaded?.at : null;

  /// True when the records here came from the account in use less than
  /// [staleAfter] ago.
  bool get isAccountFresh {
    final loaded = _loaded;
    return loaded != null &&
        loaded.uid == _account.loadOwner &&
        !_account.isAccountGone &&
        hasHydratedLocalCache &&
        // The clock can have been set back, so the distance counts.
        clock().difference(loaded.at).abs() < staleAfter;
  }

  /// True when the account should be read once the person has finished what
  /// they are doing.
  bool _refreshIsDue = false;

  /// Brings in what another device recorded, for the return to the app and for
  /// a new connection.
  ///
  /// It never changes the lists under an open form, sheet, or camera session,
  /// or while the person touches the screen or saves something.
  Future<void> refreshIfStale() async {
    _refreshIsDue = false;
    if (_account.loadOwner == null ||
        !_status.isOnline ||
        isAccountFresh ||
        _accountLoad != null) {
      return;
    }
    if (_work.isOpen) {
      _refreshIsDue = true;
      return;
    }
    await _load(isInBackground: true);
  }

  /// How often a device that stays open reads the account.
  static const Duration openInterval = Duration(minutes: 15);

  /// When the last load of this start of the app began, also one that failed.
  DateTime? _lastAttempt;

  /// Like [refreshIfStale], for a call every minute. It asks at most once in
  /// [openInterval], also when the server does not answer.
  Future<void> refreshWhileOpen() async {
    final last = _lastAttempt ?? accountCheckedAt;
    if (last != null && clock().difference(last).abs() < openInterval) return;
    await refreshIfStale();
  }

  /// Waits until the rows can replace the lists without moving a page under a
  /// finger. Returns false when the person has begun something meanwhile. The
  /// account is then read again after that.
  Future<bool> _mayReplaceLists(_AccountLoad load) async {
    while (load.isInBackground) {
      if (_work.isOpen) {
        _refreshIsDue = true;
        return false;
      }
      if (!_work.isTouched && !isSaving) return true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return true;
  }

  Future<bool> loadUser() => _load(isInBackground: false);

  Future<bool> _load({required bool isInBackground}) async {
    final key = '${_account.epoch}:${_account.backupOwner}';
    while (true) {
      final running = _accountLoad;
      if (running == null) break;
      if (running.key == key) {
        if (!isInBackground) running.isInBackground = false;
        return running.result;
      }
      // It belongs to an account that is not in use anymore.
      await running.result;
      if (identical(_accountLoad, running)) _accountLoad = null;
    }
    _lastAttempt = clock();
    final load = _accountLoad = _AccountLoad(key, isInBackground);
    load.result = _loadUser(load);
    try {
      return await load.result;
    } finally {
      if (identical(_accountLoad, load)) _accountLoad = null;
    }
  }

  /// The load in progress. A second call for the same account shares it.
  _AccountLoad? _accountLoad;

  Future<bool> _loadUser(_AccountLoad load) async {
    profileConfirmedAbsent = false;
    accountCopyIsComplete = false;
    resultsLeftOut = 0;
    // A record can be saved and sent while the rows arrive, and is then
    // missing from rows that were read before it.
    Map<String, SyncMutation>? changes;
    try {
      await recoverSetAside();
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

      final uid = _account.loadOwner;
      if (uid == null) {
        _logger.debug('No account to load');
        return false;
      }

      final epoch = _account.epoch;
      if (_account.isAccountGone) {
        // The account can have a profile row again, after a sign-in on another
        // device. Its lists are then empty, so the records here must be in the
        // queue before those replace them.
        await queueUnqueuedRecords();
        if (epoch != _account.epoch) return false;
        await _account.ensureCloudUserRecord(uid);
      }
      final String? expectedOwner = _account.backupOwner;
      bool isCurrent() =>
          epoch == _account.epoch &&
          _account.loadOwner == uid &&
          _account.backupOwner == expectedOwner;
      await replayPendingMutations();
      // The server can accept a change without keeping it, when the record was
      // deleted elsewhere later. The rows decide about every change that it
      // accepted before they are read.
      await _queue.engine.whenIdle();
      if (_account.isAccountGone) _notify();
      if (!isCurrent()) return false;
      changes = _queue.engine.startRecording();
      final since = _account.rowConfirmations;
      final snapshot = await _healthSyncCoordinator.loadParallel(
        user: () => _cloud.getUser(uid),
        logs: () => _cloud.getLogs(uid),
        schedules: () => _cloud.getSchedules(uid),
        recoverySessions: () => _cloud.getRecoverySessions(uid),
        medicationEvents: () => _cloud.getMedicationEvents(uid),
        motionSessions: () => _cloud.getMotionSessions(uid),
      );
      if (!isCurrent()) return false;
      // The account can be deleted while its rows are read, and empty lists
      // would then replace the records here. Its profile goes in the same
      // step as its rows, so lists that were read before a profile that is
      // still there are complete.
      final userData = snapshot.user == null ? null : await _cloud.getUser(uid);
      if (!isCurrent()) return false;
      if (userData == null) {
        // A sign-in can have made the row after this was asked.
        if (since != _account.rowConfirmations) return false;
        // getUser throws without an answer or a session, so the row does not
        // exist.
        profileConfirmedAbsent = true;
        await _account.noteProfileRow(uid, exists: false);
        _logger.debug('User not found in cloud database');
        _notify();
        await _status.markFailure('Cloud user profile not found');
        return false;
      }

      final userName = userData['name']?.toString().trim() ?? '';
      final userEmail = userData['email']?.toString().trim() ?? '';
      final userImage = userData['profile_image']?.toString().trim() ?? '';

      _account.name = userName.isEmpty ? '[Name]' : userName;
      _account.email = userEmail.isEmpty ? '[Email]' : userEmail;
      _account.age = (userData['age'] as num?)?.toInt() ?? 0;
      final cloudImage = userImage.isEmpty
          ? AccountState.defaultImage
          : userImage;
      if (!_account.hasDevicePhoto) _account.image = cloudImage;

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
      if (!await _mayReplaceLists(load) || !isCurrent()) return false;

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
        final record = _medicationOf(scheduleEntry);
        _records.schedule.add(MedicationRow.fromRecord(record));
        _records.scheduleIDs.add(record['id'] as String);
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
      _queue.versions
        ..clear()
        ..addAll({
          for (final MapEntry(:key, :value) in versions.entries) key: ?value,
        });
      _queue.noteVersions([
        ...changes.values,
        ..._queue.engine.pendingMutations,
      ]);
      _records.invalidateAnalytics();
      await persist();
      if (!isCurrent()) return false;
      hasHydratedLocalCache = true;
      if (!localPersistenceFailed) await _noteLoaded(uid);
      if (!isCurrent()) return false;
      await _addSymptomNames(customSymptoms);
      if (!isCurrent()) return false;
      accountCopyIsComplete = !historyMayBeTruncated && !localPersistenceFailed;
      if (!localPersistenceFailed) resultsLeftOut = _motion.resultsLeftOut;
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
      if (changes != null) _queue.engine.stopRecording(changes);
    }
  }

  static Map<String, dynamic> _decodeDataField(dynamic value) {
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

  /// Backs up now, for a person who asked for it. Returns whether the account
  /// has every change.
  Future<bool> backUpNow() async {
    try {
      // Refused changes go back in the queue, or the backup skips them.
      await retryDeadLetteredMutations();
      return await syncNow();
    } on Object catch (error, stackTrace) {
      // The queue could not be written, and is what it was before.
      _logger.warning('The backup could not start', error, stackTrace);
      return false;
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
      if (_account.loadOwner == null ||
          !LegalAcceptance.shared.allowsAccountStorage) {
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

      // The load has stored the records, unless the device refused them.
      if (localPersistenceFailed) await persist();
      // Records that cannot be opened yet may hold changes that no backup has.
      if (_setAside.hasAny) return false;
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
  /// that an account receives it. Each one has the time of its last change, so
  /// an account that already has the record keeps the newer version. Without a
  /// known time the version in the account wins. A record whose last change was
  /// refused is newer than that, and replaces the refused one.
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
      (SyncEntityType.medicationEvent, _records.medicationEvents),
    ];
    await _queue.engine.enqueueAll(<SyncMutation>[
      for (final (type, records) in all)
        for (final record in records)
          if (record['id'] case final String id
              when id.isNotEmpty && !queued.contains('${type.name}:$id'))
            _queue.upsert(
              type,
              id,
              type == SyncEntityType.medicationEvent
                  ? storedDoseFields(record)
                  : Map<String, dynamic>.from(record),
              at: refused.contains('${type.name}:$id')
                  ? null
                  : _queue.versions['${type.name}:$id'] ??
                        doseTime(record, 'client_updated_at') ??
                        DateTime.utc(2000),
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
      idsFrom: _account.isGuest ? _account.leftAccount : null,
      isGuest: _account.isGuest,
      hasName: _account.hasPersonalName,
      hasAge: _account.age > 0,
      hasEmail: _account.email != '[Email]',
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
    final RestorePlan plan;
    try {
      plan = await _changeStores(
        (enqueueAll, check) => _storeRestore(preview, enqueueAll, check),
      );
    } catch (error, stackTrace) {
      _logger.error('Backup restore failed', error, stackTrace);
      return null;
    }
    if (plan.changesAnything) {
      if (leftBehind.value != null && plan.addedRecords > 0) {
        await dismissLeftBehind();
      }
      if (plan.added[RecordKind.medications]!.isNotEmpty) {
        unawaited(syncMedicationReminders());
      }
      await _status.markPending('Backup restored locally');
      unawaited(syncPendingMutations());
      _notify();
    }
    return plan;
  }

  /// Runs [change], which replaces several stores together, while no other
  /// write of the queue or the cache can land between its steps.
  ///
  /// [change] calls the function it receives after each await. That throws once
  /// the person of these records has signed out or erased them.
  Future<T> _changeStores<T>(
    Future<T> Function(EnqueueAll enqueueAll, void Function() check) change,
  ) async {
    final removals = _account.removals;
    void check() {
      if (removals != _account.removals) {
        throw StateError('The records were removed in the meantime');
      }
    }

    final done = Completer<void>();
    try {
      return await _queue.engine.exclusively((enqueueAll) async {
        // A write that hangs is abandoned here as in [persist]. The
        // new generation keeps it from landing later.
        await _persistTail.timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
        check();
        _restoreRunning = done.future;
        _persistGeneration += 1;
        return change(enqueueAll, check);
      });
    } finally {
      if (identical(_restoreRunning, done.future)) _restoreRunning = null;
      done.complete();
    }
  }

  /// Runs [write] so that all its changes of [keys] and of the Motion Coach
  /// history are stored or none is, also when the app stops in between. [write]
  /// must call the function it receives as its last step. [undo] brings back
  /// what is in memory.
  Future<void> _allOrNothing(
    List<String> keys, {
    required void Function() check,
    required Future<void> Function(Future<void> Function() commit) write,
    required Future<void> Function() undo,
  }) async {
    final guard = RestoreGuard(await _prefs);
    try {
      await guard.begin(keys, check: check);
      check();
      await write(guard.commit);
      check();
    } catch (_) {
      try {
        check();
      } catch (_) {
        // Signing out has removed the stored values. The copies go too.
        await guard.forget();
        rethrow;
      }
      for (final step in [guard.rollBack, undo]) {
        try {
          await step();
        } catch (error, stackTrace) {
          _logger.error('The change was not undone', error, stackTrace);
        }
      }
      rethrow;
    }
  }

  /// Gives the records new ids when they go to the account [uid] and another
  /// one may have theirs.
  ///
  /// A record that comes back to the account that gave its id has that id
  /// again: see [idInAccount]. It is then one record there, and not two.
  Future<void> renewIdsFor(String uid) async {
    if (!_account.needsNewIds) return;
    await recoverSetAside();
    await _renameIds(() {
      final from = _account.leftAccount;
      return (
        newId: (id) =>
            id.trim().isEmpty ? id : idInAccount(id, from: from, to: uid),
        joined: const {},
      );
    }, movesTo: uid);
  }

  /// Makes each medication here one with the same medication of the account
  /// [uid], so that a guest who signs in does not have it twice. Its dose
  /// records then belong to the medication of the account.
  ///
  /// Only the same content counts, and each medication of the account is used
  /// once. Two medications with one name can be two forms of a drug. The history
  /// of the schedule that reaches further back stays.
  Future<void> joinMedications(String uid) async {
    await recoverSetAside();
    if (_records.schedule.isEmpty) return;
    final rows = await _account.whileCurrent(_cloud.getSchedules(uid));
    final longer = <String, Map<String, dynamic>>{};
    await _renameIds(() {
      final here =
          _records.toSnapshot()['schedules'] as List<Map<String, dynamic>>;
      final idsHere = {for (final record in here) record['id']};
      final known = {for (final row in rows) row['id']};
      final free = [
        for (final row in rows)
          if (!idsHere.contains(row['id'])) _medicationOf(row),
      ];
      final joined = <String, String>{};
      for (final record in here) {
        if (known.contains(record['id'])) continue;
        final index = free.indexWhere(
          (other) => medicationContent(other) == medicationContent(record),
        );
        if (index < 0) continue;
        final other = free.removeAt(index);
        final id = joined[record['id'] as String] = other['id'] as String;
        final row = MedicationRow.fromRecord(record);
        if (reachesFurtherBack(row, MedicationRow.fromRecord(other))) {
          longer[id] = {
            // The dates of one medication belong together, so none of the
            // other one stays.
            for (final MapEntry(key: field, :value) in other.entries)
              if (field != 'id' && !MedicationRow.dateFields.contains(field))
                field: value,
            ...row.toPayload(),
          };
        }
      }
      return joined.isEmpty
          ? null
          : (newId: (id) => joined[id] ?? id, joined: joined.keys.toSet());
    });
    for (final MapEntry(key: id, value: payload) in longer.entries) {
      await _queue.add(
        entityType: SyncEntityType.schedule,
        entityId: id,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );
    }
  }

  /// The content of a medication from its [row] in the account. Fields that
  /// this version does not read are included.
  static Map<String, dynamic> _medicationOf(Map<String, dynamic> row) {
    final data = _decodeDataField(row['data']);
    return {
      ...data,
      'id': row['id']?.toString() ?? '',
      'name': data['name'] ?? row['title'],
      'details': row['details'] ?? data['details'],
      'days': row['days'] ?? data['days'],
    };
  }

  /// Gives the records other ids. All stores change together or none does.
  ///
  /// [plan] runs once nothing else can change the records. It returns the new
  /// id for each id, or null to change nothing. The records in `joined` get the
  /// id of one that the account has already, with everything that belongs to it,
  /// so what waits for them is dropped and the account keeps its version.
  /// [movesTo] is the account that the ids are for when every record gets a new
  /// one.
  Future<void> _renameIds(
    ({String Function(String id) newId, Set<String> joined})? Function() plan, {
    String? movesTo,
  }) => _changeStores((_, check) async {
    final names = plan();
    if (names == null) return;
    final (:newId, :joined) = names;
    final from = _account.leftAccount;
    Map<String, dynamic> renewed(Map<String, dynamic> record) => {
      ...record,
      for (final field in const ['id', 'schedule_id'])
        if (record[field] case final String id) field: newId(id),
      // A Motion Coach result in the queue has the whole record.
      if (record['record'] case final Map<String, dynamic> result)
        'record': renewed(result),
    };

    final history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    check();
    Map<String, V> renewedKeys<V>(Map<String, V> versions) => {
      for (final MapEntry(:key, :value) in versions.entries)
        if (key.split(':') case [
          final type,
          ...final rest,
        ] when !joined.contains(rest.join(':')))
          '$type:${newId(rest.join(':'))}': value,
    };

    final snapshot = _snapshot();
    snapshot['versions'] = renewedKeys(
      snapshot['versions'] as Map<String, String>,
    );
    final progress = snapshot['recovery_progress'] as Map<String, dynamic>;
    for (final (lists, key) in [
      (snapshot, 'logs'),
      (snapshot, 'schedules'),
      (snapshot, 'medication_events'),
      (progress, 'sessions'),
    ]) {
      lists[key] = [
        for (final record in lists[key] as List<Map<String, dynamic>>)
          renewed(record),
      ];
    }
    final prefs = await _prefs;
    await _allOrNothing(
      const <String>[
        localCacheKey,
        SharedPreferencesMutationJournalStore.defaultStorageKey,
        MotionSessionHistory.storageKey,
        AccountState.leftAccountKey,
      ],
      check: check,
      write: (commit) async {
        if (movesTo != null) await history.renewIds(newId);
        check();
        await _secureCache();
        final sealed = await _cacheStore.seal(jsonEncode(snapshot));
        check();
        if (!await prefs.setString(localCacheKey, sealed)) {
          throw StateError('The records with new ids were not stored');
        }
        check();
        if (movesTo != null) await _account.noteLeftAccount(movesTo);
        check();
        await _queue.engine.replaceAll(
          (mutation) => joined.contains(mutation.entityId)
              ? null
              : SyncMutation(
                  // The server remembers the ids of changes too.
                  mutationId: _uuid.v4(),
                  entityType: mutation.entityType,
                  entityId: newId(mutation.entityId),
                  operation: mutation.operation,
                  payload: renewed(mutation.payload),
                  clientUpdatedAt: mutation.clientUpdatedAt,
                  sequence: mutation.sequence,
                ),
          commit: commit,
        );
      },
      undo: () async {
        _account.leftAccount = from;
        await history.load();
      },
    );
    void renewList(List<String> ids) => ids.setAll(0, ids.map(newId).toList());
    void renewRecords(List<Map<String, dynamic>> records) =>
        records.setAll(0, records.map(renewed).toList());
    renewList(_records.logIDs);
    renewList(_records.scheduleIDs);
    renewRecords(_records.medicationEvents);
    renewRecords(_practice.recoverySessions);
    final versions = renewedKeys(_queue.versions);
    _queue.versions
      ..clear()
      ..addAll(versions);
    _records.invalidateAnalytics();
  });

  Future<RestorePlan> _storeRestore(
    RestorePreview preview,
    EnqueueAll enqueueAll,
    void Function() check,
  ) async {
    // Someone else can use this device since the comparison.
    if (preview.accountId case final id? when id != _account.userId) {
      throw StateError('The records were compared for another person');
    }
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    check();
    // The records may have changed since the person saw the preview.
    final plan = planRestore(
      preview.plan.file,
      deviceRecords(
        accountId: preview.accountId,
        isMotionDeleted: preview.isMotionDeleted,
      ),
      leftOut: preview.plan.leftOut,
    );
    if (!plan.changesAnything) return plan;
    if (preview.accountId case final id? when _account.isGuest) {
      if (await _account.getUID() == null) {
        check();
        await _account.setUID(id);
      }
      check();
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
      return _queue.upsert(
        type,
        id,
        payload,
        at: isNew ? null : exported,
        // The entries are made before the names are stored.
        symptomNames: plan.customSymptoms.followedBy(plan.formerSymptoms),
      );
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
        upsert(
          SyncEntityType.schedule,
          record['id'],
          <String, dynamic>{...record}..remove('id'),
        ),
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
    check();

    final snapshot = _snapshot();
    (snapshot['versions'] as Map<String, String>).addAll({
      for (final mutation in mutations)
        if (mutation.entityType != SyncEntityType.medicationEvent &&
            mutation.entityType != SyncEntityType.motionSession)
          mutation.entityKey: mutation.clientUpdatedAt.toIso8601String(),
    });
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
    final symptoms = CustomSymptomStore.shared;
    final changesSymptoms =
        plan.customSymptoms.isNotEmpty || plan.formerSymptoms.isNotEmpty;
    // The ids of the file now refer to this guest as the place they moved to,
    // and a later account must know that.
    final marksIds =
        _account.isGuest &&
        plan.isFromOtherAccount &&
        _account.leftAccount == null;
    await _allOrNothing(
      const <String>[
        AccountState.leftAccountKey,
        localCacheKey,
        SharedPreferencesMutationJournalStore.defaultStorageKey,
        CustomSymptomStore.storageKey,
        MotionSessionHistory.storageKey,
      ],
      check: check,
      write: (commit) async {
        if (marksIds) await _account.noteLeftAccount(preview.accountId!);
        check();
        if (motion.isNotEmpty) await history.mergeFromCloud(motion);
        check();
        if (changesSymptoms) {
          await symptoms.restore(
            plan.customSymptoms,
            removed: plan.formerSymptoms,
          );
          check();
        }
        await _secureCache();
        final sealed = await _cacheStore.seal(jsonEncode(snapshot));
        check();
        if (!await prefs.setString(localCacheKey, sealed)) {
          throw StateError('The restored records were not stored');
        }
        await enqueueAll(mutations, commit: commit);
      },
      undo: () async {
        if (marksIds) _account.leftAccount = null;
        if (motion.isNotEmpty) await history.load();
        if (changesSymptoms) await symptoms.load();
      },
    );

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
    applyQueue();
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
    unawaited(_forgetLoaded());
    _refreshIsDue = false;
  }

  /// Forgets what is known about the stored records, when they are removed.
  void forgetStored() {
    hasHydratedLocalCache = false;
    _unreadCache = null;
    leftBehind.value = null;
    _setAside.hasAny = false;
  }
}

class _AccountLoad {
  _AccountLoad(this.key, this.isInBackground);

  final String key;

  /// True while nobody waits for the result.
  bool isInBackground;
  late final Future<bool> result;
}
