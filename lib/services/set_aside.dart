import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Encrypted texts that could not be opened, kept until they can be.
///
/// The device can refuse the key for a while, for example before it is
/// unlocked for the first time after a restart. The next write would then
/// replace what is stored, so the old text moves here first.
class SetAside {
  SetAside(this._prefs, this._cipher);

  /// Earlier caches of the health records.
  static const String cachesKey = 'parkiwell_unopened_caches_v1';

  /// Earlier queues of changes.
  static const String journalsKey = 'parkiwell_unopened_journals_v1';

  /// Earlier lists of custom symptoms.
  static const String symptomsKey = 'parkiwell_unopened_symptoms_v1';

  /// The records that were deleted while something was set aside, as
  /// `SyncMutation.entityKey`. The old texts still have them.
  static const String deletedKey = 'parkiwell_deleted_while_unopened_v1';

  static const List<String> textKeys = <String>[
    cachesKey,
    journalsKey,
    symptomsKey,
  ];

  final Future<SharedPreferences> _prefs;
  final EncryptedCacheStore _cipher;
  final AppLogger _logger = AppLogger();

  /// True while anything waits here. Whether it holds records or changes that
  /// exist nowhere else is not known before it is opened.
  bool hasAny = false;

  Future<void> load() async {
    final prefs = await _prefs;
    hasAny = textKeys.any(prefs.containsKey);
  }

  /// Keeps [raw] under [key]. Throws when it cannot be stored, and [raw] must
  /// then stay where it is.
  Future<void> keep(String key, String raw) async {
    final prefs = await _prefs;
    // The same text can come again, because it also stays in its own place
    // until something replaces it. It is written again then: the preferences
    // show a text also when writing it to the device has failed.
    final texts = <String>{...?prefs.getStringList(key), raw};
    if (!await prefs.setStringList(key, <String>[...texts])) {
      throw StateError('An unopened text could not be set aside');
    }
    hasAny = true;
  }

  /// Notes that a record was deleted, so that no old text brings it back.
  Future<void> noteDeletion(String entityKey) async {
    if (!hasAny) return;
    final prefs = await _prefs;
    final known = prefs.getStringList(deletedKey) ?? const <String>[];
    if (known.contains(entityKey)) return;
    await prefs.setStringList(deletedKey, <String>[...known, entityKey]);
  }

  Future<Set<String>> deletedRecords() async => <String>{
    ...?(await _prefs).getStringList(deletedKey),
  };

  /// Gives each text under [key] that opens now to [use], and forgets it when
  /// [use] returns true. A text that is damaged is forgotten too.
  ///
  /// Signing out removes the texts, also while one is being opened. From then
  /// on it is not used, and nothing is written back.
  Future<void> open(String key, Future<bool> Function(String text) use) async {
    final prefs = await _prefs;
    final texts = prefs.getStringList(key);
    if (texts == null) return;
    List<String> stored() => prefs.getStringList(key) ?? const <String>[];
    final finished = <String>{};
    for (final raw in texts) {
      final text = await _cipher.open(raw);
      if (!stored().contains(raw)) continue;
      if (text == null) {
        if (!_cipher.keystoreUnavailable) finished.add(raw);
        continue;
      }
      try {
        if (await use(text)) finished.add(raw);
      } on FormatException catch (error, stackTrace) {
        _logger.error('A set aside text is damaged', error, stackTrace);
        finished.add(raw);
      } catch (error, stackTrace) {
        _logger.error('A set aside text was not used', error, stackTrace);
      }
    }
    final waiting = <String>[
      for (final raw in stored())
        if (!finished.contains(raw)) raw,
    ];
    var isStored = true;
    if (waiting.isNotEmpty) {
      if (finished.isNotEmpty) await prefs.setStringList(key, waiting);
    } else if (prefs.containsKey(key)) {
      isStored = await prefs.remove(key);
    }
    hasAny = textKeys.any(prefs.containsKey);
    // A text that could not be removed is opened again at the next launch, and
    // must not bring the deleted records back then.
    if (!hasAny && isStored) await prefs.remove(deletedKey);
  }
}
