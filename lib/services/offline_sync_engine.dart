import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;

import 'package:shared_preferences/shared_preferences.dart';

import 'restore_guard.dart';

// Serialized by name; a journal entry whose name an older build does not
// know decodes to null and is dropped, so appending new members is safe
// forward and a one-way loss on downgrade (accepted).
enum SyncEntityType {
  log,
  schedule,
  recoverySession,
  medicationEvent,
  motionSession,
}

enum SyncMutationOperation { upsert, delete }

class SyncMutation {
  const SyncMutation({
    required this.mutationId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.clientUpdatedAt,
    required this.sequence,
  });

  final String mutationId;
  final SyncEntityType entityType;
  final String entityId;
  final SyncMutationOperation operation;
  final Map<String, dynamic> payload;
  final DateTime clientUpdatedAt;
  final int sequence;

  String get entityKey => '${entityType.name}:$entityId';

  SyncMutation copyWith({int? sequence}) {
    return SyncMutation(
      mutationId: mutationId,
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: Map<String, dynamic>.from(payload),
      clientUpdatedAt: clientUpdatedAt,
      sequence: sequence ?? this.sequence,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'mutation_id': mutationId,
      'entity_type': entityType.name,
      'entity_id': entityId,
      'operation': operation.name,
      'payload': payload,
      'client_updated_at': clientUpdatedAt.toUtc().toIso8601String(),
      'sequence': sequence,
    };
  }

  Map<String, dynamic> toRpcJson() => toJson()..remove('sequence');

  static SyncMutation? fromJson(Map<String, dynamic> json) {
    final mutationId = json['mutation_id']?.toString().trim() ?? '';
    final entityId = json['entity_id']?.toString().trim() ?? '';
    final entityType = _enumByName(
      SyncEntityType.values,
      json['entity_type']?.toString(),
    );
    final operation = _enumByName(
      SyncMutationOperation.values,
      json['operation']?.toString(),
    );
    final clientUpdatedAt = DateTime.tryParse(
      json['client_updated_at']?.toString() ?? '',
    );

    if (mutationId.isEmpty ||
        entityId.isEmpty ||
        entityType == null ||
        operation == null ||
        clientUpdatedAt == null) {
      return null;
    }

    final rawPayload = json['payload'];
    final payload = rawPayload is Map
        ? Map<String, dynamic>.from(rawPayload)
        : <String, dynamic>{};
    if (entityType == SyncEntityType.recoverySession) {
      // Earlier versions queued the local time without a zone, and the server
      // reads such a time as UTC.
      final at = DateTime.tryParse(payload['completed_at']?.toString() ?? '');
      if (at != null) payload['completed_at'] = at.toUtc().toIso8601String();
    }
    return SyncMutation(
      mutationId: mutationId,
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: payload,
      clientUpdatedAt: clientUpdatedAt.toUtc(),
      sequence: (json['sequence'] as num?)?.toInt() ?? 0,
    );
  }

  static int compareVersion(SyncMutation a, SyncMutation b) {
    final timestampCompare = a.clientUpdatedAt.compareTo(b.clientUpdatedAt);
    if (timestampCompare != 0) return timestampCompare;

    final sequenceCompare = a.sequence.compareTo(b.sequence);
    if (sequenceCompare != 0) return sequenceCompare;

    return a.mutationId.compareTo(b.mutationId);
  }

  static T? _enumByName<T extends Enum>(Iterable<T> values, String? name) {
    if (name == null) return null;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

abstract class MutationJournalStore {
  Future<String?> read();

  Future<void> write(String encodedJournal);

  Future<void> clear();
}

class SharedPreferencesMutationJournalStore implements MutationJournalStore {
  SharedPreferencesMutationJournalStore(
    this.preferences, {
    this.storageKey = defaultStorageKey,
  });

  static const String defaultStorageKey = 'parkiwell_pending_mutations_v1';

  final Future<SharedPreferences> preferences;
  final String storageKey;

  @override
  Future<String?> read() async {
    final prefs = await preferences;
    return prefs.getString(storageKey);
  }

  @override
  Future<void> write(String encodedJournal) async {
    await RestoreGuard.finishRollBack();
    final prefs = await preferences;
    final stored = await prefs.setString(storageKey, encodedJournal);
    if (!stored) {
      throw StateError('Unable to persist the offline mutation journal.');
    }
  }

  @override
  Future<void> clear() async {
    await RestoreGuard.finishRollBack();
    final prefs = await preferences;
    final removed = await prefs.remove(storageKey);
    if (!removed && prefs.containsKey(storageKey)) {
      throw StateError('Unable to clear the offline mutation journal.');
    }
  }
}

typedef MutationBatchExecutor =
    Future<Set<String>> Function(List<SyncMutation> mutations);

/// Queues all mutations with one write. When that write or [commit] fails,
/// the queue in memory is what it was before.
typedef EnqueueAll =
    Future<void> Function(
      Iterable<SyncMutation> mutations, {
      Future<void> Function()? commit,
    });

class OfflineSyncEngine {
  OfflineSyncEngine(this._store);

  final MutationJournalStore _store;
  final Map<String, SyncMutation> _pendingByEntity = <String, SyncMutation>{};

  int _nextSequence = 1;
  bool _initialized = false;
  bool _isReplaying = false;
  Future<void> _persistTail = Future<void>.value();

  /// Completes when the last [exclusively] ends. Null when none runs.
  Future<void>? _exclusive;

  /// Counts the calls of [forget]. A change that began before one belongs to
  /// the person whose queue was removed. It throws, so that its caller stores
  /// nothing either.
  int _removals = 0;

  void _checkOwner(int removals) {
    if (removals != _removals) {
      throw StateError('The queue was removed in the meantime');
    }
  }

  final Set<Map<String, SyncMutation>> _recordings = Set.identity();

  /// The JSON of each queued mutation. A guest keeps every record in the queue,
  /// and each save writes all of it, so encoding every mutation again would
  /// slow the app down as the history grows.
  final Expando<String> _encoded = Expando<String>();

  int get pendingCount => _pendingByEntity.length;

  List<SyncMutation> get pendingMutations {
    final mutations = _pendingByEntity.values.toList();
    mutations.sort(SyncMutation.compareVersion);
    return mutations;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    final encoded = await _store.read();
    if (encoded != null && encoded.isNotEmpty) {
      restoreEncoded(encoded);
    }
    _initialized = true;
  }

  /// Records the newest change of each entity from now on, starting with the
  /// ones that wait. A change stays in the record after the server has
  /// accepted it. Whoever reads the account meanwhile needs that, because the
  /// rows can be older than the change. End it with [stopRecording].
  Map<String, SyncMutation> startRecording() {
    final recording = {..._pendingByEntity};
    _recordings.add(recording);
    return recording;
  }

  void stopRecording(Map<String, SyncMutation> recording) =>
      _recordings.remove(recording);

  /// Notes the state of all recordings and returns a function that brings it
  /// back, for a change that cannot be stored.
  void Function() _rememberRecordings() {
    final before = {
      for (final entry in _recordings) entry: {...entry},
    };
    return () {
      before.forEach((recording, content) {
        recording
          ..clear()
          ..addAll(content);
      });
    };
  }

  Future<SyncMutation> enqueue({
    required String mutationId,
    required SyncEntityType entityType,
    required String entityId,
    required SyncMutationOperation operation,
    Map<String, dynamic> payload = const <String, dynamic>{},
    DateTime? clientUpdatedAt,
  }) async {
    final removals = _removals;
    while (_exclusive != null) {
      await _exclusive;
    }
    _checkOwner(removals);
    final mutation = SyncMutation(
      mutationId: mutationId,
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: Map<String, dynamic>.from(payload),
      clientUpdatedAt: (clientUpdatedAt ?? DateTime.now()).toUtc(),
      sequence: _nextSequence++,
    );
    final SyncMutation? previous = _pendingByEntity[mutation.entityKey];
    final List<SyncMutation> refused = [...deadLetteredMutations];
    final recorded = [
      for (final entry in _recordings) (entry, entry[mutation.entityKey]),
    ];
    _merge(mutation);
    try {
      await _persist();
      _checkOwner(removals);
    } catch (error) {
      // Undo the merge so the in-memory queue never holds a mutation the
      // journal write rejected; otherwise a later unrelated persist would
      // resurrect it and replay it to the backend even though the caller
      // rolled its own state back.
      if (identical(_pendingByEntity[mutation.entityKey], mutation)) {
        if (previous == null) {
          _pendingByEntity.remove(mutation.entityKey);
        } else {
          _pendingByEntity[mutation.entityKey] = previous;
        }
        for (final (recording, change) in recorded) {
          if (change == null) {
            recording.remove(mutation.entityKey);
          } else {
            recording[mutation.entityKey] = change;
          }
        }
        for (final entry in refused) {
          if (entry.entityKey == mutation.entityKey &&
              !deadLetteredMutations.contains(entry)) {
            deadLetteredMutations.add(entry);
          }
        }
      }
      rethrow;
    }
    return mutation;
  }

  /// Queues all of [mutations] with one write. When the write fails, the queue
  /// is what it was before, and the error is thrown.
  Future<void> enqueueAll(Iterable<SyncMutation> mutations) =>
      exclusively((enqueueAll) => enqueueAll(mutations));

  Future<void> _enqueueAll(
    Iterable<SyncMutation> mutations, {
    Future<void> Function()? commit,
  }) => _changeAll(() => mutations.forEach(_mergeNew), commit: commit);

  void _mergeNew(SyncMutation rawMutation) {
    final mutation = rawMutation.sequence > 0
        ? rawMutation
        : rawMutation.copyWith(sequence: _nextSequence++);
    if (mutation.sequence >= _nextSequence) {
      _nextSequence = mutation.sequence + 1;
    }
    _merge(mutation);
  }

  /// Applies [change] to the queue and stores the result, or puts the queue
  /// back when it cannot be stored. It must run inside [exclusively], or
  /// putting the queue back could drop a mutation that arrived meanwhile.
  Future<void> _changeAll(
    void Function() change, {
    Future<void> Function()? commit,
  }) async {
    final pending = Map<String, SyncMutation>.of(_pendingByEntity);
    final refused = [...deadLetteredMutations];
    final resetRecordings = _rememberRecordings();
    final removals = _removals;
    change();
    try {
      await _persist();
      _checkOwner(removals);
      await commit?.call();
      _checkOwner(removals);
    } catch (_) {
      if (removals != _removals) rethrow;
      _pendingByEntity
        ..clear()
        ..addAll(pending);
      deadLetteredMutations
        ..clear()
        ..addAll(refused);
      resetRecordings();
      rethrow;
    }
  }

  /// Runs [operation] while every other change to the queue waits.
  ///
  /// Each health record passes through the queue before it reaches memory or
  /// the cache, so [operation] can stage a change of all stores without
  /// another record arriving in between. It adds its own mutations with the
  /// function it receives.
  Future<T> exclusively<T>(
    Future<T> Function(EnqueueAll enqueueAll) operation,
  ) async {
    final removals = _removals;
    // The next one waits for this one, so they never overlap.
    final previous = _exclusive;
    final done = Completer<void>();
    final current = _exclusive = done.future;
    try {
      await previous;
      try {
        await _persistTail;
      } catch (_) {
        // The caller of that write has the error.
      }
      _checkOwner(removals);
      final result = await operation((mutations, {commit}) async {
        _checkOwner(removals);
        await _enqueueAll(mutations, commit: commit);
      });
      _checkOwner(removals);
      return result;
    } finally {
      if (identical(_exclusive, current)) _exclusive = null;
      done.complete();
    }
  }

  /// Server-visible rejection tallies per mutation. Only passes where the
  /// executor succeeded count: an unreachable server must never advance a
  /// mutation toward the dead-letter threshold.
  final Map<String, int> _rejectionCounts = <String, int>{};

  /// Mutations dropped after [maxRejectedPasses] server rejections, kept
  /// for surfacing "N changes could not be synced" to the user.
  final List<SyncMutation> deadLetteredMutations = <SyncMutation>[];

  static const int maxRejectedPasses = 3;

  /// Moves all dead-lettered mutations back into the pending journal for
  /// another sync attempt (their rejection counters restart), and
  /// persists the change. Returns how many were requeued.
  Future<int> requeueDeadLetters() async {
    if (deadLetteredMutations.isEmpty) return 0;
    return exclusively((_) async {
      final requeued = [...deadLetteredMutations];
      await _changeAll(() {
        deadLetteredMutations.clear();
        requeued.forEach(_merge);
      });
      for (final mutation in requeued) {
        _rejectionCounts.remove(mutation.mutationId);
      }
      return requeued.length;
    });
  }

  /// Discards all dead-lettered mutations permanently. The caller is
  /// responsible for having shown the user what is being discarded.
  Future<void> discardDeadLetters() async {
    if (deadLetteredMutations.isEmpty) return;
    await exclusively((_) => _changeAll(deadLetteredMutations.clear));
  }

  /// Sends the queue, with the changes that are made in the meantime. Returns
  /// how many the server accepted. A call during a pass returns 0 at once.
  Future<int> replay(
    MutationBatchExecutor executor, {
    int batchSize = 500,
  }) async {
    if (_isReplaying || _pendingByEntity.isEmpty) return 0;
    if (batchSize <= 0) {
      throw ArgumentError.value(batchSize, 'batchSize', 'must be positive');
    }

    _isReplaying = true;
    final done = Completer<void>();
    _replay = done.future;
    var acknowledgedCount = 0;
    final removals = _removals;
    final sent = <String>{};
    try {
      // Nothing else sends a change that is made during the pass, so the pass
      // goes on until each change had its turn.
      while (removals == _removals) {
        final batch = [
          for (final mutation in pendingMutations)
            if (!sent.contains(mutation.mutationId)) mutation,
        ].take(batchSize).toList();
        if (batch.isEmpty) break;
        sent.addAll([for (final mutation in batch) mutation.mutationId]);
        Set<String> acknowledged;
        try {
          acknowledged = await executor(batch);
        } catch (_) {
          break;
        }

        while (_exclusive != null) {
          await _exclusive;
        }
        // An empty acknowledgement (every mutation in the batch rejected,
        // e.g. as stale) must not strand LATER batches; only an executor
        // failure stops the replay loop.
        for (final mutation in batch) {
          if (acknowledged.contains(mutation.mutationId)) {
            _rejectionCounts.remove(mutation.mutationId);
            final current = _pendingByEntity[mutation.entityKey];
            if (current?.mutationId == mutation.mutationId) {
              _pendingByEntity.remove(mutation.entityKey);
              acknowledgedCount += 1;
            }
            continue;
          }
          // The server processed the batch but rejected this mutation
          // (constraint violation, squatted id). Retrying identical input
          // cannot succeed; after a few passes, quarantine it so one bad
          // mutation never wedges sync for the account forever.
          final failures = (_rejectionCounts[mutation.mutationId] ?? 0) + 1;
          _rejectionCounts[mutation.mutationId] = failures;
          if (failures >= maxRejectedPasses) {
            final current = _pendingByEntity[mutation.entityKey];
            if (current?.mutationId == mutation.mutationId) {
              _pendingByEntity.remove(mutation.entityKey);
              deadLetteredMutations.add(mutation);
            }
            _rejectionCounts.remove(mutation.mutationId);
          }
        }
        try {
          await _persist();
        } catch (_) {
          // The stored queue still has these mutations. The next write removes
          // them, and the server ignores one that it receives twice.
        }
      }
      return acknowledgedCount;
    } finally {
      _isReplaying = false;
      _replay = null;
      done.complete();
    }
  }

  Future<void>? _replay;

  /// Completes when no change is on its way to the server. Rows that are read
  /// after it contain every change that the server has accepted.
  Future<void> whenIdle() async {
    while (_replay != null) {
      await _replay;
    }
  }

  /// Replaces each waiting and each refused change with what [change] returns
  /// for it, and drops it for null. It must run inside [exclusively], like [_changeAll].
  Future<void> replaceAll(
    SyncMutation? Function(SyncMutation mutation) change, {
    Future<void> Function()? commit,
  }) => _changeAll(() {
    final waiting = pendingMutations.map(change).nonNulls.toList();
    final refused = deadLetteredMutations.map(change).nonNulls.toList();
    _pendingByEntity.clear();
    deadLetteredMutations
      ..clear()
      ..addAll(refused);
    waiting.forEach(_merge);
  }, commit: commit);

  /// Removes every change from memory. [clear] also removes the stored ones.
  void forget() {
    _removals += 1;
    _pendingByEntity.clear();
    for (final recording in _recordings) {
      recording.clear();
    }
    // Dead letters are the previous account's health data; leaving them
    // behind would offer to upload one person's failed records into the
    // next person's account on a shared device.
    deadLetteredMutations.clear();
    _rejectionCounts.clear();
    _nextSequence = 1;
  }

  Future<void> clear() async {
    forget();
    await _schedulePersist(null);
  }

  String encodeJournal() {
    String list(Iterable<SyncMutation> mutations) => mutations
        .map((mutation) => _encoded[mutation] ??= jsonEncode(mutation.toJson()))
        .join(',');
    // Dead letters survive restarts: a record the server refused is still the
    // user's health data, and the "could not be synced" message must not
    // evaporate with the process.
    return '{"version":1,"next_sequence":$_nextSequence,'
        '"mutations":[${list(pendingMutations)}],'
        '"dead_lettered":[${list(deadLetteredMutations)}]}';
  }

  /// Adds the changes of another stored journal to this one, except those of
  /// the records in [except]. The newest change of each record wins. Throws a
  /// [FormatException] when it is unreadable.
  Future<void> mergeEncoded(
    String encodedJournal, {
    Set<String> except = const <String>{},
  }) async {
    final other = OfflineSyncEngine(_store)..restoreEncoded(encodedJournal);
    await exclusively(
      (_) => _changeAll(() {
        for (final mutation in other.pendingMutations) {
          if (!except.contains(mutation.entityKey)) _merge(mutation);
        }
        final known = {
          for (final refused in deadLetteredMutations) refused.mutationId,
        };
        for (final refused in other.deadLetteredMutations) {
          if (!except.contains(refused.entityKey) &&
              !_pendingByEntity.containsKey(refused.entityKey) &&
              known.add(refused.mutationId)) {
            deadLetteredMutations.add(refused);
          }
        }
        _nextSequence = max(_nextSequence, other._nextSequence);
      }),
    );
  }

  void restoreEncoded(String encodedJournal) {
    final decoded = jsonDecode(encodedJournal);
    if (decoded is! Map) {
      throw const FormatException('Mutation journal must be a JSON object.');
    }

    final journal = Map<String, dynamic>.from(decoded);
    final rawMutations = journal['mutations'];
    _pendingByEntity.clear();
    _nextSequence = 1;
    deadLetteredMutations.clear();

    final rawDeadLetters = journal['dead_lettered'];
    if (rawDeadLetters is List) {
      for (final raw in rawDeadLetters) {
        if (raw is! Map) continue;
        final mutation = SyncMutation.fromJson(Map<String, dynamic>.from(raw));
        if (mutation != null) deadLetteredMutations.add(mutation);
      }
    }

    if (rawMutations is List) {
      for (final rawMutation in rawMutations) {
        if (rawMutation is! Map) continue;
        final mutation = SyncMutation.fromJson(
          Map<String, dynamic>.from(rawMutation),
        );
        if (mutation == null) continue;
        _merge(mutation);
        if (mutation.sequence >= _nextSequence) {
          _nextSequence = mutation.sequence + 1;
        }
      }
    }

    final storedNextSequence = (journal['next_sequence'] as num?)?.toInt();
    if (storedNextSequence != null && storedNextSequence > _nextSequence) {
      _nextSequence = storedNextSequence;
    }
  }

  void _merge(SyncMutation mutation) {
    final current = _pendingByEntity[mutation.entityKey];
    if (current == null || SyncMutation.compareVersion(mutation, current) > 0) {
      _pendingByEntity[mutation.entityKey] = mutation;
      for (final recording in _recordings) {
        recording[mutation.entityKey] = mutation;
      }
      // A refused change no longer matters once a newer one replaces it.
      if (deadLetteredMutations.isNotEmpty) {
        deadLetteredMutations.removeWhere(
          (refused) =>
              refused.entityKey == mutation.entityKey &&
              SyncMutation.compareVersion(refused, mutation) < 0,
        );
      }
    }
  }

  Future<void> _persist() async {
    final encoded = _pendingByEntity.isEmpty && deadLetteredMutations.isEmpty
        ? null
        : encodeJournal();
    await _schedulePersist(encoded);
  }

  int _writes = 0;

  /// True while a change is being stored on this device.
  bool get isWriting => _writes > 0;

  Future<void> _schedulePersist(String? encodedJournal) {
    final previous = _persistTail;
    _writes += 1;
    final completion = () async {
      try {
        try {
          await previous;
        } catch (_) {
          // A later snapshot must still be allowed to repair a failed write.
        }
        if (encodedJournal == null) {
          await _store.clear();
        } else {
          await _store.write(encodedJournal);
        }
      } finally {
        _writes -= 1;
      }
    }();
    _persistTail = completion;
    return completion;
  }
}
