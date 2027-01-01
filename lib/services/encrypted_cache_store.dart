import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_logger.dart';

/// Thrown when health data cannot be encrypted and the build refuses to
/// write it as plaintext.
class KeystoreUnavailableException implements Exception {
  const KeystoreUnavailableException();

  @override
  String toString() =>
      'KeystoreUnavailableException: secure keystore unavailable; '
      'refusing to persist health data unencrypted';
}

/// Encrypts the local health cache at rest.
///
/// Payloads are sealed with AES-256-GCM. The data key is generated on device
/// and lives in the platform keystore (Android Keystore / iOS Keychain) via
/// flutter_secure_storage; only ciphertext reaches SharedPreferences.
class EncryptedCacheStore {
  EncryptedCacheStore({FlutterSecureStorage? secureStorage})
    : _secureStorage =
          secureStorage ??
          const FlutterSecureStorage(
            // Keys must never leave the device: first_unlock_this_device
            // keeps them out of encrypted iCloud/iTunes backups, matching
            // the Android backup exclusion.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  static const String _keyName = 'parkiwell_cache_data_key_v1';

  /// Present after [destroyKey] until there is a new key.
  static const String _removedKeyName = 'parkiwell_cache_data_key_removed_v1';
  static Future<void> _keyOperations = Future<void>.value();

  /// Prefix marking encrypted payloads, so legacy plaintext JSON snapshots
  /// can be recognized and migrated on first read.
  static const String payloadPrefix = 'enc.v1:';

  final FlutterSecureStorage _secureStorage;
  final AesGcm _cipher = AesGcm.with256bits();
  final AppLogger _logger = AppLogger();

  bool _keystoreUnavailable = false;

  /// True when the platform keystore cannot be reached (for example in unit
  /// tests or on desktop shells without a secure storage implementation).
  bool get keystoreUnavailable => _keystoreUnavailable;

  /// True inside flutter_test's FakeAsync zone (testWidgets bodies),
  /// where platform-channel responses are never delivered and any keystore
  /// call would hang the test forever. Plain test() bodies use real async
  /// and still exercise real sealing.
  static bool _inFakeAsyncZone() {
    final probe = Timer(Duration.zero, () {});
    final fake = probe.runtimeType.toString().contains('FakeTimer');
    probe.cancel();
    return fake;
  }

  static Future<T> _withKeyLock<T>(Future<T> Function() operation) {
    final result = _keyOperations.then((_) => operation());
    _keyOperations = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<SecretKey?> _obtainKey({required bool create}) async {
    if (!kReleaseMode && _inFakeAsyncZone()) {
      _keystoreUnavailable = true;
      return null;
    }
    return _withKeyLock(() => _readKey(create: create));
  }

  Future<SecretKey?> _readKey({required bool create}) async {
    try {
      final stored = await _secureStorage.read(key: _keyName);
      _keystoreUnavailable = false;
      if (stored != null && stored.isNotEmpty) {
        final bytes = base64Decode(stored);
        if (bytes.length != 32) throw const FormatException('Invalid key size');
        return SecretKey(bytes);
      }
      if (!create) return null;
      final rng = Random.secure();
      final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
      final encoded = base64Encode(bytes);
      await _secureStorage.write(key: _keyName, value: encoded);
      // Read-back verification: unmocked test channels and wedged
      // keystores both accept writes that never persist. A key that
      // cannot be read back must not be used, or every later launch
      // would find undecryptable ciphertext.
      final verify = await _secureStorage.read(key: _keyName);
      if (verify != encoded) {
        _keystoreUnavailable = true;
        _logger.warning('Secure keystore did not persist the cache key');
        return null;
      }
      await _secureStorage.delete(key: _removedKeyName);
      return SecretKey(bytes);
    } on MissingPluginException {
      // No keystore in this environment (tests, desktop shells).
      _keystoreUnavailable = true;
      _logger.warning('Secure keystore unavailable for the local cache');
      return null;
    } on PlatformException catch (e) {
      // A wedged device keystore: treat as unavailable so release builds
      // fail closed instead of crashing or silently degrading.
      _keystoreUnavailable = true;
      _logger.error('Secure keystore error', e);
      return null;
    } on FormatException {
      _keystoreUnavailable = true;
      _logger.error('Secure keystore contained an invalid cache key');
      return null;
    }
  }

  /// True when the keystore works and has no key, and this app did not remove
  /// it. A sealed text on this device then comes from another phone: a transfer
  /// copies the text, and the key stays where it was made.
  Future<bool> isKeyMissing() async {
    if (await _obtainKey(create: false) != null || _keystoreUnavailable) {
      return false;
    }
    try {
      return await _secureStorage.read(key: _removedKeyName) == null;
    } on PlatformException {
      return false;
    }
  }

  /// Removes the data key from the keystore. Called on account deletion so
  /// any ciphertext that survives (backups, forensics) is undecryptable.
  Future<void> destroyKey() async {
    if (!kReleaseMode && _inFakeAsyncZone()) return;
    try {
      await _withKeyLock(() async {
        await _secureStorage.delete(key: _keyName);
        await _secureStorage.write(key: _removedKeyName, value: 'true');
      });
    } on MissingPluginException {
      // No keystore in this environment.
    } on PlatformException catch (e) {
      _logger.error('Unable to remove cache data key', e);
    }
  }

  /// Payloads at or above this size are compressed and sealed on a background
  /// isolate; pure-Dart AES-GCM on the UI isolate would jank as the health
  /// record grows.
  static const int _isolateThresholdBytes = 32 * 1024;

  /// The first bytes of a compressed payload. No JSON text starts with them.
  static bool _isCompressed(List<int> clear) =>
      clear.length > 2 && clear[0] == 0x1f && clear[1] == 0x8b;

  static String _text(List<int> clear) =>
      utf8.decode(_isCompressed(clear) ? gzip.decode(clear) : clear);

  /// Seals [plaintext]. Encryption fails closed in release builds: with no
  /// keystore available a [KeystoreUnavailableException] is thrown rather
  /// than writing health data as plaintext. Debug and test environments
  /// (which have no platform keystore) fall back to plaintext so local
  /// development keeps working.
  ///
  /// A larger payload is compressed first. iOS treats a single preference of
  /// 4 MB or more as invalid, and years of uncompressed records reach that.
  /// An older build cannot read a compressed payload, which is accepted
  /// because no version of this app is in a store.
  Future<String> seal(String plaintext) async {
    final key = await _obtainKey(create: true);
    if (key == null) {
      if (kReleaseMode) {
        throw const KeystoreUnavailableException();
      }
      return plaintext;
    }
    final data = utf8.encode(plaintext);
    if (data.length >= _isolateThresholdBytes) {
      final keyBytes = await key.extractBytes();
      final sealed = await Isolate.run(() async {
        final box = await AesGcm.with256bits().encrypt(
          gzip.encode(data),
          secretKey: SecretKey(keyBytes),
        );
        return base64Encode(box.concatenation());
      });
      return '$payloadPrefix$sealed';
    }
    final box = await _cipher.encrypt(data, secretKey: key);
    return '$payloadPrefix${base64Encode(box.concatenation())}';
  }

  /// Opens a stored payload. Legacy plaintext payloads are returned as-is;
  /// undecryptable ciphertext returns null.
  Future<String?> open(String stored) async {
    if (!stored.startsWith(payloadPrefix)) return stored;
    final key = await _obtainKey(create: false);
    if (key == null) return null;
    try {
      final raw = base64Decode(stored.substring(payloadPrefix.length));
      if (raw.length >= _isolateThresholdBytes) {
        final keyBytes = await key.extractBytes();
        return await Isolate.run(() async {
          final box = SecretBox.fromConcatenation(
            raw,
            nonceLength: AesGcm.defaultNonceLength,
            macLength: 16,
          );
          final clear = await AesGcm.with256bits().decrypt(
            box,
            secretKey: SecretKey(keyBytes),
          );
          return _text(clear);
        });
      }
      final box = SecretBox.fromConcatenation(
        raw,
        nonceLength: AesGcm.defaultNonceLength,
        macLength: 16,
      );
      return _text(await _cipher.decrypt(box, secretKey: key));
    } catch (e) {
      _logger.warning('Unable to decrypt local cache payload');
      return null;
    }
  }
}
