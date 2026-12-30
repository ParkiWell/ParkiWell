import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A deletion of the account [uid] that was asked for at [askedAt]. It is
/// confirmed once nothing but this device is left to change.
typedef AccountDeletion = ({
  String uid,
  bool keepsRecords,
  bool isConfirmed,
  DateTime askedAt,
});

/// What a sign-in means for the records on this device.
enum SignInAdmission {
  /// They belong to this account.
  own,

  /// They belong to nobody, and go to this account.
  guest,

  /// Their account was deleted, and the same person has a new one. The records
  /// go to it.
  successor,

  /// They belong to someone else, or that cannot be ruled out.
  refused,
}

/// Who uses this device, and what may happen to the records on it.
///
/// Every other part of the state asks here, and decides none of this itself:
///
/// | Question | Answer |
/// |---|---|
/// | Whose records are these? | A member's until they sign out, delete the account, or continue without one, also while no session exists. Otherwise a guest's, and those belong to nobody: [isMember] |
/// | May an account that signs in have them? | [admit] |
/// | May they be sent? | Only to [backupOwner] |
/// | May the rows of an account replace them? | Only those of [loadOwner], and only while its profile row exists |
/// | Does the account still exist? | Only an answer of the server about its profile row changes what is known: [noteProfileRow] |
/// | May they keep their ids? | Yes, unless they go to another account than the one that the ids are from: [needsNewIds] |
/// | May work that is still running store them? | Not after they were removed: [removals] |
/// | May an answer of the server still change anything here? | Not after someone else began to use this device: [whileCurrent] |
/// | May they become a guest's? | [mayContinueAsGuest] |
/// | May they be removed? | After typed confirmation or sign-out, or when the person asked for that with a deletion that is confirmed |
///
/// The contact address of the profile decides nothing, because the person can
/// change it to any other, for example the one of a carer.
///
/// [AccountLifecycle] makes the changes that involve more than these fields.
class AccountState {
  AccountState({
    required CloudBackendService cloud,
    required Future<SharedPreferences> prefs,
  }) : _cloud = cloud,
       _prefs = prefs;

  final CloudBackendService _cloud;
  final Future<SharedPreferences> _prefs;

  String name = "[Name]";
  String email = "[Email]";
  int age = 0;
  static const String defaultImage = 'images/711128.png';
  String image = defaultImage;

  /// Whether [image] is a photo that the person selected. The account never has
  /// it, so nothing that comes from the account may take its place.
  bool get hasDevicePhoto => image.isNotEmpty && !image.startsWith('images/');
  int postNum = 0;
  bool firstTime = true;

  static const String _accountModeKey = 'parkiwell_account_mode_v1';
  static const String guestMode = 'guest';
  static const String memberMode = 'account';
  String? mode;

  /// The id stored with the records on this device: the one of their account,
  /// or a local one for a guest.
  String? userId;

  /// True when the records on this device belong to an account, also while no
  /// session for it exists. A profile without a stored mode counts as one,
  /// because its records could otherwise reach a stranger. Its owner can
  /// continue as a guest.
  bool get isMember =>
      mode == memberMode || (mode == null && hasProfile && _cloud.isConfigured);

  /// True while someone is signed in to an account that does not own the
  /// records on this device. Those records must not reach it.
  bool get isOtherAccount =>
      isMember &&
      userId != null &&
      _cloud.hasFullAccount &&
      _cloud.cloudUserId != userId;

  /// True when this person uses ParkiWell without an account. Their records
  /// stay on this device: the mutation journal uploads only under a real
  /// account, and it carries the records over if they create one later.
  bool get isGuest => !_cloud.hasFullAccount && !isMember;

  /// A fingerprint of the address with which the owner of the records signs
  /// in. The address itself is not stored unencrypted.
  String? _signInMark;
  static const String signInMarkKey = 'parkiwell_sign_in_mark_v1';

  String _markOf(String address) => sha256
      .convert(utf8.encode('$userId ${address.trim().toLowerCase()}'))
      .toString();

  /// Remembers with which address the account in use signs in.
  Future<void> noteSignInAddress() async {
    final address = _cloud.signInAddress;
    if (!isMember || isOtherAccount || address == null) return;
    final mark = _signInMark = _markOf(address);
    await (await _prefs).setString(signInMarkKey, mark);
  }

  /// Forgets what is known about the account, when the records stay here
  /// without it.
  Future<void> forgetAccount() async {
    _signInMark = null;
    _goneAccount = null;
    ensuredUserRecordUid = null;
    final prefs = await _prefs;
    await prefs.remove(signInMarkKey);
    await prefs.remove(goneAccountKey);
  }

  /// Decides what a sign-in to the account in use means for the records here.
  ///
  /// One address belongs to one account. The address of the owner with a new
  /// id therefore means that the earlier account was deleted.
  SignInAdmission admit() {
    if (!isMember) return SignInAdmission.guest;
    if (userId == null || userId == _cloud.cloudUserId) {
      return SignInAdmission.own;
    }
    final address = _cloud.signInAddress;
    return address != null && _markOf(address) == _signInMark
        ? SignInAdmission.successor
        : SignInAdmission.refused;
  }

  /// The account that the server last said has no profile row.
  String? _goneAccount;
  static const String goneAccountKey = 'parkiwell_account_gone_v1';

  /// True when the server said that the account of these records has no
  /// profile anymore. It was then deleted, on another device for example. This
  /// is stored, because signing out would remove the only copy of the records,
  /// also when the app was restarted without a connection.
  bool get isAccountGone =>
      isMember &&
      _goneAccount != null &&
      (userId == null || userId == _goneAccount);

  /// Counts how often the server confirmed a profile row.
  int rowConfirmations = 0;

  /// Notes what the server answered about the profile row of [uid]. A request
  /// that fails is no answer.
  ///
  /// [since] is [rowConfirmations] from before the request. A row that was
  /// confirmed after that is newer than an answer without one.
  Future<void> noteProfileRow(
    String uid, {
    required bool exists,
    int? since,
  }) async {
    if (exists) rowConfirmations += 1;
    if (!exists && since != null && since != rowConfirmations) return;
    if (userId != null && userId != uid) return;
    if (!exists) ensuredUserRecordUid = null;
    final gone = exists ? null : uid;
    if (gone == _goneAccount) return;
    _goneAccount = gone;
    final prefs = await _prefs;
    gone == null
        ? await prefs.remove(goneAccountKey)
        : await prefs.setString(goneAccountKey, gone);
  }

  /// The account whose ids the records of a guest have. It can still hold the
  /// same records: the person may have left it without deleting it, or have
  /// restored a backup file from another one.
  String? leftAccount;
  static const String leftAccountKey = 'parkiwell_left_account_v1';

  /// True when the records go to the account in use, and another one may have
  /// their ids. The server gives each id to one account and refuses it from
  /// every other.
  bool get needsNewIds =>
      leftAccount != null && leftAccount != _cloud.cloudUserId;

  /// Notes that the ids of the records belong to [uid].
  Future<void> noteLeftAccount(String uid) async {
    final before = removals;
    if (!await (await _prefs).setString(leftAccountKey, uid)) {
      throw StateError('The account of the ids was not stored');
    }
    if (before == removals) leftAccount = uid;
  }

  /// True when a member may keep the records and go on without the account.
  /// While the account works, they can delete it instead.
  bool get mayContinueAsGuest =>
      isMember && (!_cloud.hasFullAccount || deletion != null || isAccountGone);

  /// True once setup has finished on this device, with or without a name.
  bool get hasProfile => mode != null || name != '[Name]';

  /// True when [name] is one the person gave, and not a placeholder.
  bool get hasPersonalName =>
      name != '[Name]' && name.trim().isNotEmpty && name != unnamedMember;

  /// The first name for a greeting, or null without one.
  String? get firstName =>
      hasPersonalName ? name.trim().split(RegExp(r'\s+')).first : null;

  static const String unnamedMember = 'ParkiWell Member';

  Future<void> setMode(String? mode) async {
    this.mode = mode;
    final prefs = await _prefs;
    if (mode == null) {
      await prefs.remove(_accountModeKey);
    } else {
      await prefs.setString(_accountModeKey, mode);
    }
  }

  Future<void> setUID(String uid) async {
    userId = uid;
    final SharedPreferences prefs = await _prefs;
    await prefs.setString('userID', uid);
  }

  Future<String?> getUID() async {
    final SharedPreferences prefs = await _prefs;
    return prefs.getString('userID');
  }

  /// Reads what is stored about the account and the choice of a guest.
  Future<void> load() async {
    final prefs = await _prefs;
    mode = prefs.getString(_accountModeKey);
    userId = prefs.getString('userID');
    _signInMark = prefs.getString(signInMarkKey);
    _goneAccount = prefs.getString(goneAccountKey);
    leftAccount = prefs.getString(leftAccountKey);
    if (prefs.getStringList(deletionKey) case [
      final uid,
      final kind,
      final state,
      ...final rest,
    ]) {
      deletion = (
        uid: uid,
        keepsRecords: kind == 'keep',
        isConfirmed: state == 'gone',
        // An earlier version stored no time. Its request ended long ago.
        askedAt:
            DateTime.tryParse(rest.firstOrNull ?? '') ?? DateTime.utc(2000),
      );
    }
  }

  /// Counts how often the records were removed from this device, by signing out
  /// or erasing it. Work that began before must store nothing afterwards, or
  /// the next person would get the records of this one.
  int removals = 0;

  /// Puts the profile back to what it is before setup. [mode] stays, because
  /// it is stored and its owner removes both together.
  void clearProfile() {
    removals += 1;
    name = '[Name]';
    email = '[Email]';
    image = defaultImage;
    postNum = 0;
    firstTime = true;
    age = 0;
    userId = null;
    deletion = null;
    _goneAccount = null;
    leftAccount = null;
    _signInMark = null;
  }

  /// The account that may receive health records, or null.
  ///
  /// Every upload of health records checks this owner. A session alone is not
  /// enough: the person must also have accepted the current Terms and agreed
  /// to store health data in the account.
  /// It must also be the account of the records and of their ids, and no
  /// deletion of it may be under way.
  String? get backupOwner =>
      _cloud.hasFullAccount &&
          LegalAcceptance.shared.allowsAccountStorage &&
          deletion == null &&
          !isAccountGone &&
          !needsNewIds &&
          !isOtherAccount
      ? _cloud.cloudUserId
      : null;

  /// The account whose rows may replace the records here, or null. A guest who
  /// is signing in has a session already, and their records may not be queued.
  String? get loadOwner =>
      _cloud.hasFullAccount &&
          mode != guestMode &&
          deletion == null &&
          !isOtherAccount
      ? _cloud.cloudUserId
      : null;

  /// The account that the Motion Coach results on this device belong to, or
  /// null for a guest. Without a session, a new or deleted result waits in the
  /// queue for the next sign-in.
  String? get motionOwner => backupOwner ?? (isMember ? userId : null);

  /// The account that must learn that a Motion Coach result was deleted here.
  /// A guest can sign in again to the one they left, and it would otherwise
  /// bring the result back.
  String? get motionDeletionOwner => motionOwner ?? leftAccount;

  Future<String?> resolveUserId() async {
    if (isOtherAccount) return null;
    final storedUid = await getUID();
    final cloudUid = _cloud.cloudUserId;

    // The stored id belongs to the records here, so only a completed sign-in
    // replaces it.
    if (storedUid == null && cloudUid != null) await setUID(cloudUid);
    if (storedUid != null && !_cloud.hasFullAccount) return storedUid;
    return cloudUid ?? storedUid;
  }

  /// A deletion of the account [uid] that was asked for and whose end is not
  /// complete on this device. It is stored before the request, because the
  /// answer can get lost and the app can stop at any moment. While it is here,
  /// nothing is sent to the account, and its rows replace nothing.
  AccountDeletion? deletion;

  static const String deletionKey = 'parkiwell_account_deletion_v1';

  Future<void> setDeletion(AccountDeletion? deletion) async {
    final prefs = await _prefs;
    final before = removals;
    final isStored = deletion == null
        ? await prefs.remove(deletionKey)
        : await prefs.setStringList(deletionKey, <String>[
            deletion.uid,
            deletion.keepsRecords ? 'keep' : 'erase',
            deletion.isConfirmed ? 'gone' : 'asked',
            deletion.askedAt.toUtc().toIso8601String(),
          ]);
    if (!isStored && deletion != null) {
      throw StateError('The account deletion was not stored');
    }
    if (before == removals) this.deletion = deletion;
  }

  /// Counts sign-outs and other changes of who uses this device. A load that
  /// began before such a change must not write its rows afterwards.
  int epoch = 0;

  /// Waits for an [answer] of the server, and throws when it comes after
  /// someone else began to use this device. Every answer that is written to
  /// memory or to the device goes through this or compares [epoch] itself.
  Future<T> whileCurrent<T>(Future<T> answer) async {
    final before = epoch;
    final result = await answer;
    if (before != epoch) {
      throw StateError('The account changed before the server answered');
    }
    return result;
  }

  String normalizedDisplayName(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? unnamedMember : trimmed;
  }

  String effectiveProfileImage(String? candidate) {
    final trimmed = candidate?.trim() ?? '';
    return trimmed.isEmpty ? defaultImage : trimmed;
  }

  /// Only bundled asset references may be published to shared tables.
  /// Device file paths leak app sandbox identifiers to every reader, break
  /// on other devices, and go stale when the OS purges the picker cache.
  String cloudSafeProfileImage(String? candidate) {
    final value = effectiveProfileImage(candidate);
    return value.startsWith('images/') ? value : defaultImage;
  }

  String? ensuredUserRecordUid;

  /// Whether the account [uid] still has its profile row.
  ///
  /// Only a sign-in creates the row. Creating it here would make an account
  /// that was deleted look like an empty one, and its missing rows would then
  /// replace the records on this device.
  Future<bool> ensureCloudUserRecord(String uid) async {
    // Existence only needs proving once per session per uid.
    if (ensuredUserRecordUid == uid) return true;
    if (deletion != null || isOtherAccount) return false;
    final bool exists;
    final since = rowConfirmations;
    try {
      exists = await whileCurrent(_cloud.getUser(uid)) != null;
    } catch (_) {
      return false;
    }
    if (_cloud.cloudUserId != uid) return false;
    if (exists) ensuredUserRecordUid = uid;
    await noteProfileRow(uid, exists: exists, since: since);
    return exists;
  }
}
