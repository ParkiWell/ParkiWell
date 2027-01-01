import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_logger.dart';
import 'dose_changes.dart' show readMoment;
import 'encrypted_cache_store.dart';

/// What a person had entered for new symptoms before they were saved.
class SymptomDraft {
  const SymptomDraft({
    required this.at,
    this.symptoms = const {},
    this.note = '',
  });

  /// The time that the entry was going to have.
  final DateTime at;

  /// The severity of each chosen symptom, as it is stored with an entry.
  final Map<String, String> symptoms;
  final String note;
}

/// Keeps one unfinished symptom entry while the app is in the background, in case
/// the system closes the app there.
///
/// It is encrypted like the other records, and signing out removes it.
class SymptomDraftStore {
  SymptomDraftStore._();

  static final SymptomDraftStore shared = SymptomDraftStore._();

  static const String storageKey = 'parkiwell_symptom_draft_v1';

  final EncryptedCacheStore _cipher = EncryptedCacheStore();

  /// Counts the changes. Sealing takes time, and a text that is ready after
  /// [clear] must not come back.
  int _changes = 0;

  Future<void> keep(SymptomDraft draft) async {
    final change = ++_changes;
    try {
      final sealed = await _cipher.seal(
        jsonEncode({
          'at': draft.at.toIso8601String(),
          'symptoms': [
            for (final MapEntry(key: symptom, value: severity)
                in draft.symptoms.entries)
              {'symptom': symptom, 'severity': severity},
          ],
          'note': draft.note,
        }),
      );
      final prefs = await SharedPreferences.getInstance();
      if (change == _changes) await prefs.setString(storageKey, sealed);
    } catch (error, stackTrace) {
      // The entry is still in the open form.
      AppLogger().error('The unfinished entry was not kept', error, stackTrace);
    }
  }

  /// The entry that was kept, or null when there is none or it cannot be read.
  Future<SymptomDraft?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final sealed = prefs.getString(storageKey);
    final text = sealed == null ? null : await _cipher.open(sealed);
    if (text == null) return null;
    try {
      final stored = jsonDecode(text) as Map<String, Object?>;
      return SymptomDraft(
        at: readMoment(stored['at']) ?? DateTime.now(),
        symptoms: {
          // An earlier version kept one symptom, in the fields of the draft.
          for (final item in stored['symptoms'] as List<Object?>? ?? [stored])
            if (item case {'symptom': final String symptom})
              symptom: (item as Map)['severity'] as String? ?? '',
        },
        note: stored['note'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    _changes += 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}
