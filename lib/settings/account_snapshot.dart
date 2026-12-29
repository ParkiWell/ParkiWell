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

  /// Changes saved on this phone and not in the account yet.
  int waiting,

  /// Changes the server refused after repeated attempts.
  int refused,

  /// True when the account holds older records than this phone shows.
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

enum BackupState { onThisPhone, working, upToDate, waiting, attention }

/// The state of the backup in words a person can act on.
typedef BackupStatus = ({
  BackupState state,

  /// One or two words for a row in a list.
  String short,
  String title,

  /// A second line that adds a fact. Null when [title] says everything.
  String? detail,
});

/// Describes the backup from [account]. The most urgent fact wins, and a
/// date appears only for a backup that happened.
BackupStatus describeBackup(AccountSnapshot account, DateTime now) {
  if (account.isGuest) {
    return (
      state: BackupState.onThisPhone,
      short: 'This phone',
      title: 'Saved on this phone',
      detail: null,
    );
  }

  final last = account.lastBackup;
  final lastLine = last == null
      ? null
      : 'Last backed up ${relativeMoment(last, now)}';
  final waiting = account.waiting;

  if (account.syncing) {
    return (
      state: BackupState.working,
      short: 'Backing up',
      title: 'Backing up now',
      detail: null,
    );
  }
  if (account.refused > 0) {
    return (
      state: BackupState.attention,
      short: 'Needs a look',
      title: '${counted(account.refused, 'change')} could not be backed up',
      detail: 'Still saved on this phone',
    );
  }
  if (!account.online) {
    return (
      state: BackupState.waiting,
      short: 'Offline',
      title: 'You are offline',
      detail: waiting > 0
          ? '${counted(waiting, 'change')} will back up when you reconnect'
          : lastLine,
    );
  }
  if (!account.signedIn) {
    return (
      state: BackupState.attention,
      short: 'Paused',
      title: 'Backup is paused',
      detail: lastLine ?? 'New records stay on this phone for now',
    );
  }
  if (waiting > 0) {
    return (
      state: BackupState.waiting,
      short: '$waiting waiting',
      title: '${counted(waiting, 'change')} waiting to back up',
      detail: lastLine,
    );
  }
  if (last == null) {
    return (
      state: BackupState.waiting,
      short: 'Not yet',
      title: 'Not backed up yet',
      detail: null,
    );
  }
  return (
    state: BackupState.upToDate,
    short: 'Up to date',
    title: 'Backed up ${relativeMoment(last, now)}',
    detail: null,
  );
}
