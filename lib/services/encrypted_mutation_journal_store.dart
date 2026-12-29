import 'encrypted_cache_store.dart';
import 'offline_sync_engine.dart';

/// Seals the offline mutation journal at rest.
///
/// Pending health mutations (symptoms, medication events) carry the same
/// sensitivity as the local cache, so they use the same AES-256-GCM key held
/// in the platform keystore. Legacy plaintext journals are migrated to
/// sealed storage on first read.
class EncryptedMutationJournalStore implements MutationJournalStore {
  EncryptedMutationJournalStore(
    this._inner,
    this._cacheStore, {
    Future<void> Function(String raw)? setAside,
  }) : _setAside = setAside;

  final MutationJournalStore _inner;
  final EncryptedCacheStore _cacheStore;

  final Future<void> Function(String raw)? _setAside;

  /// The stored journal while the key for it cannot be read and no copy of it
  /// exists. Nothing replaces it before [_setAside] has one.
  String? _unopened;

  Future<void> _secureUnopened() async {
    final raw = _unopened;
    if (raw == null) return;
    await _setAside?.call(raw);
    _unopened = null;
  }

  /// Gives up the journal that could not be opened, when its owner signs out.
  void forgetUnopened() => _unopened = null;

  @override
  Future<String?> read() async {
    final raw = await _inner.read();
    if (raw == null || raw.isEmpty) return raw;
    final wasPlaintext = !raw.startsWith(EncryptedCacheStore.payloadPrefix);
    final opened = await _cacheStore.open(raw);
    if (opened == null && _cacheStore.keystoreUnavailable) {
      _unopened = raw;
      try {
        await _secureUnopened();
      } catch (_) {
        // The next write tries again before it replaces the journal.
      }
      return null;
    }
    // Undecryptable ciphertext reads as an empty journal rather than
    // feeding garbage into replay.
    if (opened == null) return null;
    if (wasPlaintext && !_cacheStore.keystoreUnavailable) {
      await write(opened);
    }
    return opened;
  }

  @override
  Future<void> write(String encodedJournal) async {
    await _secureUnopened();
    await _inner.write(await _cacheStore.seal(encodedJournal));
  }

  @override
  Future<void> clear() async {
    await _secureUnopened();
    await _inner.clear();
  }
}
