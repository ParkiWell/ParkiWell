import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
// The only way to change how the plugin writes.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Preferences whose writes wait for [release], as on a slow phone.
class SlowStore extends InMemorySharedPreferencesStore {
  SlowStore._() : super.empty();

  /// Takes the place of the usual preferences until the next
  /// `setMockInitialValues`.
  static Future<SlowStore> install() async {
    final store = SlowStore._();
    SharedPreferencesStorePlatform.instance = store;
    await (await SharedPreferences.getInstance()).reload();
    return store;
  }

  final Completer<void> _gate = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await _gate.future;
    return super.setValue(valueType, key, value);
  }

  /// Lets every write finish. Combine it with `waitUntil`, because the writes
  /// follow each other in real time.
  void release() => _gate.complete();
}

/// A device without room for the keys that contain [refused], which are all of
/// them by default.
class FullStore extends SharedPreferencesStorePlatform {
  FullStore(this.inner, {this.refused = ''});

  /// Takes the place of the present preferences until the next
  /// `setMockInitialValues`.
  static void install({String refused = ''}) =>
      current = FullStore(current, refused: refused);

  /// The preferences in use, to go back to after [install].
  static SharedPreferencesStorePlatform get current =>
      SharedPreferencesStorePlatform.instance;
  static set current(SharedPreferencesStorePlatform value) =>
      SharedPreferencesStorePlatform.instance = value;

  final SharedPreferencesStorePlatform inner;
  final String refused;

  @override
  Future<bool> setValue(String type, String key, Object value) async =>
      !key.contains(refused) && await inner.setValue(type, key, value);
  @override
  Future<bool> clear() => inner.clear();
  @override
  Future<Map<String, Object>> getAll() => inner.getAll();
  @override
  Future<bool> remove(String key) => inner.remove(key);
}
