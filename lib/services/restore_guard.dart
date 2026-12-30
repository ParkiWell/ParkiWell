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

  /// [check] throws when the change must not go on, for example because the
  /// person signed out. It runs before each write.
  Future<void> begin(List<String> keys, {void Function()? check}) async {
    await finishRollBack();
    for (final key in keys) {
      check?.call();
      final value = _preferences.getString(key);
      if (value == null) continue;
      _check(await _preferences.setString('$_copyPrefix$key', value));
    }
    check?.call();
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
  ///
  /// When the device refuses one of them, the others are put back all the same,
  /// and this throws. The marker stays, so [finishRollBack] or the next launch
  /// can do the rest.
  Future<bool> rollBack() async {
    final keys = _keys ?? _preferences.getStringList(markerKey);
    if (keys == null) {
      if (identical(_unfinished, this)) _unfinished = null;
      await _removeCopies();
      return false;
    }
    _unfinished = this;
    _keys = keys;
    Object? failure;
    for (final key in keys) {
      final value = _preferences.getString('$_copyPrefix$key');
      try {
        _check(
          value == null
              ? await _preferences.remove(key)
              : await _preferences.setString(key, value),
        );
      } catch (error) {
        failure ??= error;
      }
    }
    if (failure != null) throw failure;
    await commit();
    _unfinished = null;
    return true;
  }

  /// The guard whose [rollBack] is not complete. There is one at most, because
  /// [begin] ends it first.
  static RestoreGuard? _unfinished;
  static Future<void>? _finishing;

  /// Ends a roll back that the device refused before. It throws while the
  /// device still refuses it.
  ///
  /// Everything that writes a guarded value calls this first. A later launch
  /// would otherwise replace what was stored since with the older copy.
  static Future<void> finishRollBack() async {
    final guard = _unfinished;
    if (guard == null) return;
    await (_finishing ??= guard.rollBack().whenComplete(
      () => _finishing = null,
    ));
  }

  /// Drops an unfinished change without putting anything back. Signing out does
  /// this, because the copies hold the records of that person.
  Future<void> forget() async {
    _unfinished = null;
    await commit();
  }

  static void _check(bool isStored) {
    if (!isStored) throw StateError('A value could not be stored');
  }
}
