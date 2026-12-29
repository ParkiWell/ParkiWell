import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Symptoms that a person named themselves, in the order they added them.
///
/// A log entry is saved as text such as "Hand cramps: left hand". The names
/// here tell that apart from a plain note, so a removed name stays known for
/// reading old entries and only leaves the choices.
class CustomSymptomStore extends ChangeNotifier {
  CustomSymptomStore._();

  static final CustomSymptomStore shared = CustomSymptomStore._();

  static const String storageKey = 'parkiwell_custom_symptoms_v1';
  static const String removedKey = 'parkiwell_custom_symptoms_removed_v1';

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
    _names = List.unmodifiable(prefs.getStringList(storageKey) ?? const []);
    _removed = List.unmodifiable(prefs.getStringList(removedKey) ?? const []);
    notifyListeners();
  }

  /// Adds [name], which must come from [clean].
  Future<void> add(String name) => _save(
    [
      for (final other in _names)
        if (!_same(other, name)) other,
      name,
    ],
    [
      for (final other in _removed)
        if (!_same(other, name)) other,
    ],
  );

  /// Takes [name] out of the choices. Entries that use it do not change.
  Future<void> remove(String name) => _save(
    [
      for (final other in _names)
        if (other != name) other,
    ],
    [..._removed, name],
  );

  /// Adds the names of a restored backup to the ones already here.
  Future<void> restore(Iterable<Object?> values) {
    final next = [..._names];
    for (final value in values) {
      final name = value is String ? clean(value) : null;
      if (name == null || next.length >= maximumCount) continue;
      if (!next.any((other) => _same(other, name))) next.add(name);
    }
    return _save(next, _removed);
  }

  Future<void> clear() => _save(const [], const []);

  static bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  Future<void> _save(List<String> names, List<String> removed) async {
    _names = List.unmodifiable(names);
    _removed = List.unmodifiable(removed);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(storageKey, names);
    await prefs.setStringList(removedKey, removed);
  }
}
