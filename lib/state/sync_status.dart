import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the device is online, and what is known about the last backup to
/// the account.
class SyncStatus {
  SyncStatus({
    required Future<SharedPreferences> prefs,
    required void Function() onReconnected,
    required void Function() notify,
  }) : _prefs = prefs,
       _onReconnected = onReconnected,
       _notify = notify;

  static const String statusKey = 'parkiwell_last_sync_status_v1';
  static const String timestampKey = 'parkiwell_last_sync_time_v1';

  final Future<SharedPreferences> _prefs;
  final void Function() _onReconnected;
  final void Function() _notify;
  final AppLogger _logger = AppLogger();
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  bool _isOnline = true;
  bool get isOnline => _isOnline;
  DateTime? lastSyncAt;
  String lastSyncStatus = 'Not synced yet';

  void _applyConnectivityResults(List<ConnectivityResult> results) {
    final hasConnection = results.any((r) => r != ConnectivityResult.none);
    if (_isOnline == hasConnection) return;
    _isOnline = hasConnection;
    if (hasConnection) _onReconnected();
    _notify();
  }

  Future<void> watchConnectivity() async {
    try {
      final initial = await _connectivity.checkConnectivity();
      _applyConnectivityResults(initial);
      _connectivitySubscription = _connectivity.onConnectivityChanged.listen(
        _applyConnectivityResults,
      );
    } catch (e, stackTrace) {
      _logger.warning(
        'Unable to initialize connectivity monitoring',
        e,
        stackTrace,
      );
    }
  }

  Future<void> load() async {
    final prefs = await _prefs;
    final syncIso = prefs.getString(timestampKey);
    if (syncIso != null && syncIso.isNotEmpty) {
      lastSyncAt = DateTime.tryParse(syncIso);
    }
    lastSyncStatus =
        prefs.getString(statusKey) ??
        (lastSyncAt == null ? 'Not synced yet' : 'Synced');
  }

  Future<void> _store() async {
    final prefs = await _prefs;
    if (lastSyncAt != null) {
      await prefs.setString(timestampKey, lastSyncAt!.toIso8601String());
    } else {
      await prefs.remove(timestampKey);
    }
    await prefs.setString(statusKey, lastSyncStatus);
  }

  /// Notes that the account has everything of this device now. Only then may
  /// the time of the last backup change, because Backup and data shows it.
  Future<void> markSuccess(String message) async {
    lastSyncAt = DateTime.now();
    lastSyncStatus = message;
    await _store();
  }

  Future<void> markFailure(String message) async {
    lastSyncStatus = message;
    await _store();
  }

  Future<void> markPending(String message) async {
    lastSyncStatus = message;
    await _store();
  }

  /// Forgets the last backup in memory. The stored values have their own keys.
  void clear() {
    lastSyncAt = null;
    lastSyncStatus = 'Not synced yet';
  }

  void dispose() => _connectivitySubscription?.cancel();
}
