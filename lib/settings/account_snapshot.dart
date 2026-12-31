import '../legal/legal_acceptance.dart';
import '../motion_coach/motion_coach_preferences.dart';
import '../motion_coach/motion_session_history.dart';
import '../singleton.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';

/// What Profile and its pages show about the person and their backup. Two
/// snapshots with the same content are equal, so a screen can skip a rebuild when
/// a notification changed nothing it shows.
typedef AccountSnapshot = ({
  bool isGuest,

  /// False in a build with no backend. Such a build offers no account.
  bool accountsAvailable,

  /// True while the account has a live session.
  bool signedIn,

  /// False while a member has not agreed to storing health data in the account.
  /// Nothing new is sent to it then.
  bool storageAllowed,
  String? name,
  String? email,
  bool online,
  bool syncing,
  DateTime? lastBackup,

  /// When this device last read what the account has. Records from another device
  /// are here since then.
  DateTime? checkedAt,

  /// Changes stored on this device and not in the account yet.
  int waiting,

  /// Changes the server refused after repeated attempts.
  int refused,

  /// True when the account holds Motion Coach results that this device does
  /// not show.
  bool olderHistoryHidden,

  /// True when the last change could not be stored on this device.
  bool saveFailed,

  /// True when Motion Coach results on this device may be missing in the
  /// account, because their backup is off.
  bool resultsNotBackedUp,

  /// Motion Coach results that the account does not take, because its history
  /// was deleted after they were made.
  int resultsKeptHere,

  /// True while the device does not let the app open earlier records or
  /// changes. They are only on this device.
  bool unopened,

  /// True when the person can keep the records and go on without the account.
  bool mayLeaveAccount,

  /// What is known about a deletion of the account.
  DeletionState deletion,
});

enum DeletionState {
  none,

  /// It was asked for here, and the answer got lost.
  unconfirmed,

  /// It was asked for here, and the account still exists.
  failed,

  /// The account does not exist anymore, for example because it was deleted on
  /// another device.
  gone,
}

typedef AccountReader = AccountSnapshot Function();

AccountSnapshot readAccountSnapshot() {
  final singleton = Singleton();
  final email = singleton.email.trim();
  final results = MotionSessionHistory.shared;
  return (
    isGuest: singleton.isGuest,
    accountsAvailable: singleton.isCloudConfigured,
    signedIn: singleton.hasFullAccount,
    storageAllowed: LegalAcceptance.shared.allowsAccountStorage,
    name: singleton.hasPersonalName ? singleton.name.trim() : null,
    email: email.isEmpty || email == '[Email]' ? null : email,
    online: singleton.isOnline,
    syncing: singleton.isSyncInProgress,
    lastBackup: singleton.lastSyncAt?.toLocal(),
    checkedAt: singleton.accountCheckedAt?.toLocal(),
    waiting: singleton.pendingMutationCount,
    refused: singleton.deadLetteredMutations.length,
    olderHistoryHidden: singleton.historyMayBeTruncated,
    saveFailed: singleton.localPersistenceFailed,
    resultsNotBackedUp:
        !MotionCoachPreferences.shared.syncResultsEnabled &&
        (!results.isLoaded || results.entries.isNotEmpty),
    resultsKeptHere: singleton.resultsKeptHere,
    unopened: singleton.hasUnopenedRecords,
    mayLeaveAccount: singleton.mayContinueAsGuest,
    deletion: singleton.isAccountGone
        ? DeletionState.gone
        : singleton.isAccountDeletionUnconfirmed
        ? DeletionState.unconfirmed
        : singleton.accountDeletionFailed
        ? DeletionState.failed
        : DeletionState.none,
  );
}

enum BackupState { onThisDevice, working, upToDate, waiting, attention }

/// The state of the backup in words a person can act on.
typedef BackupStatus = ({
  BackupState state,

  /// A few words for a row in a list.
  String short,
  String title,

  /// Where the records are now, and what to do about it, in one or two lines.
  /// Empty when [title] already says it.
  String detail,

  /// When this device last read the account, for a state in which that says how
  /// current the records are.
  String? checked,
});

/// Describes the backup from [account]. The most urgent fact wins, and a
/// date appears only for a backup that happened.
///
/// [lastAttemptFailed] is true after a backup that the person started did not
/// finish.
BackupStatus describeBackup(
  AccountSnapshot account,
  DateTime now, {
  required bool is24Hour,
  bool lastAttemptFailed = false,
}) {
  String when(DateTime moment) =>
      relativeMoment(moment, now, is24Hour: is24Hour);
  final checked = switch (account.checkedAt) {
    final at? when account.signedIn => 'Last checked ${when(at)}.',
    _ => null,
  };
  BackupStatus status(
    BackupState state,
    String short,
    String title,
    String detail, {
    bool isCurrent = false,
  }) => (
    state: state,
    short: short,
    title: title,
    detail: detail,
    checked: isCurrent ? checked : null,
  );

  // Every other state says that the records are saved on this device.
  if (account.saveFailed) {
    return status(
      BackupState.attention,
      'Not saved',
      "Changes can't be saved",
      "ParkiWell can't save your latest changes on this device right now. "
          'Export a backup file to keep them, and then restart the app. If '
          "that doesn't help, contact us in Profile, under Help and about.",
    );
  }
  if (account.unopened) {
    return status(
      BackupState.attention,
      "Can't be opened",
      "Some records can't be opened",
      "Your device isn't letting ParkiWell open some earlier records or "
          "changes right now. They're still saved on this device"
          '${account.isGuest ? '' : ', but they may not be backed up'}. '
          'Restart your device, unlock it, and open ParkiWell again.',
    );
  }
  if (account.isGuest) {
    return status(
      BackupState.onThisDevice,
      'Only on this device',
      'Stored only on this device',
      "ParkiWell doesn't receive your health records. You'll lose them if this "
          "device is lost or reset, unless you have a backup.\nYour records won't automatically transfer to a new "
          'phone. Before you switch, export a backup file'
          '${account.accountsAvailable ? ' or create an account' : ''}.',
    );
  }

  if (account.deletion == DeletionState.unconfirmed) {
    return status(
      BackupState.attention,
      'Not confirmed',
      'Account deletion not confirmed',
      "ParkiWell couldn't confirm that your account was deleted. Your records "
          'are still saved on this device. '
          '${account.signedIn ? 'ParkiWell will check again when '
                    "you're online." : 'Sign in again so '
                    'that ParkiWell can check, or continue without an '
                    'account.'}',
    );
  }
  if (account.deletion == DeletionState.gone) {
    return status(
      BackupState.attention,
      'No account',
      'Your account is no longer available',
      'It may have been deleted on another device. Your records are still '
          'stored on this device, and you can keep using ParkiWell without an '
          'account.',
    );
  }

  // Refused changes count too, because neither kind is in the account.
  final missing = account.waiting + account.refused;
  final changes = counted(missing, 'change');
  final (theyAre, them) = missing == 1 ? ("It's", 'it') : ("They're", 'them');
  final areOnlyHere =
      "$changes ${missing == 1 ? "hasn't" : "haven't"} been backed up. "
      '$theyAre still saved on this device.';

  if (!account.signedIn) {
    return status(
      BackupState.attention,
      'Signed out',
      "You're signed out",
      missing > 0
          ? '$areOnlyHere Sign in again to back $them up.'
          : 'New records are saved only on this device. Sign in again to back '
                'them up. If you deleted your account, you can continue '
                'without one.',
    );
  }
  if (!account.storageAllowed) {
    return status(
      BackupState.attention,
      'Off',
      'Online backup is off',
      "New records are saved only on this device, because you haven't agreed "
          'to store health data online. Records already in your account will '
          'stay there.',
    );
  }
  if (account.syncing) {
    return status(
      BackupState.working,
      'In progress',
      'Backing up your records…',
      '',
    );
  }
  if (account.refused > 0) {
    return status(
      BackupState.attention,
      'Incomplete',
      'Backup incomplete',
      '$areOnlyHere Try again, or view the details.',
    );
  }

  final last = account.lastBackup;
  final lastLine = last == null ? null : 'Your last backup was ${when(last)}.';
  if (!account.online) {
    return status(
      BackupState.waiting,
      'Offline',
      "You're offline",
      missing > 0
          ? "$areOnlyHere ParkiWell will back $them up when you're online "
                'again.'
          : lastLine ?? 'Connect to the internet to back up your records.',
      isCurrent: true,
    );
  }
  if (lastAttemptFailed) {
    return status(
      BackupState.attention,
      'Failed',
      "Couldn't back up your records",
      '${missing > 0 ? areOnlyHere : "They're still saved on this device."} '
          'Try again in a few minutes.',
      isCurrent: true,
    );
  }
  if (missing > 0) {
    return status(
      BackupState.waiting,
      '$missing not backed up',
      '$changes not backed up yet',
      '$theyAre saved on this device. Back up now to save $them to your '
          'account.',
      isCurrent: true,
    );
  }
  if (account.deletion == DeletionState.failed) {
    return status(
      BackupState.attention,
      'Account active',
      "Your account wasn't deleted",
      "It's still active, and your records are backed up to it. If you still "
          'want to delete it, try again.',
    );
  }
  if (last == null) {
    return status(
      BackupState.waiting,
      'Not backed up',
      'Not backed up yet',
      'Your records are saved on this device. Back up now to save them to '
          'your account, too.',
    );
  }
  final kept = account.resultsKeptHere;
  final exceptions = account.resultsNotBackedUp
      ? ' Backup of Motion Coach results is off, so new results are saved only '
            'on this device.'
      : kept > 0
      ? ' ${counted(kept, 'result')} from before you signed in '
            '${kept == 1 ? 'is' : 'are'} saved only on this device. '
            "${kept == 1 ? "It wasn't" : "They weren't"} added to your account "
            'because the results there were deleted later.'
      : '';
  return status(
    BackupState.upToDate,
    'Backed up',
    account.resultsNotBackedUp
        ? 'Records backed up, except Motion Coach results'
        : kept > 0
        ? 'Records backed up, except some Motion Coach results'
        : 'Records backed up',
    '${checked == null ? lastLine! : 'Your records are saved on this device '
              'and in your account.'}$exceptions',
    isCurrent: true,
  );
}
