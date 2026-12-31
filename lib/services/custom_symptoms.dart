import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'encrypted_cache_store.dart';
import 'restore_guard.dart';
import 'set_aside.dart';

/// Common changes to choose from, in plain words.
const List<String> commonSymptoms = [
  'Tremor',
  'Stiffness',
  'Slowness',
  'Balance',
  'Freezing',
  'Tiredness',
  'Sleep',
  'Mood',
  'Pain',
];

/// The [name] of a symptom inside a sentence. A name that the person wrote keeps
/// their spelling.
String symptomInSentence(String name) =>
    commonSymptoms.contains(name) ? name.toLowerCase() : name;

/// Splits saved text back into a symptom and a note. Text that does not
/// start with a common symptom or one the person added is all note.
///
/// The spelling of the known name counts, because two devices can write one
/// symptom differently. [also] has names that are not in the store yet.
({String? symptom, String note}) splitSymptom(
  String text, {
  Iterable<String> also = const [],
}) {
  // A name holds no colon, see [CustomSymptomStore.clean].
  final end = text.indexOf(': ');
  final name = (end < 0 ? text : text.substring(0, end)).toLowerCase();
  for (final symptom
      in commonSymptoms
          .followedBy(CustomSymptomStore.shared.known)
          .followedBy(also)) {
    if (symptom.toLowerCase() == name) {
      return (symptom: symptom, note: end < 0 ? '' : text.substring(end + 2));
    }
  }
  return (symptom: null, note: text);
}

/// Symptoms that a person named themselves, in the order they added them.
///
/// A log entry is saved as text such as "Hand cramps: left hand". The names
/// here tell that apart from a plain note, so a removed name stays known for
/// reading old entries and only leaves the choices.
class CustomSymptomStore extends ChangeNotifier {
  CustomSymptomStore._();

  static final CustomSymptomStore shared = CustomSymptomStore._();

  /// Holds both lists as one encrypted text, because the names are health
  /// information.
  static const String storageKey = 'parkiwell_custom_symptoms_v2';

  /// Unencrypted lists that [load] moves into [storageKey].
  static const String plainKey = 'parkiwell_custom_symptoms_v1';
  static const String plainRemovedKey = 'parkiwell_custom_symptoms_removed_v1';

  final EncryptedCacheStore _cipher = EncryptedCacheStore();

  /// Longest name that still fits a tile at large text.
  static const int maximumLength = 28;
  static const int maximumCount = 30;

  List<String> _names = const [];
  List<String> _removed = const [];

  /// The names offered as choices.
  List<String> get names => _names;

  /// Every name an entry may start with, including removed ones.
  Iterable<String> get known => _names.followedBy(_removed);

  bool get isFull => _names.length >= maximumCount;

  /// Tidies typed text into a name. Returns null when nothing is left. A
  /// colon separates a name from its note, so a name cannot hold one.
  static String? clean(String typed) {
    final text = typed
        .replaceAll(':', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;
    final short = text.characters.take(maximumLength).toString().trim();
    return short.characters.first.toUpperCase() +
        short.characters.skip(1).toString();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final plain = prefs.getStringList(plainKey);
    if (plain != null) {
      final removed = prefs.getStringList(plainRemovedKey) ?? const [];
      try {
        return await _save(plain, removed);
      } catch (_) {
        // The unencrypted lists stay, and the next start tries again.
        _names = List.unmodifiable(plain);
        _removed = List.unmodifiable(removed);
        return notifyListeners();
      }
    }
    final sealed = prefs.getString(storageKey);
    final text = sealed == null ? null : await _cipher.open(sealed);
    if (text == null && _cipher.keystoreUnavailable) {
      _unopened = sealed;
      try {
        await _secureUnopened();
      } catch (_) {
        // The next change tries again before it replaces the lists.
      }
    }
    Object? stored;
    try {
      stored = text == null ? null : jsonDecode(text);
    } on FormatException {
      stored = null;
    }
    List<String> read(String key) => List.unmodifiable([
      if (stored case final Map<String, Object?> lists)
        if (lists[key] case final List<Object?> values)
          for (final value in values)
            if (value is String) value,
    ]);
    _names = read('names');
    _removed = read('removed');
    notifyListeners();
    await openSetAside();
  }

  late final SetAside _setAside = SetAside(
    SharedPreferences.getInstance(),
    _cipher,
  );

  /// The stored lists while the key for them cannot be read and no copy of
  /// them exists. Nothing replaces them before that.
  String? _unopened;

  Future<void> _secureUnopened() async {
    if (_unopened case final raw?) {
      await _setAside.keep(SetAside.symptomsKey, raw);
      _unopened = null;
    }
  }

  /// Adds the lists that were set aside, once they can be opened. A name that
  /// is known here keeps its state.
  Future<void> openSetAside() =>
      _setAside.open(SetAside.symptomsKey, (text) async {
        final lists = jsonDecode(text) as Map<String, Object?>;
        final here = {for (final name in known) name.toLowerCase()};
        Iterable<String> missing(String key) => [
          for (final name in lists[key] as List<Object?>)
            if (name is String && !here.contains(name.toLowerCase())) name,
        ];
        await restore(missing('names'), removed: missing('removed'));
        return true;
      });

  /// Adds [name], which must come from [clean], as the last choice or at the
  /// position [index].
  Future<void> add(String name, {int? index}) {
    final names = [
      for (final other in _names)
        if (!_same(other, name)) other,
    ];
    return _save(names..insert(index ?? names.length, name), [
      for (final other in _removed)
        if (!_same(other, name)) other,
    ]);
  }

  /// Takes [name] out of the choices. Entries that use it do not change.
  Future<void> remove(String name) => _save(
    [
      for (final other in _names)
        if (other != name) other,
    ],
    [..._removed, name],
  );

  /// Adds the names from a backup or an account to the ones already here.
  /// [removed] has names that entries use but that are no choice anymore. A
  /// name for which the choices have no room joins them.
  Future<void> restore(
    Iterable<Object?> values, {
    Iterable<String> removed = const [],
  }) async {
    final next = [..._names];
    final former = [..._removed];
    void add(Object? value, {required bool isChoice}) {
      final name = value is String ? clean(value) : null;
      if (name == null || next.any((other) => _same(other, name))) return;
      if (isChoice && next.length < maximumCount) {
        next.add(name);
        former.removeWhere((other) => _same(other, name));
      } else if (!former.any((other) => _same(other, name))) {
        former.add(name);
      }
    }

    for (final value in values) {
      add(value, isChoice: true);
    }
    for (final value in removed) {
      add(value, isChoice: false);
    }
    await _save(next, former);
  }

  /// Forgets every name. It needs no encryption, so it also works while the
  /// key cannot be read.
  Future<void> clear() async {
    _saves += 1;
    _unopened = null;
    _names = const [];
    _removed = const [];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [
      storageKey,
      plainKey,
      plainRemovedKey,
      SetAside.symptomsKey,
    ]) {
      await prefs.remove(key);
    }
  }

  /// Counts the changes, so that a slow one does not store its lists after a
  /// later one or after [clear].
  int _saves = 0;

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  /// Shows the lists at once and stores them. When they cannot be stored, the
  /// previous ones come back and the error is thrown.
  Future<void> _save(List<String> names, List<String> removed) async {
    final previous = (_names, _removed);
    final save = ++_saves;
    void show(List<String> names, List<String> removed) {
      _names = List.unmodifiable(names);
      _removed = List.unmodifiable(removed);
      notifyListeners();
    }

    show(names, removed);
    final prefs = await SharedPreferences.getInstance();
    try {
      await RestoreGuard.finishRollBack();
      await _secureUnopened();
      final sealed = await _cipher.seal(
        jsonEncode({'names': names, 'removed': removed}),
      );
      if (save != _saves) return;
      if (!await prefs.setString(storageKey, sealed)) {
        throw StateError('The custom symptoms were not stored');
      }
    } catch (_) {
      if (save == _saves) show(previous.$1, previous.$2);
      rethrow;
    }
    await prefs.remove(plainKey);
    await prefs.remove(plainRemovedKey);
  }
}
