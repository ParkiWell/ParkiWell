import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Who uses this device, and which account may receive their records.
///
/// It holds the profile, the choice between a guest and a member, and a
/// deletion of the account that is not complete. Every other part of the
/// state asks here before it sends anything. [AccountLifecycle] makes the
/// changes that involve more than these fields.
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
  String image = "images/711128.png";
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
  /// session for it exists. An address without a stored mode means the same.
  bool get isMember =>
      mode == memberMode || (mode == null && hasProfile && email != '[Email]');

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
  bool get isGuest {
    if (_cloud.hasFullAccount || mode == memberMode) return false;
    if (mode == guestMode) return true;
    // Profiles saved before the mode was stored. An email address with a
    // backend configured means the person signed up.
    return !_cloud.isConfigured || email == '[Email]';
  }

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
    if (prefs.getStringList(deletionKey) case [
      final uid,
      final kind,
      final state,
    ]) {
      deletion = (
        uid: uid,
        keepsRecords: kind == 'keep',
        isConfirmed: state == 'gone',
      );
    }
  }

  /// Puts the profile back to what it is before setup. [mode] stays, because
  /// it is stored and its owner removes both together.
  void clearProfile() {
    name = '[Name]';
    email = '[Email]';
    image = 'images/711128.png';
    postNum = 0;
    firstTime = true;
    age = 0;
    userId = null;
    deletion = null;
  }

  /// The account that may receive health records, or null.
  ///
  /// Every upload of health records checks this owner. A session alone is not
  /// enough: the person must also have accepted the current Terms and agreed
  /// to store health data in the account.
  /// It must also be the account of the records, and no deletion of it may be
  /// under way.
  String? get backupOwner =>
      _cloud.hasFullAccount &&
          LegalAcceptance.shared.allowsAccountStorage &&
          deletion == null &&
          !isOtherAccount
      ? _cloud.cloudUserId
      : null;

  /// The account that the Motion Coach results on this device belong to, or
  /// null for a guest. Without a session, a new or deleted result waits in the
  /// queue for the next sign-in.
  String? get motionOwner => backupOwner ?? (isMember ? userId : null);

  Future<String?> resolveUserId() async {
    if (isOtherAccount) return null;
    final storedUid = await getUID();
    final cloudUid = _cloud.cloudUserId;

    // A stored account ID must never be displaced by a session that is not a
    // full account. Adopting such an ID would delete the stored one and send
    // the person back to setup.
    if (storedUid != null &&
        cloudUid != null &&
        cloudUid != storedUid &&
        !_cloud.hasFullAccount) {
      return storedUid;
    }

    final resolvedUid = cloudUid ?? storedUid;
    if (resolvedUid != null && storedUid != resolvedUid) {
      await setUID(resolvedUid);
    }

    return resolvedUid;
  }

  /// A deletion of the account [uid] that was asked for and whose end is not
  /// complete on this device. It is stored before the request, because the
  /// answer can get lost and the app can stop at any moment. While it is here,
  /// nothing is sent to the account, and its rows replace nothing.
  ({String uid, bool keepsRecords, bool isConfirmed})? deletion;

  static const String deletionKey = 'parkiwell_account_deletion_v1';

  Future<void> setDeletion(
    ({String uid, bool keepsRecords, bool isConfirmed})? deletion,
  ) async {
    final prefs = await _prefs;
    final isStored = deletion == null
        ? await prefs.remove(deletionKey)
        : await prefs.setStringList(deletionKey, <String>[
            deletion.uid,
            deletion.keepsRecords ? 'keep' : 'erase',
            deletion.isConfirmed ? 'gone' : 'asked',
          ]);
    if (!isStored && deletion != null) {
      throw StateError('The account deletion was not stored');
    }
    this.deletion = deletion;
  }

  /// Counts sign-outs and other changes of who uses this device. A load that
  /// began before such a change must not write its rows afterwards.
  int epoch = 0;

  String normalizedDisplayName(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? unnamedMember : trimmed;
  }

  String effectiveProfileImage(String? candidate) {
    final trimmed = candidate?.trim() ?? '';
    return trimmed.isEmpty ? 'images/711128.png' : trimmed;
  }

  /// Only bundled asset references may be published to shared tables.
  /// Device file paths leak app sandbox identifiers to every reader, break
  /// on other devices, and go stale when the OS purges the picker cache.
  String cloudSafeProfileImage(String? candidate) {
    final value = effectiveProfileImage(candidate);
    return value.startsWith('images/') ? value : 'images/711128.png';
  }

  String? ensuredUserRecordUid;

  Future<bool> ensureCloudUserRecord(String uid) async {
    // Existence only needs proving once per session per uid; re-upserting
    // on every like and comment is a wasted round-trip.
    if (ensuredUserRecordUid == uid) return true;
    final ensured = await _ensureCloudUserRecordUncached(uid);
    if (ensured) ensuredUserRecordUid = uid;
    return ensured;
  }

  Future<bool> _ensureCloudUserRecordUncached(String uid) async {
    // A new row would look like an account that still exists.
    if (deletion != null || isOtherAccount) return false;
    return _cloud.upsertUser(
      id: uid,
      name: normalizedDisplayName(name == '[Name]' ? '' : name),
      age: age,
      profileImage: cloudSafeProfileImage(image),
      email: email == '[Email]' ? null : email,
    );
  }
}
