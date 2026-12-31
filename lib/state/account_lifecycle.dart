import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/auth_failure.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/services/secure_session_storage.dart';
import 'package:parkiwell/services/set_aside.dart';
import 'package:parkiwell/services/symptom_draft.dart';
import 'package:parkiwell/utils/orphaned_recording_sweep.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'account_state.dart';
import 'change_queue.dart';
import 'community_store.dart';
import 'health_records.dart';
import 'motion_backup.dart';
import 'practice_log.dart';
import 'record_sync.dart';
import 'sync_status.dart';

/// How a request to delete the account ended.
enum _Deletion { done, refused, unknown }

/// Everything that changes who uses this device: setup, sign-in, the profile,
/// sign-out, and the deletion of an account.
///
/// These steps are together because they undo each other. A sign-in can find
/// that an earlier deletion succeeded, and a deletion ends in a guest or in an
/// empty device.
class AccountLifecycle {
  AccountLifecycle({
    required CloudBackendService cloud,
    required EncryptedCacheStore cacheStore,
    required AccountState account,
    required HealthRecords records,
    required PracticeLog practice,
    required ChangeQueue queue,
    required SyncStatus status,
    required MotionBackup motion,
    required CommunityStore community,
    required RecordSync sync,
    required void Function() onErased,
    required void Function() onSignedOut,
    required void Function() notify,
  }) : _cloud = cloud,
       _cacheStore = cacheStore,
       _account = account,
       _records = records,
       _practice = practice,
       _queue = queue,
       _status = status,
       _motion = motion,
       _community = community,
       _sync = sync,
       _onErased = onErased,
       _onSignedOut = onSignedOut,
       _notify = notify;

  final CloudBackendService _cloud;
  final EncryptedCacheStore _cacheStore;
  final AccountState _account;
  final HealthRecords _records;
  final PracticeLog _practice;
  final ChangeQueue _queue;
  final SyncStatus _status;
  final MotionBackup _motion;
  final CommunityStore _community;
  final RecordSync _sync;

  /// Resets the state of the app outside the records, in the same step in
  /// which the lists in memory are cleared.
  final void Function() _onErased;
  final void Function() _onSignedOut;
  final void Function() _notify;
  final AppLogger _logger = AppLogger();
  final Uuid _uuid = const Uuid();

  // Sign-in, setup, and profile.

  /// Why the last [createOrSyncAuthenticatedUser] refused the account, or null.
  AuthFailure? signInFailure;

  /// Decides whether the records on this device may go to the account that
  /// just signed in. Returns false when they may not, or when that is unknown.
  Future<bool> _admitSignedInAccount() async {
    switch (_account.admit()) {
      case SignInAdmission.refused:
        signInFailure = AuthFailure.otherAccount;
        await _cloud.endSessionOnDevice();
        return false;
      case SignInAdmission.successor:
        await _confirmAccountDeletion(
          keepsRecords: _account.deletion?.keepsRecords ?? true,
        );
        await finishAccountDeletion(keepsSession: true);
      case SignInAdmission.own || SignInAdmission.guest:
        await settleAccountDeletion(keepsSession: true);
    }
    return _account.deletion == null;
  }

  Future<bool> createOrSyncAuthenticatedUser({
    required String displayName,
    String? userEmail,
    String? profileImage,
    bool preferExistingName = false,
  }) async {
    signInFailure = null;
    try {
      if (!_cloud.isEnabled) return false;
      if (!await _admitSignedInAccount()) return false;

      // The id is stored only once the account has its row, so that a failure
      // changes nothing here.
      final uid = _cloud.cloudUserId;
      if (uid == null) return false;
      final epoch = _account.epoch;
      bool isCurrent() => epoch == _account.epoch && _cloud.cloudUserId == uid;

      var normalizedName = _account.normalizedDisplayName(displayName);
      final existing = await _account.whileCurrent(_cloud.getUser(uid));
      if (preferExistingName) {
        // Sign-in flows only derive a fallback name (email prefix or provider
        // metadata); never let that overwrite the name the user chose.
        final existingName = existing?['name']?.toString().trim();
        if (existingName != null &&
            existingName.isNotEmpty &&
            existingName != '[Name]') {
          normalizedName = existingName;
        }
      }
      // The person can have changed the contact address, the age, and the
      // picture in the account. A sign-in only fills what is empty there.
      String? inAccount(String field) {
        final value = existing?[field]?.toString().trim() ?? '';
        return value.isEmpty ? null : value;
      }

      final normalizedEmail =
          inAccount('email') ??
          (userEmail != null && userEmail.trim().isNotEmpty
              ? userEmail.trim()
              : null);
      final knownAge = (existing?['age'] as num?)?.toInt() ?? 0;
      final age = knownAge > 0 ? knownAge : _account.age;
      final knownImage = inAccount('profile_image');
      // A photo stays on the device, so the account gets no path to it.
      final normalizedImage =
          knownImage != null && knownImage != AccountState.defaultImage
          ? knownImage
          : _account.effectiveProfileImage(profileImage ?? _account.image);

      // The sign-in call has already replaced the session here, so isGuest
      // is false. The stored mode still tells a local profile apart.
      // An account without a profile row has none of the records either.
      final needsRecords =
          existing == null ||
          _account.isAccountGone ||
          (_account.hasProfile && _account.mode != AccountState.memberMode);

      final synced = await _cloud.upsertUser(
        overwrite: true,
        id: uid,
        name: normalizedName,
        age: age,
        profileImage: _account.cloudSafeProfileImage(normalizedImage),
        email: normalizedEmail,
      );
      if (!synced || !isCurrent()) return false;
      await _sync.renewIdsFor(uid);
      // Loading the account replaces the lists on this device, so a record of
      // a guest that is not in the queue by then would be lost. When it cannot
      // be queued, this device stays the one of a guest.
      if (needsRecords) {
        if (existing != null) await _sync.joinMedications(uid);
        await _sync.queueUnqueuedRecords();
        await _motion.queueGuestSessions();
      }
      if (!isCurrent()) return false;
      await _account.setUID(uid);
      if (!isCurrent()) return false;
      await _account.noteProfileRow(uid, exists: true);
      if (!isCurrent()) return false;
      saveConsentRecord();

      _account.name = normalizedName;
      _account.email = normalizedEmail ?? '[Email]';
      _account.age = age;
      if (!_account.hasDevicePhoto) _account.image = normalizedImage;
      _account.firstTime = false;
      await _account.setMode(AccountState.memberMode);
      if (!isCurrent()) return false;
      await _account.noteSignInAddress();

      await _sync.loadUser();
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error syncing authenticated user', e, stackTrace);
      return false;
    }
  }

  /// Creates a profile that stays on this device. It works with or without
  /// a configured backend, and the name is optional.
  Future<bool> createLocalOnlyUser({
    String displayName = '',
    String? userEmail,
    String? profileImage,
  }) async {
    try {
      // A sign-in that did not finish can leave a session behind. Someone who
      // continues without an account must not upload to it.
      await _cloud.endSessionOnDevice();
      await LegalAcceptance.shared.withdraw(LegalConsent.healthData);
      final uid = _uuid.v4();
      await _account.setUID(uid);
      _account.name = _account.normalizedDisplayName(displayName);
      _account.email = (userEmail != null && userEmail.trim().isNotEmpty)
          ? userEmail.trim()
          : '[Email]';
      _account.image = _account.effectiveProfileImage(
        profileImage ?? _account.image,
      );
      _account.firstTime = false;
      await _account.setMode(AccountState.guestMode);
      await _status.markPending('Saved on this device');
      await _sync.persist();
      _notify();
      _logger.info('Local-only user created');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating local user', e, stackTrace);
      return false;
    }
  }

  Future<bool> updateUser({
    String? userName,
    int? age,
    String? profileImage,
    String? userEmail,
  }) async {
    try {
      if (_account.isGuest) {
        if (userName != null) {
          _account.name = _account.normalizedDisplayName(userName);
        }
        if (age != null) _account.age = age;
        if (profileImage != null) {
          _account.image = _account.effectiveProfileImage(profileImage);
        }
        if (userEmail != null) {
          _account.email = userEmail.trim().isEmpty
              ? '[Email]'
              : userEmail.trim();
        }
        await _sync.persist();
        _notify();
        return true;
      }
      if (!_cloud.isEnabled) return false;

      final uid = _account.loadOwner;
      if (uid == null) return false;

      final nextName = userName != null
          ? _account.normalizedDisplayName(userName)
          : _account.name;
      final nextEmail = userEmail != null
          ? (userEmail.trim().isEmpty ? '[Email]' : userEmail.trim())
          : _account.email;
      final nextAge = age ?? _account.age;
      final nextImage = profileImage != null
          ? _account.effectiveProfileImage(profileImage)
          : _account.effectiveProfileImage(_account.image);
      final since = _account.rowConfirmations;
      final exists = await _account.whileCurrent(
        _cloud.updateUser(
          id: uid,
          name: nextName,
          age: nextAge,
          // Device file paths stay local; the cloud row only ever holds
          // bundled asset references.
          profileImage: _account.cloudSafeProfileImage(nextImage),
          email: nextEmail == '[Email]' ? null : nextEmail,
        ),
      );
      if (!exists) {
        await _account.noteProfileRow(uid, exists: false, since: since);
        _notify();
        return false;
      }

      _account.name = nextName;
      _account.email = nextEmail;
      _account.age = nextAge;
      _account.image = nextImage;

      await _sync.persist();
      await _status.markSuccess('Profile updated');
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating user', e, stackTrace);
      return false;
    }
  }

  /// A link can sign in the member of this device again, for example while the
  /// backup is paused. Every other link needs an answer on the account screen.
  void onAccountLink() {
    if (_cloud.accountLink.value case VerifiedLink(:final profile)
        when _account.hasProfile &&
            !_account.isGuest &&
            profile.userId == _account.userId) {
      _cloud.useVerifiedAccount(profile);
      unawaited(_sync.syncPendingMutations());
      _notify();
    }
  }

  /// Ends the session that a link for a new password began. The link can belong
  /// to an account other than the one of the records, so nothing uses it. Only
  /// the member of this device stays signed in.
  Future<void> endPasswordRecovery() async {
    final profile = _cloud.endPasswordRecovery();
    if (profile == null) return;
    if (_account.isMember && profile.userId == _account.userId) {
      _cloud.useVerifiedAccount(profile);
      unawaited(_sync.syncPendingMutations());
    } else {
      await _cloud.endSessionOnDevice();
    }
    _notify();
  }

  /// Brings the answers on this device and in the account together. The
  /// latest one counts, so a consent withdrawn on another device ends here
  /// too. A failure changes nothing, and the next launch tries again.
  void saveConsentRecord() => unawaited(_syncConsentRecord());

  Future<void> _syncConsentRecord() async {
    if (_account.isOtherAccount) return;
    final owner = _cloud.hasFullAccount ? _cloud.cloudUserId : null;
    if (owner == null) return;
    final saved = await _cloud.readConsentRecord();
    // The person may have signed out in the meantime.
    if (saved == null || _cloud.cloudUserId != owner) return;
    final acceptance = LegalAcceptance.shared;
    await acceptance.merge(saved);
    final record = acceptance.toRecord();
    if (!mapEquals(saved, record)) await _cloud.saveConsentRecord(record);
  }

  // Deletion of the account.

  /// True when the last account deletion removed data rows but could not
  /// remove the auth sign-in identity (edge function not deployed). The UI
  /// reads this to tell the user the truth about what was deleted.
  bool accountDeletionWasPartial = false;

  /// True while the request runs. Until its answer, the account can still
  /// exist without that meaning anything.
  bool _isDeletingAccount = false;

  /// True when nobody knows yet whether the account was deleted.
  bool get isAccountDeletionUnconfirmed =>
      _account.deletion?.isConfirmed == false && !_isDeletingAccount;

  /// True when a deletion without an answer turned out to have failed.
  bool accountDeletionFailed = false;

  /// Notes that the account is gone. When that cannot be stored, it still
  /// counts until the app stops, and the next launch asks the server again.
  Future<void> _confirmAccountDeletion({required bool keepsRecords}) async {
    final deletion = (
      uid: _account.deletion?.uid ?? _account.userId ?? '',
      keepsRecords: keepsRecords,
      isConfirmed: true,
      askedAt: _account.deletion?.askedAt ?? DateTime.now(),
    );
    final removals = _account.removals;
    try {
      await _account.setDeletion(deletion);
    } catch (error, stackTrace) {
      if (removals == _account.removals) _account.deletion = deletion;
      _logger.error('The deletion was not noted', error, stackTrace);
    }
  }

  /// Whether the account [uid] is gone, or null when the server did not say.
  Future<bool?> _isAccountGone(String uid) async {
    bool isSignedIn() => _cloud.hasFullAccount && _cloud.cloudUserId == uid;
    if (!isSignedIn()) return null;
    try {
      final row = await _cloud.getUser(uid);
      // Without a session the server shows no rows at all.
      return isSignedIn() ? row == null : null;
    } catch (_) {
      return null;
    }
  }

  /// How long the server may still work on a deletion whose answer got lost.
  /// The platform stops a function after a few minutes. Until then, a row that
  /// is still there says nothing.
  static const Duration deletionTimeLimit = Duration(minutes: 10);

  /// Finds out how a deletion without an answer ended, and finishes it on this
  /// device or forgets it.
  Future<void> settleAccountDeletion({bool keepsSession = false}) =>
      _deletionSettling ??= _settleDeletion(
        keepsSession: keepsSession,
      ).whenComplete(() => _deletionSettling = null);

  Future<void>? _deletionSettling;

  Future<void> _settleDeletion({required bool keepsSession}) async {
    final deletion = _account.deletion;
    if (deletion == null || _isDeletingAccount) return;
    if (!deletion.isConfirmed) {
      final isGone = await _isAccountGone(deletion.uid);
      if (isGone == null || !identical(_account.deletion, deletion)) return;
      if (!isGone) {
        // The clock can have been set back, so the distance counts.
        final waited = DateTime.now().difference(deletion.askedAt).abs();
        if (waited < deletionTimeLimit) return;
        // An earlier version deleted the tables one by one and could stop
        // halfway. The queue then brings back what is missing in the account.
        await _sync.queueUnqueuedRecords();
        await _account.setDeletion(null);
        accountDeletionFailed = true;
        _notify();
        return;
      }
      await _confirmAccountDeletion(keepsRecords: deletion.keepsRecords);
    }
    await finishAccountDeletion(keepsSession: keepsSession);
  }

  /// Does on this device what the person asked for, after the account is gone.
  /// A step that fails is repeated at the next launch.
  Future<void> finishAccountDeletion({bool keepsSession = false}) async {
    final deletion = _account.deletion;
    // The person has signed out since.
    if (deletion == null) return;
    await (deletion.keepsRecords
        ? _continueAsGuest(keepsSession: keepsSession)
        : _eraseDevice(keepsSession: keepsSession));
  }

  /// Deletes the account of [uid] with everything stored in it.
  ///
  /// Returns whether the account is gone. When it is not known,
  /// [isAccountDeletionUnconfirmed] is true afterwards.
  Future<bool> _deleteOnlineAccount(
    String uid, {
    required bool keepsRecords,
  }) async {
    accountDeletionFailed = false;
    await _account.setDeletion((
      uid: uid,
      keepsRecords: keepsRecords,
      isConfirmed: false,
      askedAt: DateTime.now(),
    ));
    // A load that runs now could read the account while it is deleted.
    _account.epoch += 1;
    _account.ensuredUserRecordUid = null;
    _isDeletingAccount = true;
    try {
      final result = await _account.whileCurrent(_requestAccountDeletion(uid));
      final isGone = result == _Deletion.done
          ? true
          : await _account.whileCurrent(_isAccountGone(uid));
      if (isGone == null || (!isGone && result == _Deletion.unknown)) {
        return false;
      }
      if (!isGone) {
        accountDeletionWasPartial = false;
        await _account.setDeletion(null);
        return false;
      }
      await _confirmAccountDeletion(keepsRecords: keepsRecords);
      return true;
    } finally {
      _isDeletingAccount = false;
    }
  }

  Future<_Deletion> _requestAccountDeletion(String uid) async {
    accountDeletionWasPartial = false;
    // Prefer the delete_account edge function: it removes the auth
    // identity (email, OAuth linkage) as well as the data rows, which
    // the client cannot do with the publishable key alone.
    switch (await _cloud.deleteAccountViaFunction(uid)) {
      case AccountDeletionResult.failed:
        _logger.error('Server-side account deletion failed');
        return _Deletion.refused;
      case AccountDeletionResult.unknown:
        return _Deletion.unknown;
      case AccountDeletionResult.unavailable:
        // Function not deployed: delete the profile with all records. The
        // auth identity survives in this mode; surface that honestly
        // instead of claiming full deletion.
        _logger.warning(
          'delete_account function unavailable; deleting the profile only',
        );
        accountDeletionWasPartial = true;
        if (!await _cloud.deleteUser(uid)) {
          _logger.error('Failed to delete user from cloud database');
          return _Deletion.refused;
        }
      case AccountDeletionResult.partial:
        accountDeletionWasPartial = true;
      case AccountDeletionResult.deleted:
        accountDeletionWasPartial = false;
    }
    return _Deletion.done;
  }

  /// True when the last [stopOnlineStorage] deleted nothing because this
  /// device did not receive a complete copy of the records.
  bool accountCopyFailed = false;

  /// Withdraws the consent to store health data in an account.
  ///
  /// How many old Motion Coach results made the last [stopOnlineStorage] stop,
  /// because this device has no room for them. The person can then choose to go
  /// on without them.
  int resultsLeftOut = 0;

  /// The account and everything in it are deleted. The records on this device
  /// stay, and the person continues as a guest. Returns false when nothing was
  /// deleted, and [accountCopyFailed] then tells whether the reason was that
  /// not every record could be copied to this device. It also returns false
  /// while [isAccountDeletionUnconfirmed] is true.
  ///
  /// [losesOldResults] is the answer of the person after [resultsLeftOut] was
  /// more than 0.
  Future<bool> stopOnlineStorage({bool losesOldResults = false}) async {
    accountCopyFailed = false;
    resultsLeftOut = 0;
    if (_account.deletion case final deletion?) {
      try {
        if (!deletion.keepsRecords) {
          await _account.setDeletion((
            uid: deletion.uid,
            keepsRecords: true,
            isConfirmed: deletion.isConfirmed,
            askedAt: deletion.askedAt,
          ));
        }
        await settleAccountDeletion();
      } catch (error, stackTrace) {
        _logger.error('The deletion was not settled', error, stackTrace);
      }
      if (_account.deletion case final open?) return open.isConfirmed;
      if (_account.userId != deletion.uid) return true;
    }
    if (!_cloud.hasFullAccount) return false;
    // The account can hold records from another device, so they are copied
    // here before the only other copy is deleted.
    final uid = _account.loadOwner;
    final isLoaded = uid != null && await _sync.loadUser();
    final leftOut = isLoaded ? _sync.resultsLeftOut : 0;
    final isCopied =
        isLoaded &&
        (_sync.accountCopyIsComplete || (losesOldResults && leftOut > 0));
    if (!isCopied) {
      accountCopyFailed = true;
      resultsLeftOut = leftOut;
      return false;
    }
    try {
      if (!await _deleteOnlineAccount(uid, keepsRecords: true)) return false;
    } catch (error, stackTrace) {
      // Nothing was asked of the server, because that could not be noted here.
      _logger.error('The account was not deleted', error, stackTrace);
      return false;
    }
    await _continueAsGuest();
    return true;
  }

  /// Goes on without the account, and keeps every record that is here.
  ///
  /// It is the way out when nobody can sign in to the account anymore, or when
  /// it is not known whether it still exists. The account itself is not
  /// deleted. Returns whether the person is a guest now.
  Future<bool> continueWithoutAccount() async {
    if (!_account.mayContinueAsGuest || _isDeletingAccount) return false;
    // The marker lets the next launch finish what fails now.
    await _confirmAccountDeletion(keepsRecords: true);
    await _continueAsGuest();
    return !_account.isMember;
  }

  /// Turns this device into the one of a guest who has every record that is
  /// here. [keepsSession] is for someone who just signed in to a new account.
  Future<void> _continueAsGuest({bool keepsSession = false}) async {
    // Every caller has noted the deletion. Signing out forgets it, and nobody
    // is left to be a guest then.
    final left = _account.deletion?.uid;
    if (left == null) return;
    _sync.endAccountUse();
    final epoch = _account.epoch;
    void check() {
      if (epoch != _account.epoch) {
        throw StateError('The person signed out in the meantime');
      }
    }

    try {
      // The account can still have these records, and so can one that they were
      // in before. The marker of the deletion names it also when these steps
      // are repeated.
      if (left.isNotEmpty) await _account.noteLeftAccount(left);
      if (!keepsSession) {
        await _cloud.endSessionOnDevice();
        await SecureSessionStorage().removePersistedSession();
        await LegalAcceptance.shared.withdraw(LegalConsent.healthData);
      }
      await _community.forgetIdentity();
      check();
      _community.clearFeed();
      _account.email = '[Email]';
      _status.lastSyncAt = null;
      await _account.forgetAccount();
      await _motion.forgetAccount();
      check();
      await _account.setUID(_uuid.v4());
      check();
      await _account.setMode(AccountState.guestMode);
      check();
      // An account created later receives the records through the queue.
      await _sync.queueUnqueuedRecords();
      await _status.markPending('Saved on this device');
      await _sync.persist();
      await _account.setDeletion(null);
    } catch (e, stackTrace) {
      // The account is gone, so the person must not be told otherwise. The
      // next launch repeats these steps.
      _logger.error('Local cleanup after deletion failed', e, stackTrace);
    }
    _notify();
  }

  /// Erases this device, and asks nothing of the server. An account keeps its
  /// records. Needs no session and no connection.
  Future<bool> eraseDevice() async {
    accountDeletionWasPartial = false;
    try {
      return await _eraseDevice();
    } catch (e, stackTrace) {
      _logger.error('Error erasing this device', e, stackTrace);
      return false;
    }
  }

  /// Deletes the account with its records and erases this device. Without an
  /// account, or once the server said that it is gone, only this device has
  /// records.
  Future<bool> deleteAccount() async {
    if (_account.isGuest || _account.isAccountGone) return eraseDevice();
    try {
      // Without a session nothing can be asked of the server.
      final uid = _account.isOtherAccount || !_cloud.hasFullAccount
          ? null
          : _account.userId;
      if (uid == null) return false;
      if (!await _deleteOnlineAccount(uid, keepsRecords: false)) return false;
      await _eraseDevice();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting account', e, stackTrace);
      return false;
    }
  }

  /// Runs every one of [steps], also when one of them fails. Returns whether
  /// all succeeded.
  Future<bool> _runAll(List<Future<void> Function()> steps) async {
    var isComplete = true;
    for (final step in steps) {
      try {
        await step();
      } catch (error, stackTrace) {
        isComplete = false;
        _logger.error('One cleanup step failed', error, stackTrace);
      }
    }
    return isComplete;
  }

  // Erasing the device and signing out.

  /// Removes stored avatar files; prefs.clear() cannot touch the
  /// filesystem, so sign-out and deletion clean these explicitly.
  Future<void> _deleteStoredAvatarFiles() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final avatarDir = Directory('${directory.path}/avatars');
      if (await avatarDir.exists()) {
        await avatarDir.delete(recursive: true);
      }
    } catch (_) {
      // Filesystem unavailable in this environment.
    }
  }

  /// Removes the profile and every record of this person from memory, in one
  /// step without an await.
  void _forgetPerson() {
    _queue.forget();
    _sync.forgetStored();
    _records.clear();
    _practice.clear();
    _community.clearFeed();
    _account.clearProfile();
  }

  /// Removes everything that this app keeps on the device, and returns whether
  /// all of it is gone. After the deletion of an account, the next launch
  /// repeats an erasure that was not complete.
  Future<bool> _eraseDevice({bool keepsSession = false}) async {
    final deletion = _account.deletion;
    _sync.endAccountUse();

    _forgetPerson();
    _account.mode = null;
    _onErased();

    // Someone who just signed in to a new account agreed for that account.
    final consent = keepsSession ? LegalAcceptance.shared.toRecord() : null;
    final prefs = await SharedPreferences.getInstance();
    final isComplete = await _runAll([
      // First, because a reminder names a medication and nothing would remove
      // it anymore if the app stopped after the settings were gone.
      MedicationReminderService().forget,
      RestoreGuard(prefs).forget,
      _queue.engine.clear,
      () async {
        if (!await prefs.clear()) {
          throw StateError('The stored settings were not removed');
        }
      },
      CareFocusStore.shared.clear,
      LegalAcceptance.shared.clear,
      if (consent != null) () => LegalAcceptance.shared.merge(consent),
      CustomSymptomStore.shared.clear,
      SymptomDraftStore.shared.clear,
      // prefs.clear() removed the stored motion history, but the shared
      // in-memory instance still holds the decoded entries.
      _motion.clearHistory,
      MotionCoachPreferences.shared.load,
      // Rotate away the encryption key so any surviving ciphertext copies
      // are permanently unreadable, and drop the keystore-held auth session
      // for the deleted identity.
      _cacheStore.destroyKey,
      if (!keepsSession) ...[
        _cloud.endSessionOnDevice,
        SecureSessionStorage().removePersistedSession,
      ],
      _community.forgetIdentity,
      _deleteStoredAvatarFiles,
      sweepOrphanedRecordings,
    ]);
    if (!isComplete && deletion != null) {
      await _runAll([() => _account.setDeletion(deletion)]);
    }
    _status.clear();
    _sync.forgetStored();
    _records.invalidateAnalytics();

    _notify();
    return isComplete;
  }

  /// Sign out current user while preserving app preferences like theme.
  Future<bool> signOut() async {
    try {
      await _community.sendBlocks();
      final cloudSignedOut = await _cloud.signOut();
      _sync.endAccountUse();

      _forgetPerson();
      _onSignedOut();
      _community.consumeLastCommunityError();
      accountDeletionFailed = false;

      final prefs = await SharedPreferences.getInstance();
      await _runAll([
        // Pending reminders would name the medications of this person to the
        // next one. They go first, in case the app stops in between.
        MedicationReminderService().forget,
        RestoreGuard(prefs).forget,
        _queue.engine.clear,
        () => _account.setMode(null),
        CareFocusStore.shared.clear,
        LegalAcceptance.shared.clear,
        CustomSymptomStore.shared.clear,
        SymptomDraftStore.shared.clear,
        // The next person on this device makes the two choices about results
        // for themselves. LegalAcceptance.clear() removed the consents.
        for (final key in const <String>[
          'userID',
          RecordSync.localCacheKey,
          RecordSync.leftBehindKey,
          RecordSync.loadedKey,
          SharedPreferencesMutationJournalStore.defaultStorageKey,
          ...SetAside.textKeys,
          SetAside.deletedKey,
          AccountState.goneAccountKey,
          AccountState.leftAccountKey,
          AccountState.deletionKey,
          AccountState.signInMarkKey,
          SyncStatus.statusKey,
          SyncStatus.timestampKey,
          MotionBackup.legacyBulkDeletePendingKey,
          MotionCoachPreferences.syncResultsKey,
          MotionCoachPreferences.aiSummaryKey,
          MotionCoachPreferences.autoStartKey,
          MotionCoachPreferences.autoStartOfferedKey,
        ])
          () => prefs.remove(key),
        _community.forgetIdentity,
        // Health traces beyond the cache: the avatar file is outside prefs
        // entirely. Motion coach scores are motor-progression health data
        // under their own storage key, so they must not survive into the next
        // sign-in either.
        _motion.clearHistory,
        MotionCoachPreferences.shared.load,
        _deleteStoredAvatarFiles,
        sweepOrphanedRecordings,
      ]);
      _status.clear();
      _sync.forgetStored();
      _records.invalidateAnalytics();

      _notify();
      return cloudSignedOut;
    } catch (e, stackTrace) {
      _logger.error('Error signing out', e, stackTrace);
      return false;
    }
  }
}
