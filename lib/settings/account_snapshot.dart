import '../singleton.dart';
import 'friendly_dates.dart';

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

  /// True when the account holds older records than this device shows.
  bool olderHistoryHidden,
});

typedef AccountReader = AccountSnapshot Function();

AccountSnapshot readAccountSnapshot() {
  final singleton = Singleton();
  final email = singleton.email.trim();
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
  bool lastAttemptFailed = false,
}) {
  if (account.isGuest) {
    return (
      state: BackupState.onThisDevice,
      short: 'On this device',
      title: 'Records stored on this device',
      detail:
          'Your records are not backed up to an account. If this device is '
          'lost or reset, you may lose them unless you have exported a backup '
          'file.',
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
      : 'Your last backup was ${relativeMoment(last, now)}.';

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
          : 'Sign in again to back up new records.',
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
          ? '$notBackedUp Check your connection and try again.'
          : 'Your records are still stored on this device. Check your '
                'connection and try again.',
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
  return (
    state: BackupState.upToDate,
    short: 'Backed up',
    title: 'Records backed up',
    detail: lastLine!,
  );
}
