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

/// Preferences without room for the keys that contain [refused].
class FullStore extends InMemorySharedPreferencesStore {
  FullStore(this.refused) : super.empty();

  String refused;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      key.contains(refused)
      ? throw StateError('The storage is full')
      : super.setValue(valueType, key, value);
}
