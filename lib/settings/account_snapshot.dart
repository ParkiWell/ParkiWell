import '../motion_coach/motion_coach_preferences.dart';
import '../motion_coach/motion_session_history.dart';
import '../singleton.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';

/// What the settings and profile screens show about the person and their
/// backup. Two snapshots with the same content are equal, so a screen can
/// skip a rebuild when a notification changed nothing it shows.
typedef AccountSnapshot = ({
  bool isGuest,

  /// False in a build with no backend. Such a build offers no account.
  bool accountsAvailable,

  /// True while the account has a live session.
  bool signedIn,
  String? name,
  String? email,
  bool online,
  bool syncing,
  DateTime? lastBackup,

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
    name: singleton.hasPersonalName ? singleton.name.trim() : null,
    email: email.isEmpty || email == '[Email]' ? null : email,
    online: singleton.isOnline,
    syncing: singleton.isSyncInProgress,
    lastBackup: singleton.lastSyncAt?.toLocal(),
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

  /// One to three words for a row in a list.
  String short,
  String title,

  /// What the state means for the records, and what to do about it.
  String detail,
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
  // Every other state says that the records are stored on this device.
  if (account.saveFailed) {
    return (
      state: BackupState.attention,
      short: 'Not saved',
      title: "Changes can't be saved",
      detail:
          "ParkiWell can't store your latest changes on this device right "
          'now. Restart the app. If the problem continues, contact support.',
    );
  }
  if (account.unopened) {
    return (
      state: BackupState.attention,
      short: 'Not readable',
      title: "Some records can't be opened",
      detail:
          'Your device is not letting ParkiWell open some earlier records or '
          'changes right now. They are still stored on this device'
          '${account.isGuest ? '' : ', and they may not be backed up'}. '
          'Restart your device, unlock it, and open ParkiWell again.',
    );
  }
  if (account.isGuest) {
    return (
      state: BackupState.onThisDevice,
      short: 'On this device',
      title: 'Records stored on this device',
      detail:
          'Your records are not backed up to an account. If this device is '
          'lost or reset, you may lose them unless you have exported a backup '
          'file. Moving to a new phone does not move your records. Export a '
          'backup file first'
          "${account.accountsAvailable ? ', or create an account' : ''}.",
    );
  }

  if (account.deletion == DeletionState.unconfirmed) {
    return (
      state: BackupState.attention,
      short: 'Paused',
      title: 'Account deletion not confirmed',
      detail:
          "ParkiWell couldn't confirm that your account was deleted. Your "
          'records are still stored on this device. '
          '${account.signedIn ? 'ParkiWell will check again when '
                    "you're connected to the internet." : 'Sign in again so '
                    'that ParkiWell can check, or continue without an '
                    'account.'}',
    );
  }
  if (account.deletion == DeletionState.gone) {
    return (
      state: BackupState.attention,
      short: 'No account',
      title: 'Your account no longer exists',
      detail:
          'It was deleted, for example on another device, so nothing can be '
          'backed up to it. Your records are still stored on this device. '
          'Continue without an account to keep using them.',
    );
  }

  final last = account.lastBackup;
  // Refused changes count too, because neither kind is in the account.
  final missing = account.waiting + account.refused;
  final changes = counted(missing, 'change');
  final notBackedUp =
      '$changes ${missing == 1 ? 'has' : 'have'} not been backed up. '
      '${missing == 1 ? 'It is' : 'They are'} still stored on this device.';
  final lastLine = last == null
      ? null
      : 'Your last backup was ${relativeMoment(last, now, is24Hour: is24Hour)}.';

  if (account.syncing) {
    return (
      state: BackupState.working,
      short: 'In progress',
      title: 'Backup in progress',
      detail: 'Your records are being copied to your account.',
    );
  }
  if (account.refused > 0) {
    return (
      state: BackupState.attention,
      short: 'Incomplete',
      title: 'Backup incomplete',
      detail: notBackedUp,
    );
  }
  if (!account.signedIn) {
    return (
      state: BackupState.attention,
      short: 'Paused',
      title: 'Backup paused',
      detail: missing > 0
          ? '$notBackedUp Sign in again to back up.'
          : 'Sign in again to back up new records. If you deleted your '
                'account, you can continue without one.',
    );
  }
  if (!account.online) {
    return (
      state: BackupState.waiting,
      short: 'Offline',
      title: 'Backup unavailable offline',
      detail: missing > 0
          ? '$changes will be backed up when you reconnect to the internet. '
                '${missing == 1 ? 'It is' : 'They are'} stored on this device '
                'until then.'
          : lastLine ?? 'Connect to the internet to back up your records.',
    );
  }
  if (lastAttemptFailed) {
    return (
      state: BackupState.attention,
      short: 'Failed',
      title: 'Backup failed',
      detail: missing > 0
          ? '$notBackedUp Try again in a few minutes.'
          : 'Your records are still stored on this device. Try again in a few '
                'minutes.',
    );
  }
  if (missing > 0) {
    return (
      state: BackupState.waiting,
      short: '$missing waiting',
      title: '$changes waiting to be backed up',
      detail:
          '${missing == 1 ? 'It is' : 'They are'} stored on this device. '
          'Back up now to add ${missing == 1 ? 'it' : 'them'} to your account.',
    );
  }
  if (account.deletion == DeletionState.failed) {
    return (
      state: BackupState.attention,
      short: 'Account active',
      title: 'Your account was not deleted',
      detail:
          'Your account is still active, and your records are backed up to it. '
          'If you still want to delete it, try again.',
    );
  }
  if (last == null) {
    return (
      state: BackupState.waiting,
      short: 'Not backed up',
      title: 'Not backed up yet',
      detail:
          'Your records are stored on this device. Back up now to copy them '
          'to your account.',
    );
  }
  final kept = account.resultsKeptHere;
  return (
    state: BackupState.upToDate,
    short: 'Backed up',
    title: account.resultsNotBackedUp
        ? 'Records backed up, except Motion Coach results'
        : kept > 0
        ? 'Records backed up, except some Motion Coach results'
        : 'Records backed up',
    detail: account.resultsNotBackedUp
        ? '$lastLine Backup of Motion Coach results is off, so new results are '
              'stored only on this device.'
        : kept > 0
        ? '$lastLine ${counted(kept, 'result')} from before you signed in '
              '${kept == 1 ? 'is' : 'are'} stored only on this device, because '
              'the Motion Coach history of your account was deleted after '
              '${kept == 1 ? 'it was' : 'they were'} made.'
        : lastLine!,
  );
}
