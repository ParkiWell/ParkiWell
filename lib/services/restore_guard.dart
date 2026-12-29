import 'package:shared_preferences/shared_preferences.dart';

/// Makes a change of several stored values all or nothing.
///
/// [begin] keeps a copy of each value, and [commit] drops the copies. When the
/// app stops in between, [rollBack] puts the old values back at the next
/// launch. The values are encrypted already, so the copies are too.
class RestoreGuard {
  RestoreGuard(this._preferences);

  final SharedPreferences _preferences;

  /// The keys of the change that this guard began. The preferences forget the
  /// marker in memory even when removing it from the device fails.
  List<String>? _keys;

  /// Lists the guarded keys. Its presence means that a change is unfinished.
  static const String markerKey = 'parkiwell_restore_undo_v1';
  static const String _copyPrefix = 'parkiwell_restore_undo_v1:';

  Future<void> begin(List<String> keys) async {
    for (final key in keys) {
      final value = _preferences.getString(key);
      if (value == null) continue;
      _check(await _preferences.setString('$_copyPrefix$key', value));
    }
    _keys = keys;
    // Written last: without it the copies mean nothing.
    _check(await _preferences.setStringList(markerKey, keys));
  }

  /// Makes the change final.
  Future<void> commit() async {
    _check(await _preferences.remove(markerKey));
    _keys = null;
    await _removeCopies();
  }

  /// Copies without a marker mean nothing. The next launch tries again when
  /// one cannot be removed.
  Future<void> _removeCopies() async {
    for (final key in _preferences.getKeys().toList()) {
      if (key.startsWith(_copyPrefix)) await _preferences.remove(key);
    }
  }

  /// Puts the old values back if a change is unfinished. Returns whether
  /// there was one.
  Future<bool> rollBack() async {
    final keys = _keys ?? _preferences.getStringList(markerKey);
    if (keys == null) {
      await _removeCopies();
      return false;
    }
    try {
      for (final key in keys) {
        final value = _preferences.getString('$_copyPrefix$key');
        _check(
          value == null
              ? await _preferences.remove(key)
              : await _preferences.setString(key, value),
        );
      }
    } finally {
      // The marker goes in every case. A later launch would otherwise put
      // back values that are older than what the person recorded since. A
      // restore only adds records, so a part of one that stays loses nothing.
      await commit();
    }
    return true;
  }

  static void _check(bool isStored) {
    if (!isStored) throw StateError('A value could not be stored');
  }
}
