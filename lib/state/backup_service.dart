import 'dart:convert';

import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'account_state.dart';
import 'health_records.dart';
import 'motion_backup.dart';
import 'practice_log.dart';
import 'record_sync.dart';
import 'sync_status.dart';

/// Writes backup files, and compares one with the records of this person.
///
/// Nothing here changes a record. [RecordSync.restoreBackup] stores what the
/// person accepted.
class BackupService {
  BackupService({
    required CloudBackendService cloud,
    required Future<SharedPreferences> prefs,
    required AccountState account,
    required HealthRecords records,
    required PracticeLog practice,
    required SyncStatus status,
    required MotionBackup motion,
    required RecordSync sync,
  }) : _cloud = cloud,
       _prefs = prefs,
       _account = account,
       _records = records,
       _practice = practice,
       _status = status,
       _motion = motion,
       _sync = sync;

  final CloudBackendService _cloud;
  final Future<SharedPreferences> _prefs;
  final AccountState _account;
  final HealthRecords _records;
  final PracticeLog _practice;
  final SyncStatus _status;
  final MotionBackup _motion;
  final RecordSync _sync;
  final AppLogger _logger = AppLogger();
  final Uuid _uuid = const Uuid();

  /// Writes every record of this person as the text of a backup file.
  ///
  /// The file has what this device has. For a guest that is everything, and an
  /// account is loaded completely, so `history_complete` is false only when
  /// some Motion Coach results of the account are not on this device, or when
  /// earlier records here cannot be opened.
  Future<String> exportBackupJson() async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    final snapshot = _records.toSnapshot();
    // A photo stays on its device, and its path means nothing elsewhere.
    snapshot['profile']['image'] = _account.cloudSafeProfileImage(
      _account.image,
    );
    final symptoms = CustomSymptomStore.shared;
    final payload = <String, dynamic>{
      'format': backupFormatName,
      'backup_version': backupVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'account_id': _account.isGuest ? null : await _account.getUID(),
      if (_account.isGuest && _account.leftAccount != null)
        'left_account_id': _account.leftAccount,
      'history_complete':
          !_sync.historyMayBeTruncated && !_sync.hasUnopenedRecords,
      'record_counts': <String, int>{
        RecordKind.symptoms.name: _records.log.length,
        RecordKind.medications.name: _records.schedule.length,
        RecordKind.doses.name: _records.medicationEvents.length,
        RecordKind.practice.name: _practice.recoverySessions.length,
        RecordKind.motion.name: history.entries.length,
      },
      'sync': <String, dynamic>{
        'last_sync_at': _status.lastSyncAt?.toIso8601String(),
        'last_sync_status': _status.lastSyncStatus,
      },
      'snapshot': snapshot,
      'custom_symptoms': symptoms.names,
      'custom_symptoms_removed': [
        ...symptoms.known.skip(symptoms.names.length),
      ],
      // Kept beside (not inside) the snapshot: the snapshot format belongs
      // to the shared health cache, while motion history has its own store.
      'motion_sessions': <Object?>[
        for (final MotionSessionRecord entry in history.entries)
          entry.toLocalJson(),
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Compares a backup file with the records on this device and in the
  /// account. Nothing from the file is stored.
  Future<RestorePreview> previewRestore(BackupContents contents) async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    final file = contents.withReadableMotion((record) {
      try {
        MotionSessionRecord.fromJson(record);
        return true;
      } catch (_) {
        return false;
      }
    });
    if (_account.isGuest) {
      // A profile from before local ids gets one, and the restore stores it.
      final id = _account.userId ??= _uuid.v4();
      return RestorePreview(
        plan: planRestore(file, _sync.deviceRecords(accountId: id)),
        isComparedWithAccount: true,
        accountId: id,
      );
    }

    // Another device may have changed the account since the last load.
    final uid = await _account.getUID();
    await _sync.loadUser();
    var isCompared = _sync.accountCopyIsComplete;
    final deletedIds = _motion.deletedHere();
    DateTime? cutoff = uid == null
        ? null
        : _motion.deletionCutoffOf(await _prefs, uid);
    try {
      final remote = await _cloud.getMotionSessionDeletions(<String>[
        for (final record in file.of(RecordKind.motion))
          if (record['id'] case final String id
              when history.byId(id) == null) ...{
            id,
            if (uid != null) idInAccount(id, from: file.idsFrom, to: uid),
          },
      ]);
      deletedIds.addAll(remote.deletedIds);
      if (remote.cutoff case final DateTime at
          when cutoff == null || at.isAfter(cutoff)) {
        cutoff = at;
      }
    } catch (error, stackTrace) {
      _logger.warning('Motion deletions could not be read', error, stackTrace);
      isCompared = false;
    }
    final deletedThrough = cutoff;
    bool isMotionDeleted(String id, DateTime completedAt) =>
        deletedIds.contains(id) ||
        (deletedThrough != null && !completedAt.isAfter(deletedThrough));
    return RestorePreview(
      plan: planRestore(
        file,
        _sync.deviceRecords(accountId: uid, isMotionDeleted: isMotionDeleted),
      ),
      isComparedWithAccount: isCompared,
      accountId: uid,
      isMotionDeleted: isMotionDeleted,
    );
  }

  /// Checks and restores the text of a backup file in one step.
  Future<bool> importBackupJson(String rawJson) async {
    try {
      final preview = await previewRestore(parseBackup(rawJson));
      return await _sync.restoreBackup(preview) != null;
    } catch (error, stackTrace) {
      _logger.error('Backup import failed', error, stackTrace);
      return false;
    }
  }
}
