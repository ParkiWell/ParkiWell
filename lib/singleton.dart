import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/auth_failure.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/dose_log.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/feature_flags.dart';
import 'package:parkiwell/services/longitudinal_analytics.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/medication_schedule.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/open_work.dart';
import 'package:parkiwell/services/record_rows.dart' show SymptomRow;
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:parkiwell/services/saved_symptom.dart';
import 'package:parkiwell/services/set_aside.dart';
import 'package:parkiwell/state/account_lifecycle.dart';
import 'package:parkiwell/state/account_state.dart';
import 'package:parkiwell/state/backup_service.dart';
import 'package:parkiwell/state/change_queue.dart';
import 'package:parkiwell/state/community_store.dart';
import 'package:parkiwell/state/health_records.dart';
import 'package:parkiwell/state/motion_backup.dart';
import 'package:parkiwell/state/practice_log.dart';
import 'package:parkiwell/state/record_changes.dart';
import 'package:parkiwell/state/record_sync.dart';
import 'package:parkiwell/state/sync_status.dart';
import 'package:parkiwell/utils/app_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Every screen that selects a tab does it through the singleton.
export 'package:parkiwell/utils/app_tab.dart';
export 'package:parkiwell/state/record_changes.dart' show SavedPractice;

/// The state of the app, and the only part of it that screens use.
///
/// It starts everything in the right order and notifies the screens. The work
/// is in the classes under `lib/state`, and most members here pass a call on
/// to one of them:
///
/// | Class | Owns |
/// |---|---|
/// | [AccountState] | Who uses this device, and their profile |
/// | [AccountLifecycle] | Setup, sign-in, sign-out, and deletion |
/// | [HealthRecords] | The records in memory, and the insights from them |
/// | [PracticeLog] | Practice videos, finished sessions, and weekly goals |
/// | [RecordChanges] | Every change that a person makes to a record |
/// | [ChangeQueue] | The entries of the offline queue |
/// | [RecordSync] | Cache, queue, account, and restore in step |
/// | [BackupService] | Backup files |
/// | [MotionBackup] | Motion Coach results in the account |
/// | [CommunityStore] | The feed, drafts, and blocked members |
/// | [SyncStatus] | The connection, and the last backup |
class Singleton extends ChangeNotifier {
  factory Singleton() => _instance;
  static final Singleton _instance = Singleton._internal();

  /// Connects the parts. Each one only gets what it uses, and one that must
  /// start work in a later part gets a function for it.
  Singleton._internal() {
    _account = AccountState(cloud: _cloud, prefs: _prefs);
    _records = HealthRecords(account: _account, practice: _practice);
    final setAside = SetAside(_prefs, _cacheStore);
    _queue = ChangeQueue(_prefs, _cacheStore, setAside);
    _status = SyncStatus(
      prefs: _prefs,
      onReconnected: _onReconnected,
      notify: notifyListenersSafe,
    );
    _motion = MotionBackup(
      cloud: _cloud,
      prefs: _prefs,
      account: _account,
      queue: _queue,
      syncPendingMutations: syncPendingMutations,
    );
    _community = CommunityStore(
      cloud: _cloud,
      prefs: _prefs,
      cacheStore: _cacheStore,
      account: _account,
      status: _status,
      notify: notifyListenersSafe,
    );
    _sync = RecordSync(
      cloud: _cloud,
      prefs: _prefs,
      cacheStore: _cacheStore,
      account: _account,
      records: _records,
      practice: _practice,
      queue: _queue,
      setAside: setAside,
      status: _status,
      motion: _motion,
      community: _community,
      settleAccountDeletion: () => _lifecycle.settleAccountDeletion(),
      notify: notifyListenersSafe,
    );
    _backup = BackupService(
      cloud: _cloud,
      prefs: _prefs,
      account: _account,
      records: _records,
      practice: _practice,
      status: _status,
      motion: _motion,
      sync: _sync,
    );
    _changes = RecordChanges(
      records: _records,
      practice: _practice,
      queue: _queue,
      sync: _sync,
      notify: notifyListenersSafe,
    );
    _lifecycle = AccountLifecycle(
      cloud: _cloud,
      cacheStore: _cacheStore,
      account: _account,
      records: _records,
      practice: _practice,
      queue: _queue,
      status: _status,
      motion: _motion,
      community: _community,
      sync: _sync,
      onErased: () => hasExplicitTheme = false,
      onSignedOut: () => page = AppTab.home,
      notify: notifyListenersSafe,
    );
  }

  final Future<SharedPreferences> _prefs = SharedPreferences.getInstance();
  final CloudBackendService _cloud = CloudBackendService();
  final EncryptedCacheStore _cacheStore = EncryptedCacheStore();
  final AppLogger _logger = AppLogger();
  final PracticeLog _practice = PracticeLog();
  late final AccountState _account;
  late final HealthRecords _records;
  late final ChangeQueue _queue;
  late final SyncStatus _status;
  late final MotionBackup _motion;
  late final CommunityStore _community;
  late final RecordSync _sync;
  late final BackupService _backup;
  late final RecordChanges _changes;
  late final AccountLifecycle _lifecycle;

  void notifyListenersSafe() {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      notifyListeners();
    });
    // A post-frame callback only fires if a frame is produced; on an idle
    // screen (e.g. connectivity restored while nothing animates) the
    // notification would otherwise be deferred indefinitely.
    binding.ensureVisualUpdate();
  }

  bool _initialized = false;

  final Completer<void> _localReady = Completer<void>();

  /// Completes when the saved profile, records, and theme are in memory.
  /// Launch waits for this and not for the network.
  Future<void> get localReady => _localReady.future;

  Future<void> _loadLocalPreferences() async {
    await _step('account', _account.load);
    await _step('theme', () async {
      final savedDark = (await _prefs).getBool('theme');
      if (savedDark == null) return;
      hasExplicitTheme = true;
      colorMode = savedDark ? 1 : 0;
    });
    await _step('health priorities', CareFocusStore.shared.load);
    await _step('consent', LegalAcceptance.shared.load);
    await _step('custom symptoms', CustomSymptomStore.shared.load);
    await _step('results of a guest', _motion.load);
    final coaching = MotionCoachPreferences.shared;
    await _step('coaching settings', coaching.load);
    var backsUpResults = coaching.syncResultsEnabled;
    coaching.addListener(() {
      final isTurnedOn = !backsUpResults && coaching.syncResultsEnabled;
      backsUpResults = coaching.syncResultsEnabled;
      // The load queues the results that the account does not have yet.
      if (isTurnedOn && _account.backupOwner != null) unawaited(loadUser());
    });
  }

  /// Reads what is stored on this device, and then connects to the account.
  ///
  /// The order matters. An unfinished restore is undone before anything reads
  /// the values it changed. The cache is read before the changes of the queue,
  /// which are newer, and [localReady] completes only when both are in memory.
  ///
  /// Each step runs on its own. One store that cannot be read or written must
  /// not keep the others from memory: the app would look empty, and the next
  /// save would replace what is stored.
  Future<void> initialize({bool isProduction = false}) async {
    if (_initialized) return;

    _logger.init(isProduction: isProduction);
    await _step('unfinished restore', () async {
      await RestoreGuard(await _prefs).rollBack();
    });
    await _step('queue', _queue.engine.initialize);
    for (final mutation in _queue.engine.pendingMutations) {
      _queue.observeTimestamp(mutation.clientUpdatedAt);
    }
    await _loadLocalPreferences();
    await _step('backup status', _status.load);
    await _step('records', _sync.hydrate);
    await _step('changes', () async {
      _sync.applyQueue();
    });
    await _step('set aside records', _sync.recoverSetAside);
    if (_account.deletion?.isConfirmed ?? false) {
      await _step('account deletion', _lifecycle.finishAccountDeletion);
    }
    if (!_localReady.isCompleted) _localReady.complete();
    await _step('connection', _connect);
    _initialized = true;
    _logger.info('Singleton initialized');
  }

  /// Runs one part of the start. A part that fails is logged.
  Future<void> _step(String name, Future<void> Function() start) async {
    try {
      await start();
    } catch (error, stackTrace) {
      _logger.error('Start of $name failed', error, stackTrace);
    }
  }

  /// Connects to the account, after the records of this device are in memory.
  Future<void> _connect() async {
    OpenWork.shared.watchTouch();
    await _step('reminders', () async => _watchMedicationReminders());
    if (_queue.engine.pendingCount > 0) {
      await _sync.persist();
    }
    await _status.watchConnectivity();
    _cloud.accountLink.addListener(_lifecycle.onAccountLink);
    // Only a device where an account was in use may resume a session. A guest,
    // and the first launch after a reinstall, start without one.
    await _cloud.initialize(
      keepSession:
          _account.mode != AccountState.guestMode &&
          (hasProfile || await getUID() != null),
    );
    // Kill-switch flags: hydrate the cache now, refresh in the background.
    // Neither step may block startup or require connectivity.
    await _step('feature flags', FeatureFlags.shared.load);
    unawaited(FeatureFlags.shared.refresh(_cloud));
    if (_cloud.hasFullAccount && _account.mode != AccountState.memberMode) {
      await _account.setMode(AccountState.memberMode);
    }
    // The app can stop between a sign-in and the answer to it.
    if (_account.isOtherAccount) {
      // A link for a new password still needs its session.
      _cloud.isPasswordRecoveryPending
          ? _cloud.releaseAccount()
          : await _cloud.endSessionOnDevice();
    }
    await _account.noteSignInAddress();
    // Covers a record that could not be saved when the person answered.
    saveConsentRecord();
    if (hasProfile && isGuest) {
      await _status.markPending('Saved on this device');
    } else if (_cloud.isEnabled) {
      await _sync.replayPendingMutations();
      if (_queue.engine.pendingCount == 0) {
        // Nothing was copied, so the time of the last backup stays.
        await _status.markPending('Cloud connected');
      } else {
        await _status.markPending(
          '${_queue.engine.pendingCount} changes pending',
        );
      }
    } else if (_sync.hasHydratedLocalCache) {
      await _status.markPending('Cloud unavailable - using local cache');
    } else {
      await _status.markFailure('Cloud unavailable');
    }
  }

  void _onReconnected() {
    if (!_initialized || !_cloud.isEnabled) return;
    unawaited(syncPendingMutations().then((_) => _sync.refreshIfStale()));
  }

  /// Reads the account again on a device that stays open, such as a tablet on a
  /// table. The clock on Home calls this every minute.
  void refreshWhileOpen() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!_initialized || state != AppLifecycleState.resumed) return;
    unawaited(_sync.refreshWhileOpen());
  }

  AppLifecycleListener? _reminderLifecycle;
  String? _remindedSchedule;

  /// Keeps the reminders right while the app runs. A schedule can also change
  /// through a restore or on another device, and the time zone and the
  /// permission can change while the app is in the background.
  void _watchMedicationReminders() {
    _reminderLifecycle ??= AppLifecycleListener(
      onResume: () {
        if (_records.followTimeZone()) notifyListenersSafe();
        _refreshReminders();
        unawaited(
          _step('set aside records', _sync.recoverSetAside).then((_) {
            if (_initialized) return _sync.refreshIfStale();
          }),
        );
      },
    );
    addListener(() {
      if (jsonEncode(schedule) != _remindedSchedule) _refreshReminders();
    });
    _refreshReminders();
  }

  void _refreshReminders() {
    // Records that could not be read yet look like an empty schedule, and
    // must not remove the reminders of the real one.
    if (schedule.isEmpty && !_sync.hasHydratedLocalCache) return;
    _remindedSchedule = jsonEncode(schedule);
    unawaited(MedicationReminderService().refresh(schedule));
  }

  // Navigation and appearance.

  /// The selected tab. It is not stored, so the app starts on Home.
  AppTab page = AppTab.home;

  /// The view that a link asked for, until its tab takes it.
  TabView? _wantedView;

  /// Selects [tab] with the view that it showed last.
  void setPage(AppTab tab) {
    page = tab;
    _wantedView = null;
    notifyListenersSafe();
  }

  /// Selects the tab of [view] and shows that view in it.
  void openView(TabView view) {
    page = view.tab;
    _wantedView = view;
    notifyListenersSafe();
  }

  /// The view that [tab] has to show now, or null. It is given once. A tab asks
  /// when it is built and whenever this object notifies.
  TabView? takeView(AppTab tab) {
    final view = _wantedView;
    if (view?.tab != tab) return null;
    _wantedView = null;
    return view;
  }

  int colorMode = 0;

  /// False until the user explicitly picks a theme; the app follows the OS
  /// light/dark setting in the meantime, which matters for the light
  /// sensitivity common in this population.
  bool hasExplicitTheme = false;

  /// Follows the device appearance again and forgets the saved choice.
  Future<void> useSystemTheme() async {
    hasExplicitTheme = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('theme');
    notifyListenersSafe();
  }

  void switchColorTheme(bool isDark) {
    hasExplicitTheme = true;
    colorMode = isDark ? 1 : 0;
    unawaited(_storeTheme(isDark));
    notifyListenersSafe();
  }

  Future<void> _storeTheme(bool isDark) async {
    final prefs = await _prefs;
    await prefs.setBool('theme', isDark);
  }

  // Account and profile.

  String get name => _account.name;
  set name(String value) => _account.name = value;
  String get email => _account.email;
  set email(String value) => _account.email = value;
  int get age => _account.age;
  set age(int value) => _account.age = value;
  String get image => _account.image;
  set image(String value) => _account.image = value;
  int get postNum => _account.postNum;
  set postNum(int value) => _account.postNum = value;
  bool get firstTime => _account.firstTime;
  set firstTime(bool value) => _account.firstTime = value;

  void setFirstTime(bool b) {
    firstTime = b;
    _sync.persist();
    notifyListenersSafe();
  }

  void setName(String n) {
    name = n;
    _sync.persist();
    notifyListenersSafe();
  }

  /// See [AccountState.isGuest].
  bool get isGuest => _account.isGuest;
  bool get hasProfile => _account.hasProfile;

  /// Whether a guest used an account before. It can still have their records.
  bool get hasLeftAccount => _account.leftAccount != null;

  /// Whether an account can have records of this person. One that is gone counts
  /// too, because a sign-in on another device can make it again.
  bool get mayHaveAccountRecords => _account.isMember || hasLeftAccount;
  bool get hasPersonalName => _account.hasPersonalName;
  String? get firstName => _account.firstName;
  Future<void> setUID(String uid) => _account.setUID(uid);
  Future<String?> getUID() => _account.getUID();

  bool get isCloudConnected => _cloud.isEnabled;
  bool get isCloudConfigured => _cloud.isConfigured;

  /// True only under a real signed-in account (not the anonymous
  /// bootstrap session). Community features require this.
  bool get hasFullAccount => _cloud.hasFullAccount;
  String? get cloudSessionUserId => _cloud.cloudUserId;

  /// The last link from an email that nobody has answered.
  ValueListenable<AccountLink?> get accountLink => _cloud.accountLink;
  Stream<void> get passwordRecoveryEvents => _cloud.passwordRecoveryEvents;
  bool get isPasswordRecoveryPending => _cloud.isPasswordRecoveryPending;

  Future<CloudAuthProfile?> signInWithGoogle() => _cloud.signInWithGoogle();
  void cancelGoogleSignIn() => _cloud.cancelGoogleSignIn();
  Future<CloudAuthProfile?> signInWithApple() => _cloud.signInWithApple();
  Future<CloudAuthProfile?> signUpWithEmailPassword({
    required String email,
    required String password,
  }) => _cloud.signUpWithEmailPassword(email: email, password: password);
  Future<CloudAuthProfile?> signInWithEmailPassword({
    required String email,
    required String password,
  }) => _cloud.signInWithEmailPassword(email: email, password: password);
  Future<bool?> isCurrentUserEmailVerified() async =>
      _cloud.isCurrentUserEmailVerified();
  Future<bool> resendEmailVerification(String email) =>
      _cloud.resendEmailVerification(email);
  Future<bool> requestPasswordReset(String email) =>
      _cloud.requestPasswordReset(email);
  Future<bool> updatePassword(String password) =>
      _cloud.updatePassword(password);

  Future<void> endPasswordRecovery() => _lifecycle.endPasswordRecovery();

  /// See [AccountLifecycle.signInFailure].
  AuthFailure? get signInFailure => _lifecycle.signInFailure;
  Future<bool> createOrSyncAuthenticatedUser({
    required String displayName,
    String? userEmail,
    String? profileImage,
    bool preferExistingName = false,
  }) => _lifecycle.createOrSyncAuthenticatedUser(
    displayName: displayName,
    userEmail: userEmail,
    profileImage: profileImage,
    preferExistingName: preferExistingName,
  );
  Future<bool> createLocalOnlyUser({
    String displayName = '',
    String? userEmail,
    String? profileImage,
  }) => _lifecycle.createLocalOnlyUser(
    displayName: displayName,
    userEmail: userEmail,
    profileImage: profileImage,
  );
  Future<bool> updateUser({
    String? userName,
    int? age,
    String? profileImage,
    String? userEmail,
  }) => _lifecycle.updateUser(
    userName: userName,
    age: age,
    profileImage: profileImage,
    userEmail: userEmail,
  );
  void saveConsentRecord() => _lifecycle.saveConsentRecord();
  Future<bool> signOut() => _lifecycle.signOut();

  /// See [AccountLifecycle] for what each of these means.
  bool get accountDeletionWasPartial => _lifecycle.accountDeletionWasPartial;
  set accountDeletionWasPartial(bool value) =>
      _lifecycle.accountDeletionWasPartial = value;
  bool get isAccountDeletionUnconfirmed =>
      _lifecycle.isAccountDeletionUnconfirmed;
  bool get accountDeletionFailed => _lifecycle.accountDeletionFailed;
  bool get accountCopyFailed => _lifecycle.accountCopyFailed;
  Future<bool> stopOnlineStorage() => _lifecycle.stopOnlineStorage();

  /// See [AccountState.isAccountGone].
  bool get isAccountGone => _account.isAccountGone;

  /// See [AccountState.mayContinueAsGuest].
  bool get mayContinueAsGuest => _account.mayContinueAsGuest;
  Future<bool> continueWithoutAccount() => _lifecycle.continueWithoutAccount();
  Future<bool> eraseDevice() => _lifecycle.eraseDevice();
  Future<bool> deleteAccount() => _lifecycle.deleteAccount();

  // Health records.

  /// See [HealthRecords.log].
  List<List<String>> get log => _records.log;
  set log(List<List<String>> value) => _records.log = value;
  List<String> get logIDs => _records.logIDs;
  set logIDs(List<String> value) => _records.logIDs = value;

  /// See [HealthRecords.readSymptoms].
  List<SavedSymptom> readSymptoms({int? limit}) =>
      _records.readSymptoms(limit: limit);

  /// See [HealthRecords.findSymptom].
  SavedSymptom? findSymptom(String id) => _records.findSymptom(id);

  /// See [HealthRecords.schedule].
  List<List<String>> get schedule => _records.schedule;
  set schedule(List<List<String>> value) => _records.schedule = value;
  List<String> get scheduleIDs => _records.scheduleIDs;
  set scheduleIDs(List<String> value) => _records.scheduleIDs = value;
  List<Map<String, dynamic>> get medicationEvents => _records.medicationEvents;

  /// See [HealthRecords.doses].
  DoseLog get doses => _records.doses;

  /// Changes with every change of a record. A screen compares it to skip the
  /// notifications that do not concern the records.
  int get healthDataVersion => _records.healthDataVersion;
  LongitudinalAnalyticsResult get longitudinalInsights =>
      _records.longitudinalInsights;
  void sortTime() => _records.sortTime();

  Future<String?> saveLog(String time, String symptom, String severity) =>
      _changes.saveLog(time, symptom, severity);

  /// See [RecordChanges.saveLogs].
  Future<bool> saveLogs(Map<String, SymptomRow> entries) =>
      _changes.saveLogs(entries);

  /// See [RecordChanges.deleteLogs].
  Future<bool> deleteLogs(Set<String> ids) => _changes.deleteLogs(ids);

  /// [opened] has the same fields as the form began with. The ones that did not
  /// change then keep what another device wrote: see [keepOtherChanges].
  Future<bool> updateLogEntryById(
    String logId,
    String time,
    String symptom,
    String severity, {
    List<String>? opened,
  }) {
    final [newTime, newSymptom, newSeverity] = _merged(
      [time, symptom, severity],
      opened,
      _rowOf(logId, logIDs, log),
    );
    return _changes.updateLogEntryById(logId, newTime, newSymptom, newSeverity);
  }

  static List<String>? _rowOf(
    String id,
    List<String> ids,
    List<List<String>> rows,
  ) {
    final index = ids.indexOf(id);
    return index < 0 || index >= rows.length ? null : rows[index];
  }

  static List<String> _merged(
    List<String> edited,
    List<String>? opened,
    List<String>? current,
  ) => opened == null || current == null
      ? edited
      : keepOtherChanges(edited, opened: opened, current: current);
  Future<bool> deleteLogById(String logId) => _changes.deleteLogById(logId);

  Future<String?> saveSchedule(
    String medName,
    String details,
    String days, {
    String doseTimes = '',
    String? id,
    DateTime? now,
  }) => _changes.saveSchedule(
    medName,
    details,
    days,
    doseTimes: doseTimes,
    id: id,
    now: now,
  );

  /// See [RecordChanges.asksWhenTimesStart].
  bool asksWhenTimesStart(
    String scheduleId, {
    required String days,
    required String doseTimes,
    List<String>? opened,
    DateTime? now,
  }) {
    final [_, _, newDays, newTimes] = _mergedSchedule(scheduleId, [
      '',
      '',
      days,
      doseTimes,
    ], opened);
    return _changes.asksWhenTimesStart(
      scheduleId,
      days: newDays,
      doseTimes: newTimes,
      now: now,
    );
  }

  /// See [RecordChanges.updateScheduleEntryById].
  Future<bool> updateScheduleEntryById(
    String scheduleId,
    String medName,
    String details,
    String days, {
    String doseTimes = '',
    NewTimesStart start = NewTimesStart.tomorrow,
    List<String>? opened,
    DateTime? now,
  }) {
    final [newName, newDetails, newDays, newTimes] = _mergedSchedule(
      scheduleId,
      [medName, details, days, doseTimes],
      opened,
    );
    return _changes.updateScheduleEntryById(
      scheduleId,
      newName,
      newDetails,
      newDays,
      doseTimes: newTimes,
      start: start,
      now: now,
    );
  }

  /// See [RecordChanges.stopMedication].
  Future<bool> stopMedication(String scheduleId, {DateTime? now}) =>
      _changes.stopMedication(scheduleId, now: now);

  /// See [RecordChanges.restartMedication].
  Future<bool> restartMedication(String scheduleId, {DateTime? now}) =>
      _changes.restartMedication(scheduleId, now: now);

  List<String> _mergedSchedule(
    String scheduleId,
    List<String> edited,
    List<String>? opened,
  ) {
    final row = _rowOf(scheduleId, scheduleIDs, schedule);
    return _merged(
      edited,
      opened,
      // A medication without set times has a shorter row.
      row == null
          ? null
          : [
              for (var i = 0; i < 4; i += 1)
                if (i < row.length) row[i] else '',
            ],
    );
  }

  Future<bool> deleteScheduleEntryById(String scheduleId) =>
      _changes.deleteScheduleEntryById(scheduleId);

  /// See [RecordChanges.recordDose].
  Future<DoseWrite> recordDose(
    String scheduleId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? slot,
    DateTime? day,
    DateTime? takenAt,
    bool isConfirmed = false,
    Set<String> savedTogether = const {},
  }) => _changes.recordDose(
    scheduleId,
    mark: mark,
    now: now,
    slot: slot,
    day: day,
    takenAt: takenAt,
    isConfirmed: isConfirmed,
    savedTogether: savedTogether,
  );
  Future<DoseWrite> changeDose(
    String eventId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? takenAt,
    bool isConfirmed = false,
    Set<String> savedTogether = const {},
  }) => _changes.changeDose(
    eventId,
    mark: mark,
    now: now,
    takenAt: takenAt,
    isConfirmed: isConfirmed,
    savedTogether: savedTogether,
  );

  /// See [RecordChanges.keepOneDose].
  Future<DoseWrite?> keepOneDose(
    String scheduleId, {
    required DateTime now,
    required DateTime time,
    DateTime? slot,
    DateTime? day,
    Set<String> savedTogether = const {},
  }) => _changes.keepOneDose(
    scheduleId,
    now: now,
    time: time,
    slot: slot,
    day: day,
    savedTogether: savedTogether,
  );
  Future<DoseWrite> undoDose(DoseChange change) => _changes.undoDose(change);
  bool isLatestDoseChange(DoseChange change) =>
      _changes.isLatestDoseChange(change);

  // Practice and Motion Coach.

  static const String recoveryTypePhysical = PracticeLog.recoveryTypePhysical;
  static const String recoveryTypeSpeech = PracticeLog.recoveryTypeSpeech;

  Map<String, List<String>> get speeches => _practice.speeches;
  Map<String, List<String>> get exercises => _practice.exercises;
  List<Map<String, dynamic>> get recoverySessions => _practice.recoverySessions;
  int get weeklySpeechExerciseGoal => _practice.weeklySpeechExerciseGoal;
  set weeklySpeechExerciseGoal(int value) =>
      _practice.weeklySpeechExerciseGoal = value;
  int get weeklyPhysicalExerciseGoal => _practice.weeklyPhysicalExerciseGoal;
  set weeklyPhysicalExerciseGoal(int value) =>
      _practice.weeklyPhysicalExerciseGoal = value;
  int exerciseSessionCountForVideo(String videoId) =>
      _practice.exerciseSessionCountForVideo(videoId);
  int speechSessionCountForVideo(String videoId) =>
      _practice.speechSessionCountForVideo(videoId);
  Map<String, List<String>> get suggestedExerciseVideos =>
      _practice.suggestedExerciseVideos;
  Map<String, List<String>> get suggestedSpeechVideos =>
      _practice.suggestedSpeechVideos;
  List<String> recommendedPhysicalExerciseIds({int limit = 2}) =>
      _practice.recommendedPhysicalExerciseIds(limit: limit);
  List<String> recommendedSpeechExerciseIds({int limit = 1}) =>
      _practice.recommendedSpeechExerciseIds(limit: limit);
  String? normalizeYouTubeVideoId(String input) =>
      _practice.normalizeYouTubeVideoId(input);

  Future<bool> setTherapyGoals({
    required int weeklySpeech,
    required int weeklyPhysical,
  }) => _changes.setTherapyGoals(
    weeklySpeech: weeklySpeech,
    weeklyPhysical: weeklyPhysical,
  );
  Future<SavedPractice?> recordPhysicalExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) =>
      _changes.recordPhysicalExerciseSession(videoId, completedAt: completedAt);
  Future<SavedPractice?> recordSpeechExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) => _changes.recordSpeechExerciseSession(videoId, completedAt: completedAt);
  Future<void> recordMotionCoachSession({
    required String routineId,
    required String title,
    DateTime? completedAt,
    String? recordId,
  }) => _changes.recordMotionCoachSession(
    routineId: routineId,
    title: title,
    completedAt: completedAt,
    recordId: recordId,
  );
  Future<bool> deleteRecoverySessionById(String id) =>
      _changes.deleteRecoverySessionById(id);

  Future<void> queueMotionSessionSync({
    required MotionSessionRecord record,
    required Map<String, Object?> evaluation,
  }) => _motion.queueMotionSessionSync(record: record, evaluation: evaluation);
  Future<bool> deleteMotionSession(String id) =>
      _motion.deleteMotionSession(id);
  Future<void> deleteAllMotionSessions({MotionSessionHistory? history}) =>
      _motion.deleteAllMotionSessions(history: history);

  // Backup and synchronization.

  bool get isOnline => _status.isOnline;
  DateTime? get lastSyncAt => _status.lastSyncAt;
  bool get isSyncInProgress => _sync.isSyncInProgress;

  /// See [RecordSync.isSaving].
  @visibleForTesting
  bool get isSaving => _sync.isSaving;

  /// See [RecordSync.localPersistenceFailed].
  bool get localPersistenceFailed => _sync.localPersistenceFailed;
  set localPersistenceFailed(bool value) =>
      _sync.localPersistenceFailed = value;
  bool get historyMayBeTruncated => _sync.historyMayBeTruncated;

  /// See [RecordSync.hasUnopenedRecords].
  bool get hasUnopenedRecords => _sync.hasUnopenedRecords;

  /// See [RecordSync.leftBehind].
  ValueListenable<LeftBehind?> get leftBehind => _sync.leftBehind;
  Future<void> dismissLeftBehind() => _sync.dismissLeftBehind();

  /// See [MotionBackup.keptHereCount].
  int get resultsKeptHere => _motion.keptHereCount;
  bool get profileConfirmedAbsent => _sync.profileConfirmedAbsent;
  int get pendingMutationCount => _queue.engine.pendingCount;
  List<SyncMutation> get deadLetteredMutations => _sync.deadLetteredMutations;
  Future<int> retryDeadLetteredMutations() =>
      _sync.retryDeadLetteredMutations();
  Future<void> discardDeadLetteredMutations() =>
      _sync.discardDeadLetteredMutations();
  Future<bool> syncPendingMutations() => _sync.syncPendingMutations();
  Future<bool> loadUser() => _sync.loadUser();

  /// See [RecordSync.accountCheckedAt].
  DateTime? get accountCheckedAt => _sync.accountCheckedAt;

  /// See [RecordSync.isAccountFresh].
  bool get isAccountFresh => _sync.isAccountFresh;

  /// See [RecordSync.backUpNow].
  Future<bool> backUpNow() => _sync.backUpNow();
  Future<bool> syncNow({bool includeCommunity = true}) =>
      _sync.syncNow(includeCommunity: includeCommunity);

  Future<String> exportBackupJson() => _backup.exportBackupJson();
  Future<RestorePreview> previewRestore(BackupContents contents) =>
      _backup.previewRestore(contents);
  Future<RestorePlan?> restoreBackup(RestorePreview preview) =>
      _sync.restoreBackup(preview);
  Future<bool> importBackupJson(String rawJson) =>
      _backup.importBackupJson(rawJson);

  // Community.

  List<Map<String, dynamic>> get communityPosts => _community.communityPosts;
  Map<String, List<Map<String, dynamic>>> get communityComments =>
      _community.communityComments;
  bool get hasMoreCommunityPosts => _community.hasMoreCommunityPosts;
  String? consumeLastCommunityError() => _community.consumeLastCommunityError();
  String? consumeLastCommunitySupportMessage() =>
      _community.consumeLastCommunitySupportMessage();
  bool get hasCommunityDrafts => _community.hasDrafts;
  Future<bool> hasUnsentBlocks() => _community.hasUnsentBlocks();
  String communityDraft(String key) => _community.communityDraft(key);
  Future<void> saveCommunityDraft(String key, String text) =>
      _community.saveCommunityDraft(key, text);
  Future<String> communityDisplayName() => _community.communityDisplayName();
  Future<bool> getCommunityUseRealName() =>
      _community.getCommunityUseRealName();
  Future<void> setCommunityUseRealName(bool value) =>
      _community.setCommunityUseRealName(value);

  Future<List<Map<String, dynamic>>> loadCommunityPosts({int limit = 50}) =>
      _community.loadCommunityPosts(limit: limit);
  Future<int> loadOlderCommunityPosts({int limit = 50}) =>
      _community.loadOlderCommunityPosts(limit: limit);
  Future<List<Map<String, dynamic>>?> findCommunityPosts({
    required int limit,
    String search = '',
    String? topic,
    bool onlyMine = false,
    bool oldestFirst = false,
    DateTime? after,
  }) => _community.findCommunityPosts(
    limit: limit,
    search: search,
    topic: topic,
    onlyMine: onlyMine,
    oldestFirst: oldestFirst,
    after: after,
  );
  Future<bool> createCommunityPost({
    required String content,
    String? category,
  }) => _community.createCommunityPost(content: content, category: category);
  Future<bool> updateCommunityPost({
    required String postId,
    required String content,
    String? category,
  }) => _community.updateCommunityPost(
    postId: postId,
    content: content,
    category: category,
  );
  Future<bool> deleteCommunityPost(String postId) =>
      _community.deleteCommunityPost(postId);
  Future<bool> likeCommunityPost(String postId) =>
      _community.likeCommunityPost(postId);
  Future<bool> unlikeCommunityPost(String postId) =>
      _community.unlikeCommunityPost(postId);
  Future<List<Map<String, dynamic>>> loadCommunityComments(String postId) =>
      _community.loadCommunityComments(postId);
  Future<bool> createCommunityComment({
    required String postId,
    required String content,
  }) => _community.createCommunityComment(postId: postId, content: content);
  Future<bool> deleteCommunityComment({
    required String postId,
    required String commentId,
  }) => _community.deleteCommunityComment(postId: postId, commentId: commentId);
  Future<bool> reportCommunityPost(String postId, {String? reason}) =>
      _community.reportCommunityPost(postId, reason: reason);
  Future<bool> reportCommunityComment(String commentId, {String? reason}) =>
      _community.reportCommunityComment(commentId, reason: reason);
  Future<Set<String>> blockedUserIds() => _community.blockedUserIds();
  Map<String, String> get blockedMemberNames => _community.blockedMemberNames;

  /// See [CommunityStore.knownBlockedIds].
  Set<String> get knownBlockedIds => _community.knownBlockedIds;
  Future<void> blockCommunityUser(String userId, {String? name}) =>
      _community.blockCommunityUser(userId, name: name);
  Future<void> unblockCommunityUser(String userId) =>
      _community.unblockCommunityUser(userId);

  @override
  void dispose() {
    _status.dispose();
    _reminderLifecycle?.dispose();
    super.dispose();
  }
}
