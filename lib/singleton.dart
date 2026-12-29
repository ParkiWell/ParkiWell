import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart' show ValueListenable, mapEquals;
import 'package:flutter/material.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/auth_failure.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/content_filter.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/encrypted_mutation_journal_store.dart';
import 'package:parkiwell/services/feature_flags.dart';
import 'package:parkiwell/services/health_sync_coordinator.dart';
import 'package:parkiwell/services/longitudinal_analytics.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/services/offline_sync_engine.dart';
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/services/restore_plan.dart';
import 'package:parkiwell/services/secure_session_storage.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'theme/app_theme.dart';

/// Main application state manager
///
/// Singleton pattern for centralized state management with:
/// - Cloud database persistence
/// - Secure data handling
/// - Comprehensive logging
class Singleton extends ChangeNotifier {
  static final Singleton _instance = Singleton._internal();
  final Future<SharedPreferences> _prefs = SharedPreferences.getInstance();
  final CloudBackendService _cloud = CloudBackendService();
  final ContentModerationService _moderation = ContentModerationService();
  final EncryptedCacheStore _cacheStore = EncryptedCacheStore();
  final AppLogger _logger = AppLogger();
  final Uuid _uuid = const Uuid();
  final Connectivity _connectivity = Connectivity();
  final HealthSyncCoordinator _healthSyncCoordinator =
      const HealthSyncCoordinator();
  final LongitudinalAnalytics _longitudinalAnalytics =
      const LongitudinalAnalytics();
  late final OfflineSyncEngine _offlineSyncEngine;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  static const String _localCacheKey = 'parkiwell_local_cache_v1';
  static const String _communityCacheKey = 'parkiwell_community_cache_v1';
  static const String _syncStatusKey = 'parkiwell_last_sync_status_v1';
  static const String _syncTimestampKey = 'parkiwell_last_sync_time_v1';

  factory Singleton() => _instance;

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

  Singleton._internal() {
    _journalStore = EncryptedMutationJournalStore(
      SharedPreferencesMutationJournalStore(_prefs),
      _cacheStore,
    );
    _offlineSyncEngine = OfflineSyncEngine(_journalStore);
  }

  late final EncryptedMutationJournalStore _journalStore;

  // App state
  bool _initialized = false;
  bool _isOnline = true;
  ConnectivityResult _connectionType = ConnectivityResult.none;
  bool _isSyncInProgress = false;
  DateTime? _lastSyncAt;
  String _lastSyncStatus = 'Not synced yet';
  bool _hasHydratedLocalCache = false;
  bool firstTime = true;
  int page = 0;
  List<List<String>> log = [];
  List<List<String>> schedule = [];
  final List<Map<String, dynamic>> medicationEvents = [];
  LongitudinalAnalyticsResult? _analyticsCache;
  int _healthDataVersion = 0;
  int _lastMutationMicros = 0;

  // Speech therapy exercises for Parkinson's (official YouTube channels)
  Map<String, List<String>> speeches = {
    "0ndTdBnVwFY": [
      "LSVT LOUD Introduction",
      "An introduction to LSVT LOUD, a voice program for people with Parkinson's, from LSVT Global.",
      "9:55",
      "Source: LSVT Global (YouTube)",
    ],
    "fJXCDDZJLDg": [
      "Introduction to LSVT LOUD",
      "An overview of LSVT LOUD that introduces its daily voice exercises.",
      "",
      "Source: LSVT Global (YouTube)",
    ],
    "dzKy4vKp5_I": [
      "Voice Exercises with Rachel",
      "Guided vocal warm-ups and speaking exercises for people with Parkinson's.",
      "25:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "0TKUdR5Nisk": [
      "Beatles Sing Along",
      "A sing-along for practicing a loud, clear voice, rhythm, and articulation.",
      "45:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "zO5KQb4mUFA": [
      "Speaking with INTENT",
      "A talk about speaking with intent, swallowing, and communication with Parkinson's.",
      "53:00",
      "Source: UT Southwestern Medical Center (YouTube)",
    ],
    "RmWOwGvyVZI": [
      "LSVT BIG & LOUD Combined",
      "Voice exercises from LSVT LOUD and movement exercises from LSVT BIG in one session.",
      "15:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "L8bkqvf6TRs": [
      "LSVT LOUD Vocal Therapy",
      "A voice session that focuses on loudness, breath support, and clear speech.",
      "22:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "kGZYg19rYCU": [
      "SPEAK OUT! Program Overview",
      "An overview of SPEAK OUT!, a program for speaking with intent, from Parkinson Voice Project.",
      "8:00",
      "Source: Parkinson Voice Project (YouTube)",
    ],
    "O0k_3tsrVYA": [
      "SPEAK OUT! Lesson 4",
      "A guided speech lesson from Parkinson Voice Project's SPEAK OUT! series.",
      "30:00",
      "Source: Parkinson Voice Project (YouTube)",
    ],
    "BNZ3XrGc-aw": [
      "Let's Talk Speech: Part 1",
      "A talk about common speech changes in Parkinson's and practical ways to communicate.",
      "35:00",
      "Source: APDA (YouTube)",
    ],
    "WjQRwn8SFZk": [
      "Speech & Swallowing in PD",
      "A discussion of speech and swallowing with Parkinson's, from the American Parkinson Disease Association.",
      "58:00",
      "Source: APDA (YouTube)",
    ],
  };

  // Physical therapy exercises from official Parkinson-focused sources
  Map<String, List<String>> exercises = {
    "QbWyxn8XE-I": [
      "Exercise Essentials: Intro",
      "An introduction to exercise with Parkinson's from the Davis Phinney Foundation.",
      "10:00",
      "Source: Davis Phinney Foundation (YouTube)",
    ],
    "AZV3_NfcpVs": [
      "Sit 'n' Fit Workout",
      "A chair-based aerobic session.",
      "14:05",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "HHtgtNmBivo": [
      "Chair Workout for Balance",
      "A chair workout that focuses on balance and mobility.",
      "35:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "4wB43bbSdm8": [
      "Seated Workout",
      "A seated movement session that focuses on coordination.",
      "12:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "No2EIvShhP0": [
      "Reach Your Peak Chair Class",
      "A chair workout with mobility and coordination exercises from Parkinson's UK.",
      "30:00",
      "Source: Parkinson's UK (YouTube)",
    ],
    "RfI_v-HQb5I": [
      "Managing Symptoms Exercises",
      "A session of seated exercises to follow at home.",
      "20:00",
      "Source: Power for Parkinson's (YouTube)",
    ],
    "G5OvzAORfuc": [
      "PWR!Moves + Aerobic",
      "A moderate- to high-intensity class that combines PWR!Moves with aerobic exercise.",
      "33:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "4qAbME5b7y0": [
      "PWR!Moves Flow",
      "A flowing PWR!Moves session that focuses on posture and changes of position.",
      "20:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "jyOk-2DmVnU": [
      "Move to Improve",
      "Strength and balance exercises that progress from sitting to standing.",
      "37:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "eFhjqxZ5UkY": [
      "PWR Moves Class",
      "A movement class for all levels that focuses on range of motion, agility, and coordination.",
      "44:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "AG4prHkdCjY": [
      "Fitness Friday: PWR! Moves",
      "A PWR!Moves session to follow at home.",
      "24:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "zIFtb-R24Ec": [
      "Strong & Steady",
      "A class that focuses on stability and controlled movement.",
      "20:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
    "pgtGOgVIhqc": [
      "LSVT BIG Movements",
      "An introduction to LSVT BIG, a program that practices larger movements.",
      "24:00",
      "Source: Parkinson's Foundation (YouTube)",
    ],
  };

  String currentURL = "";
  static final RegExp _youtubeIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
  String name = "[Name]";
  String email = "[Email]";
  int age = 0;
  String image = "images/711128.png";
  int postNum = 0;
  int exerNum = 0;
  int weeklySpeechExerciseGoal = 4;
  int weeklyPhysicalExerciseGoal = 4;
  final List<Map<String, dynamic>> recoverySessions = <Map<String, dynamic>>[];

  // ID tracking
  List<String> logIDs = [];
  List<String> scheduleIDs = [];

  // Community cache
  final List<Map<String, dynamic>> communityPosts = [];
  final Map<String, List<Map<String, dynamic>>> communityComments = {};

  /// Unfinished posts and comments, by what they belong to.
  final Map<String, String> _communityDrafts = {};
  String? _lastCommunityError;
  String? _lastCommunitySupportMessage;

  /// Initialize singleton services
  static const String _accountModeKey = 'parkiwell_account_mode_v1';
  static const String _guestMode = 'guest';
  static const String _memberMode = 'account';
  String? _accountMode;

  /// The id stored with the records on this device: the one of their account,
  /// or a local one for a guest.
  String? _userId;

  /// True when the records on this device belong to an account, also while no
  /// session for it exists. An address without a stored mode means the same.
  bool get _isMember =>
      _accountMode == _memberMode ||
      (_accountMode == null && hasProfile && email != '[Email]');

  /// True while someone is signed in to an account that does not own the
  /// records on this device. Those records must not reach it.
  bool get _isOtherAccount =>
      _isMember &&
      _userId != null &&
      _cloud.hasFullAccount &&
      _cloud.cloudUserId != _userId;

  /// True when this person uses ParkiWell without an account. Their records
  /// stay on this device: the mutation journal uploads only under a real
  /// account, and it carries the records over if they create one later.
  bool get isGuest {
    if (_cloud.hasFullAccount || _accountMode == _memberMode) return false;
    if (_accountMode == _guestMode) return true;
    // Profiles saved before the mode was stored. An email address with a
    // backend configured means the person signed up.
    return !isCloudConfigured || email == '[Email]';
  }

  /// True once setup has finished on this device, with or without a name.
  bool get hasProfile => _accountMode != null || name != '[Name]';

  /// True when [name] is one the person gave, and not a placeholder.
  bool get hasPersonalName =>
      name != '[Name]' && name.trim().isNotEmpty && name != _unnamedMember;

  /// The first name for a greeting, or null without one.
  String? get firstName =>
      hasPersonalName ? name.trim().split(RegExp(r'\s+')).first : null;

  static const String _unnamedMember = 'ParkiWell Member';

  Future<void> _setAccountMode(String? mode) async {
    _accountMode = mode;
    final prefs = await _prefs;
    if (mode == null) {
      await prefs.remove(_accountModeKey);
    } else {
      await prefs.setString(_accountModeKey, mode);
    }
  }

  final Completer<void> _localReady = Completer<void>();

  /// Completes when the saved profile, records, and theme are in memory.
  /// Launch waits for this and not for the network.
  Future<void> get localReady => _localReady.future;

  Future<void> _loadLocalPreferences() async {
    final prefs = await _prefs;
    _accountMode = prefs.getString(_accountModeKey);
    _userId = prefs.getString('userID');
    if (prefs.getStringList(_accountDeletionKey) case [
      final uid,
      final kind,
      final state,
    ]) {
      _accountDeletion = (
        uid: uid,
        keepsRecords: kind == 'keep',
        isConfirmed: state == 'gone',
      );
    }
    final savedDark = prefs.getBool('theme');
    if (savedDark != null) {
      hasExplicitTheme = true;
      colorMode = savedDark ? 1 : 0;
    }
    await CareFocusStore.shared.load();
    await LegalAcceptance.shared.load();
    await CustomSymptomStore.shared.load();
    final coaching = MotionCoachPreferences.shared;
    await coaching.load();
    var backsUpResults = coaching.syncResultsEnabled;
    coaching.addListener(() {
      final isTurnedOn = !backsUpResults && coaching.syncResultsEnabled;
      backsUpResults = coaching.syncResultsEnabled;
      // The load queues the results that the account does not have yet.
      if (isTurnedOn && _backupOwner != null) unawaited(loadUser());
    });
  }

  Future<void> initialize({bool isProduction = false}) async {
    if (_initialized) return;

    _logger.init(isProduction: isProduction);
    try {
      await RestoreGuard(await _prefs).rollBack();
    } catch (error, stackTrace) {
      _logger.error('An unfinished restore was not undone', error, stackTrace);
    }
    await _offlineSyncEngine.initialize();
    await _recoverUnopenedJournals();
    for (final mutation in _offlineSyncEngine.pendingMutations) {
      _observeMutationTimestamp(mutation.clientUpdatedAt);
    }
    await _loadLocalPreferences();
    await _readSyncMetadata();
    await _hydrateFromLocalCache();
    _applyPendingMutationsToLocalState();
    await _recoverUnopenedCaches();
    if (_accountDeletion?.isConfirmed ?? false) await _finishAccountDeletion();
    if (!_localReady.isCompleted) _localReady.complete();
    _watchMedicationReminders();
    if (_offlineSyncEngine.pendingCount > 0) {
      await _persistLocalCache();
    }
    await _initializeConnectivityMonitoring();
    _cloud.accountLink.addListener(_onAccountLink);
    // Only a device where an account was in use may resume a session. A guest,
    // and the first launch after a reinstall, start without one.
    await _cloud.initialize(
      keepSession:
          _accountMode != _guestMode && (hasProfile || await getUID() != null),
    );
    // Kill-switch flags: hydrate the cache now, refresh in the background.
    // Neither step may block startup or require connectivity.
    await FeatureFlags.shared.load();
    unawaited(FeatureFlags.shared.refresh(_cloud));
    if (_cloud.hasFullAccount && _accountMode != _memberMode) {
      await _setAccountMode(_memberMode);
    }
    // The app can stop between a sign-in and the answer to it.
    if (_isOtherAccount) await _cloud.endSessionOnDevice();
    // Covers a record that could not be saved when the person answered.
    saveConsentRecord();
    if (hasProfile && isGuest) {
      await _markSyncPending('Saved on this device');
    } else if (_cloud.isEnabled) {
      await _replayPendingMutations();
      if (_offlineSyncEngine.pendingCount == 0) {
        // Nothing was copied, so the time of the last backup stays.
        await _markSyncPending('Cloud connected');
      } else {
        await _markSyncPending(
          '${_offlineSyncEngine.pendingCount} changes pending',
        );
      }
    } else if (_hasHydratedLocalCache) {
      await _markSyncPending('Cloud unavailable - using local cache');
    } else {
      await _markSyncFailure('Cloud unavailable');
    }
    _initialized = true;
    _logger.info('Singleton initialized');
  }

  void setFirstTime(bool b) {
    firstTime = b;
    _persistLocalCache();
    notifyListenersSafe();
  }

  Future<void> setUID(String uid) async {
    _userId = uid;
    final SharedPreferences prefs = await _prefs;
    await prefs.setString('userID', uid);
  }

  Future<String?> getUID() async {
    final SharedPreferences prefs = await _prefs;
    return prefs.getString('userID');
  }

  Future<void> setTheme(bool t) async {
    final SharedPreferences prefs = await _prefs;
    await prefs.setBool('theme', t);
  }

  Future<bool> getTheme() async {
    final SharedPreferences prefs = await _prefs;
    return prefs.getBool('theme') ?? false;
  }

  Future<void> setSound(double s) async {
    final SharedPreferences prefs = await _prefs;
    await prefs.setDouble('sound', s);
  }

  Future<double> getSound() async {
    final SharedPreferences prefs = await _prefs;
    return prefs.getDouble('sound') ?? 1.0;
  }

  void setPage(int n) {
    // Navigation state only: not worth re-serializing the whole health
    // snapshot. The page still rides along with the next real persist.
    page = n;
    notifyListenersSafe();
  }

  void setName(String n) {
    name = n;
    _persistLocalCache();
    notifyListenersSafe();
  }

  void setImage(String i) {
    image = i;
    _persistLocalCache();
    notifyListenersSafe();
  }

  void setEmail(String e) {
    email = e;
    _persistLocalCache();
    notifyListenersSafe();
  }

  static const String recoveryTypePhysical = 'physical';
  static const String recoveryTypeSpeech = 'speech';

  int get totalRecoverySessions => recoverySessions.length;
  int get totalPhysicalExerciseSessions =>
      recoverySessionsForType(recoveryTypePhysical);
  int get totalSpeechExerciseSessions =>
      recoverySessionsForType(recoveryTypeSpeech);
  int get weeklyPhysicalExerciseSessions => recoverySessionsForType(
    recoveryTypePhysical,
    from: _startOfWeek(DateTime.now()),
  );
  int get weeklySpeechExerciseSessions => recoverySessionsForType(
    recoveryTypeSpeech,
    from: _startOfWeek(DateTime.now()),
  );

  double get recoveryProgress {
    final totalGoal = weeklyPhysicalExerciseGoal + weeklySpeechExerciseGoal;
    if (totalGoal == 0) return 0;
    final completed =
        weeklyPhysicalExerciseSessions + weeklySpeechExerciseSessions;
    return (completed / totalGoal).clamp(0, 1).toDouble();
  }

  double get weeklyPhysicalGoalProgress {
    if (weeklyPhysicalExerciseGoal == 0) return 0;
    return (weeklyPhysicalExerciseSessions / weeklyPhysicalExerciseGoal)
        .clamp(0, 1)
        .toDouble();
  }

  double get weeklySpeechGoalProgress {
    if (weeklySpeechExerciseGoal == 0) return 0;
    return (weeklySpeechExerciseSessions / weeklySpeechExerciseGoal)
        .clamp(0, 1)
        .toDouble();
  }

  DateTime _startOfWeek(DateTime date) {
    final local = DateTime(date.year, date.month, date.day);
    return local.subtract(Duration(days: local.weekday - DateTime.monday));
  }

  DateTime? _parseRecoverySessionDate(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  String? _normalizeRecoveryType(String? type) {
    final normalized = type?.trim().toLowerCase();
    if (normalized == recoveryTypeSpeech) return recoveryTypeSpeech;
    if (normalized == recoveryTypePhysical ||
        normalized == 'exercise' ||
        normalized == 'physical_exercise') {
      return recoveryTypePhysical;
    }
    return null;
  }

  Map<String, dynamic>? _normalizedRecoverySession(Map entry) {
    final type = _normalizeRecoveryType(entry['type']?.toString());
    final rawVideoId = (entry['video_id'] ?? entry['videoId'] ?? '')
        .toString()
        .trim();
    // Motion coach sessions live in their own id namespace and must survive
    // cache reloads, mutation replays, and cloud restores; only YouTube-style
    // ids go through YouTube normalization.
    final videoId =
        rawVideoId.length > motionSessionIdPrefix.length &&
            rawVideoId.startsWith(motionSessionIdPrefix)
        ? rawVideoId
        : normalizeYouTubeVideoId(rawVideoId);
    final completedAt =
        _parseRecoverySessionDate(entry['completed_at']) ?? DateTime.now();

    if (type == null || videoId == null) return null;

    return <String, dynamic>{
      'id': (entry['id']?.toString().trim().isNotEmpty == true)
          ? entry['id'].toString()
          : _uuid.v4(),
      'type': type,
      'video_id': videoId,
      'title':
          entry['title']?.toString() ??
          (type == recoveryTypeSpeech
              ? speeches[videoId]?.first
              : exercises[videoId]?.first) ??
          '',
      'completed_at': completedAt.toIso8601String(),
    };
  }

  void _addLegacyRecoverySession(String type, String videoId) {
    final normalized = normalizeYouTubeVideoId(videoId);
    if (normalized == null) return;
    final title = type == recoveryTypeSpeech
        ? speeches[normalized]?.first ?? 'Speech exercise'
        : exercises[normalized]?.first ?? 'Physical exercise';
    recoverySessions.add(<String, dynamic>{
      'id': _uuid.v4(),
      'type': type,
      'video_id': normalized,
      'title': title,
      'completed_at': DateTime.now().toIso8601String(),
    });
  }

  void setTherapyGoals({
    required int weeklySpeech,
    required int weeklyPhysical,
  }) {
    weeklySpeechExerciseGoal = weeklySpeech.clamp(0, 99).toInt();
    weeklyPhysicalExerciseGoal = weeklyPhysical.clamp(0, 99).toInt();
    _invalidateAnalytics();
    _persistLocalCache();
    notifyListenersSafe();
  }

  Future<int> recordPhysicalExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) {
    return _recordRecoverySession(
      recoveryTypePhysical,
      videoId,
      completedAt: completedAt,
    );
  }

  /// Identifier prefix for camera-coached motion sessions stored in the
  /// shared recovery log. They are not YouTube videos, so their ids live in
  /// a distinct namespace while still counting as physical sessions for the
  /// weekly plan, history, and cloud sync (the backend accepts any text id).
  static const String motionSessionIdPrefix = 'motion:';

  /// Queue a full motion session result (scores and repetition evidence,
  /// never video or pose landmarks) for account backup.
  ///
  /// Best-effort by design: local history is the authoritative record and
  /// is already written before this runs. Respects the person's sync
  /// toggle, and anonymous sessions never replay health mutations, so
  /// nothing here can upload under a bootstrap identity.
  Future<void> queueMotionSessionSync({
    required MotionSessionRecord record,
    required Map<String, Object?> evaluation,
  }) async {
    final String? owner = _motionOwner;
    final payload = await _motionPayload(record, evaluation);
    if (payload == null) return;
    try {
      if (_motionOwner != owner ||
          !MotionCoachPreferences.shared.syncResultsEnabled) {
        return;
      }
      await _queueHealthMutation(
        entityType: SyncEntityType.motionSession,
        entityId: record.id,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );
      unawaited(syncPendingMutations());
    } catch (error, stackTrace) {
      _logger.warning('Motion session sync enqueue failed', error, stackTrace);
    }
  }

  /// What the account stores for [record], or null when it must not go there.
  Future<Map<String, dynamic>?> _motionPayload(
    MotionSessionRecord record, [
    Map<String, Object?> evaluation = const <String, Object?>{},
  ]) async {
    final String? owner = _motionOwner;
    if (owner == null) return null;
    final MotionCoachPreferences preferences = MotionCoachPreferences.shared;
    if (!preferences.isLoaded) await preferences.load();
    if (!preferences.syncResultsEnabled) return null;
    final DateTime? deletionCutoff = _motionDeletionCutoff(await _prefs, owner);
    if (deletionCutoff != null && !record.completedAt.isAfter(deletionCutoff)) {
      return null;
    }

    final payload = <String, dynamic>{
      'routine_id': record.routineId,
      'routine_name': record.routineName,
      'engine_version': record.engineVersion,
      'completed_at': record.completedAt.toUtc().toIso8601String(),
      'overall_score': record.overallScore,
      'record': record.toJson(),
      'evaluation': evaluation,
    };
    // The backend caps the evidence document; a payload that would be
    // rejected on every replay must not enter the journal, or it
    // dead-letters forever. Dropping the raw evaluation keeps the parsed
    // record (everything the app renders) syncable.
    if (utf8.encode(jsonEncode(payload)).length > 120000) {
      _logger.warning(
        'Motion session ${record.id} evaluation too large to sync; '
        'keeping parsed record only',
      );
      payload['evaluation'] = const <String, Object?>{};
    }
    if (utf8.encode(jsonEncode(payload['record'])).length > 60000) {
      // The backend caps the parsed record independently; a payload that
      // would be rejected on every replay must never enter the journal.
      _logger.warning(
        'Motion session ${record.id} record too large to sync; kept locally',
      );
      return null;
    }
    return payload;
  }

  /// Persisted marker that a full-history deletion still needs the
  /// server-side sweep (device was offline when the person deleted).
  static const String _legacyMotionBulkDeletePendingKey =
      'parkiwell_motion_bulk_delete_pending_v1';
  static const String _motionBulkDeletePendingKey =
      'parkiwell_motion_bulk_delete_pending_v2';
  static const String _motionBulkDeleteThroughKey =
      'parkiwell_motion_bulk_delete_through_v1';

  /// The account that may receive health records, or null.
  ///
  /// Every upload of health records checks this owner. A session alone is not
  /// enough: the person must also have accepted the current Terms and agreed
  /// to store health data in the account.
  /// It must also be the account of the records, and no deletion of it may be
  /// under way.
  String? get _backupOwner =>
      _cloud.hasFullAccount &&
          LegalAcceptance.shared.allowsAccountStorage &&
          _accountDeletion == null &&
          !_isOtherAccount
      ? _cloud.cloudUserId
      : null;

  /// The account that the Motion Coach results on this device belong to, or
  /// null for a guest. Without a session, a new or deleted result waits in the
  /// queue for the next sign-in.
  String? get _motionOwner => _backupOwner ?? (_isMember ? _userId : null);

  DateTime? _motionDeletionCutoff(
    SharedPreferences preferences,
    String owner,
  ) => DateTime.tryParse(
    preferences.getString('$_motionBulkDeleteThroughKey:$owner') ?? '',
  );

  bool _hasMotionSweepPending(SharedPreferences preferences) {
    final String? owner = _backupOwner;
    return owner != null &&
        preferences.getBool('$_motionBulkDeletePendingKey:$owner') == true;
  }

  /// Delete every motion session locally AND from the account.
  ///
  /// "Delete history" must mean deleted. Local ids get tombstone mutations
  /// (works offline, replays later), and a server-side sweep removes
  /// account rows older than the device's capped local window. If the
  /// sweep cannot run now, a persisted marker retries it on later syncs
  /// and blocks restores from resurrecting anything in the meantime.
  Future<void> deleteAllMotionSessions({MotionSessionHistory? history}) async {
    final MotionSessionHistory store = history ?? MotionSessionHistory.shared;
    final DateTime through = DateTime.now().toUtc();
    final String? owner = _motionOwner;
    if (owner == null) {
      final List<String> ids = await store.removeThrough(through);
      await store.clear();
      for (final String id in ids) {
        await _dequeueMotionSession(id);
      }
      return;
    }
    final prefs = await _prefs;
    // Block reads before clearing local history. Keep the cutoff after a
    // successful sweep so an in-flight restore cannot reintroduce old data.
    await prefs.setString(
      '$_motionBulkDeleteThroughKey:$owner',
      through.toIso8601String(),
    );
    await prefs.setBool('$_motionBulkDeletePendingKey:$owner', true);
    final List<String> ids = await store.removeThrough(through);
    for (final String id in ids) {
      if (_motionOwner != owner) return;
      try {
        await _queueHealthMutation(
          entityType: SyncEntityType.motionSession,
          entityId: id,
          operation: SyncMutationOperation.delete,
        );
      } catch (error, stackTrace) {
        _logger.warning(
          'Motion session delete enqueue failed',
          error,
          stackTrace,
        );
      }
    }
    await _completeMotionBulkDeleteIfPending();
    if (ids.isNotEmpty) unawaited(syncPendingMutations());
  }

  /// Run the server-side deletion sweep if one is still owed.
  Future<void> _completeMotionBulkDeleteIfPending() async {
    final prefs = await _prefs;
    final String? owner = _backupOwner;
    if (owner == null || !_hasMotionSweepPending(prefs)) return;
    final DateTime? through = _motionDeletionCutoff(prefs, owner);
    if (through != null &&
        await _cloud.deleteAllMotionSessionsRemote(through: through) &&
        through == _motionDeletionCutoff(prefs, owner)) {
      await prefs.remove('$_motionBulkDeletePendingKey:$owner');
    }
  }

  /// Keeps a result that a guest deletes from reaching an account they create
  /// later. It is still in the queue when it was made under an account that
  /// they have deleted since.
  Future<void> _dequeueMotionSession(String id) async {
    final bool isQueued = _offlineSyncEngine.pendingMutations
        .followedBy(_offlineSyncEngine.deadLetteredMutations)
        .any(
          (mutation) =>
              mutation.entityType == SyncEntityType.motionSession &&
              mutation.entityId == id,
        );
    if (!isQueued) return;
    await _queueHealthMutation(
      entityType: SyncEntityType.motionSession,
      entityId: id,
      operation: SyncMutationOperation.delete,
    );
  }

  /// Delete one synced motion session locally and from the account.
  Future<bool> deleteMotionSession(String id) async {
    final String? owner = _motionOwner;
    final bool removed = await MotionSessionHistory.shared.removeById(id);
    _motionDeletedLocally.add(id);
    if (owner == null) await _dequeueMotionSession(id);
    if (owner == null || _motionOwner != owner) return removed;
    try {
      await _queueHealthMutation(
        entityType: SyncEntityType.motionSession,
        entityId: id,
        operation: SyncMutationOperation.delete,
      );
      unawaited(syncPendingMutations());
    } catch (error, stackTrace) {
      _logger.warning(
        'Motion session delete enqueue failed',
        error,
        stackTrace,
      );
    }
    return removed;
  }

  final Set<String> _motionDeletedLocally = <String>{};

  /// The motion results deleted here that the account may still have.
  Set<String> _deletedMotionIds() => <String>{
    ..._motionDeletedLocally,
    for (final mutation in _offlineSyncEngine.pendingMutations.followedBy(
      _offlineSyncEngine.deadLetteredMutations,
    ))
      if (mutation.entityType == SyncEntityType.motionSession &&
          mutation.operation == SyncMutationOperation.delete)
        mutation.entityId,
  };

  /// Adds the motion results of the account to the ones on this device.
  ///
  /// Returns whether every result of [rows] that was not deleted is stored
  /// here now. Records without a readable result do not count, because no
  /// device can show them.
  Future<bool> _mergeCloudMotionSessions(
    List<Map<String, dynamic>> rows, {
    required String owner,
  }) async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (_backupOwner != owner) return false;
    try {
      if (!history.isLoaded) await history.load();
    } on Object catch (error, stackTrace) {
      _logger.warning('Motion history could not be loaded', error, stackTrace);
      return false;
    }
    final ({DateTime? cutoff, Set<String> deletedIds}) remote;
    try {
      // A session that the account just returned was not deleted there, so
      // only the others need the question.
      final Set<Object?> stored = <Object?>{for (final row in rows) row['id']};
      remote = await _cloud.getMotionSessionDeletions(<String>[
        for (final entry in history.entries)
          if (!stored.contains(entry.id)) entry.id,
      ]);
    } on Object catch (error, stackTrace) {
      _logger.warning(
        'Motion deletion state could not be loaded',
        error,
        stackTrace,
      );
      return false;
    }
    final prefs = await _prefs;
    if (_backupOwner != owner) return false;
    DateTime? cutoff = _motionDeletionCutoff(prefs, owner);
    final DateTime? remoteCutoff = remote.cutoff;
    if (remoteCutoff != null &&
        (cutoff == null || remoteCutoff.isAfter(cutoff))) {
      cutoff = remoteCutoff;
    }
    final Set<String> deletedIds = <String>{
      ..._deletedMotionIds(),
      ...remote.deletedIds,
    };
    final List<MotionSessionRecord> records = <MotionSessionRecord>[];
    for (final row in rows) {
      try {
        if (deletedIds.contains(row['id'])) continue;
        final Object? record = row['record'];
        if (record is! Map<String, dynamic> || record.isEmpty) continue;
        final MotionSessionRecord entry = MotionSessionRecord.fromJson(
          Map<String, Object?>.from(record),
        );
        if (cutoff != null && !entry.completedAt.isAfter(cutoff)) continue;
        records.add(entry);
      } catch (error, stackTrace) {
        // One unreadable cloud row must never abort the whole restore.
        _logger.warning(
          'Dropped one unreadable cloud motion session',
          error,
          stackTrace,
        );
      }
    }
    final int added = await history.mergeFromCloud(
      records,
      deletedIds: deletedIds,
      deletedThrough: cutoff,
    );
    if (added > 0) {
      _logger.info('Restored $added motion sessions from account backup');
    }
    // A result can be here without ever having been queued: it was made or
    // restored without a session or with its backup off, or the app stopped
    // too early.
    final Set<Object?> known = <Object?>{
      for (final row in rows) row['id'],
      for (final mutation in _offlineSyncEngine.pendingMutations.followedBy(
        _offlineSyncEngine.deadLetteredMutations,
      ))
        if (mutation.entityType == SyncEntityType.motionSession)
          mutation.entityId,
    };
    final List<SyncMutation> missing = await _motionMutations(
      <MotionSessionRecord>[
        for (final entry in history.entries)
          if (!known.contains(entry.id)) entry,
      ],
    );
    if (_backupOwner != owner) return false;
    if (missing.isNotEmpty) await _offlineSyncEngine.enqueueAll(missing);
    // The history keeps a limited number of results and drops the oldest.
    return records.every((record) => history.byId(record.id) != null);
  }

  /// Log a completed motion coach session as a physical recovery session.
  ///
  /// Only the fact of completion, the routine identity, and the time are
  /// recorded here; scores and per-movement evidence stay in the coach's
  /// local-only history.
  Future<void> recordMotionCoachSession({
    required String routineId,
    required String title,
    DateTime? completedAt,
    String? recordId,
  }) async {
    final trimmedRoutineId = routineId.trim();
    final trimmedTitle = title.trim();
    if (trimmedRoutineId.isEmpty || trimmedTitle.isEmpty) {
      _logger.warning('Dropped motion session with blank identity');
      return;
    }

    final completionTime = (completedAt ?? DateTime.now()).toLocal();
    if (completionTime.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      _logger.warning(
        'Dropped motion session with future completion time $completionTime',
      );
      return;
    }

    // schema.sql caps recovery_sessions.video_id at 32 chars. Routine ids
    // that fit stay readable; longer ones (every single-exercise routine)
    // become a stable digest so the id remains unique and deterministic
    // instead of being truncated into colliding prefixes.
    String videoId = '$motionSessionIdPrefix$trimmedRoutineId';
    if (videoId.length > 32) {
      final String digest = sha256
          .convert(utf8.encode(trimmedRoutineId))
          .toString();
      videoId = '${motionSessionIdPrefix}h:${digest.substring(0, 22)}';
    }
    final String sessionId =
        recordId != null && Uuid.isValidUUID(fromString: recordId)
        ? recordId
        : _uuid.v4();
    if (recoverySessions.any((entry) => entry['id'] == sessionId)) return;
    final session = <String, dynamic>{
      'id': sessionId,
      'type': recoveryTypePhysical,
      'video_id': videoId,
      'title': trimmedTitle,
      'completed_at': completionTime.toIso8601String(),
    };
    recoverySessions.add(session);
    exerNum = totalRecoverySessions;
    _invalidateAnalytics();
    notifyListenersSafe();

    try {
      await _queueHealthMutation(
        entityType: SyncEntityType.recoverySession,
        entityId: session['id']!.toString(),
        operation: SyncMutationOperation.upsert,
        payload: session,
      );
      await _persistLocalCache();
      unawaited(syncPendingMutations());
    } catch (error) {
      recoverySessions.removeWhere(
        (entry) => entry['id']?.toString() == session['id']?.toString(),
      );
      exerNum = totalRecoverySessions;
      _invalidateAnalytics();
      notifyListenersSafe();
      rethrow;
    }
  }

  Future<int> recordSpeechExerciseSession(
    String videoId, {
    DateTime? completedAt,
  }) {
    return _recordRecoverySession(
      recoveryTypeSpeech,
      videoId,
      completedAt: completedAt,
    );
  }

  Future<int> _recordRecoverySession(
    String type,
    String videoId, {
    DateTime? completedAt,
  }) async {
    final normalized = normalizeYouTubeVideoId(videoId);
    if (normalized == null) return 0;

    final completionTime = (completedAt ?? DateTime.now()).toLocal();
    if (completionTime.isAfter(
      DateTime.now().add(const Duration(minutes: 1)),
    )) {
      return 0;
    }

    final title = type == recoveryTypeSpeech
        ? speeches[normalized]?.first ?? 'Speech exercise'
        : exercises[normalized]?.first ?? 'Physical exercise';
    final session = <String, dynamic>{
      'id': _uuid.v4(),
      'type': type,
      'video_id': normalized,
      'title': title,
      'completed_at': completionTime.toIso8601String(),
    };
    recoverySessions.add(session);
    exerNum = totalRecoverySessions;
    _invalidateAnalytics();
    notifyListenersSafe();

    try {
      await _queueHealthMutation(
        entityType: SyncEntityType.recoverySession,
        entityId: session['id']!.toString(),
        operation: SyncMutationOperation.upsert,
        payload: session,
      );
      await _persistLocalCache();
      unawaited(syncPendingMutations());
      return recoverySessionCountForVideo(type, normalized);
    } catch (error) {
      recoverySessions.removeWhere(
        (entry) => entry['id']?.toString() == session['id']?.toString(),
      );
      exerNum = totalRecoverySessions;
      _invalidateAnalytics();
      notifyListenersSafe();
      rethrow;
    }
  }

  Future<bool> deleteRecoverySessionById(String id) async {
    final trimmedId = id.trim();
    if (trimmedId.isEmpty) return false;

    bool isIt(Map<String, dynamic> session) =>
        session['id']?.toString() == trimmedId;
    if (!recoverySessions.any(isIt)) return false;

    await _queueHealthMutation(
      entityType: SyncEntityType.recoverySession,
      entityId: trimmedId,
      operation: SyncMutationOperation.delete,
    );
    // The list can have changed while the queue was written.
    recoverySessions.removeWhere(isIt);
    exerNum = totalRecoverySessions;
    _invalidateAnalytics();
    await _persistLocalCache();
    unawaited(syncPendingMutations());
    notifyListenersSafe();
    return true;
  }

  int recoverySessionsForType(String type, {DateTime? from, DateTime? to}) {
    final normalizedType = _normalizeRecoveryType(type);
    if (normalizedType == null) return 0;
    return recoverySessions.where((session) {
      if (session['type'] != normalizedType) return false;
      final completedAt = _parseRecoverySessionDate(session['completed_at']);
      if (completedAt == null) return false;
      if (from != null && completedAt.isBefore(from)) return false;
      if (to != null && !completedAt.isBefore(to)) return false;
      return true;
    }).length;
  }

  int recoverySessionCountForVideo(String type, String videoId) {
    final normalizedType = _normalizeRecoveryType(type);
    final normalizedVideoId = normalizeYouTubeVideoId(videoId);
    if (normalizedType == null || normalizedVideoId == null) return 0;
    return recoverySessions.where((session) {
      return session['type'] == normalizedType &&
          session['video_id'] == normalizedVideoId;
    }).length;
  }

  int exerciseSessionCountForVideo(String videoId) {
    return recoverySessionCountForVideo(recoveryTypePhysical, videoId);
  }

  int speechSessionCountForVideo(String videoId) {
    return recoverySessionCountForVideo(recoveryTypeSpeech, videoId);
  }

  List<String> recommendedPhysicalExerciseIds({int limit = 2}) {
    final ids = exercises.keys.toList();
    ids.sort((a, b) {
      final countCompare = exerciseSessionCountForVideo(
        a,
      ).compareTo(exerciseSessionCountForVideo(b));
      if (countCompare != 0) return countCompare;
      return exercises[a]!.first.compareTo(exercises[b]!.first);
    });
    return ids.take(limit).toList();
  }

  List<String> recommendedSpeechExerciseIds({int limit = 1}) {
    final ids = speeches.keys.toList();
    ids.sort((a, b) {
      final countCompare = speechSessionCountForVideo(
        a,
      ).compareTo(speechSessionCountForVideo(b));
      if (countCompare != 0) return countCompare;
      return speeches[a]!.first.compareTo(speeches[b]!.first);
    });
    return ids.take(limit).toList();
  }

  Map<String, String> monthMap = {
    'January': "01",
    'February': "02",
    'March': "03",
    'April': "04",
    'May': "05",
    'June': "06",
    'July': "07",
    'August': "08",
    'September': "09",
    'October': "10",
    'November': "11",
    'December': "12",
  };

  DateTime? _parseLogTimestamp(String value) => parseLogTimestamp(value);

  void sortTime({bool descending = true}) {
    if (log.length <= 1) return;

    try {
      // Parse each timestamp once up front; the comparator otherwise
      // re-parses strings O(n log n) times per sort.
      final parsed = List<DateTime?>.generate(
        log.length,
        (i) => _parseLogTimestamp(log[i][0]),
        growable: false,
      );
      final order = List<int>.generate(log.length, (i) => i);
      order.sort((a, b) {
        final dateA = parsed[a];
        final dateB = parsed[b];

        if (dateA == null && dateB == null) return a.compareTo(b);
        if (dateA == null) return 1;
        if (dateB == null) return -1;

        return descending ? dateB.compareTo(dateA) : dateA.compareTo(dateB);
      });

      sortLog(order);
    } catch (e) {
      _logger.error('Error sorting time', e);
    }

    notifyListenersSafe();
  }

  void sortLog(List<int> order) {
    final oldLogs = List<List<String>>.from(
      log.map((entry) => List<String>.from(entry)),
    );
    final oldLogIds = List<String>.from(logIDs);

    final sortedLogs = <List<String>>[];
    final sortedLogIds = <String>[];

    for (final index in order) {
      if (index < 0 || index >= oldLogs.length) continue;
      sortedLogs.add(oldLogs[index]);
      sortedLogIds.add(index < oldLogIds.length ? oldLogIds[index] : '');
    }

    log
      ..clear()
      ..addAll(sortedLogs);
    logIDs
      ..clear()
      ..addAll(sortedLogIds);
  }

  List<String> month = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  Map<String, double> medsPerDay = {
    'Monday': 0,
    'Tuesday': 0,
    'Wednesday': 0,
    'Thursday': 0,
    'Friday': 0,
    'Saturday': 0,
    'Sunday': 0,
  };

  Set<String> medicationNames = {};
  double barY = 1;

  void calcBarY() {
    List<double> values = medsPerDay.values.toList();
    values.sort();
    barY = values.isNotEmpty ? values.last + 1 : 1;
  }

  void calcMeds() {
    // Reset before calculating
    medsPerDay = {
      'Monday': 0,
      'Tuesday': 0,
      'Wednesday': 0,
      'Thursday': 0,
      'Friday': 0,
      'Saturday': 0,
      'Sunday': 0,
    };
    medicationNames.clear();

    for (final entry in schedule) {
      if (entry.length < 3) continue;
      if (!medicationNames.contains(entry[0])) {
        medicationNames.add(entry[0]);
      }
      // Every schedule row counts, even a second row for the same drug
      // (morning and evening Levodopa are separate entries), and a row
      // with per-dose times contributes one dose per time.
      final doseCount = entry.length > 3 && entry[3].trim().isNotEmpty
          ? entry[3].split(',').where((t) => t.trim().isNotEmpty).length
          : 1;
      for (final key in medsPerDay.keys) {
        if (entry[2] == 'Everyday' || entry[2].contains(key)) {
          medsPerDay[key] = (medsPerDay[key] ?? 0) + doseCount;
        }
      }
    }
    calcBarY();
  }

  // Theme management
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
    setTheme(isDark);
    notifyListenersSafe();
  }

  AppColors get currentColors {
    return colorMode == 1 ? AppTheme.darkColors : AppTheme.lightColors;
  }

  bool get isCloudConnected => _cloud.isEnabled;

  /// True only under a real signed-in account (not the anonymous
  /// bootstrap session). Community features require this.
  bool get hasFullAccount => _cloud.hasFullAccount;
  bool get isCloudConfigured => _cloud.isConfigured;
  String? get lastCloudError => _cloud.lastInitializationError;
  String get backendStatusDescription => _cloud.statusDescription;
  String? get cloudSessionUserId => _cloud.cloudUserId;
  bool get isOnline => _isOnline;
  bool get isSyncInProgress => _isSyncInProgress;
  DateTime? get lastSyncAt => _lastSyncAt;
  String get lastSyncStatus => _lastSyncStatus;
  bool get hasCachedData =>
      _hasHydratedLocalCache ||
      log.isNotEmpty ||
      schedule.isNotEmpty ||
      name != '[Name]';

  String get lastSyncDisplay {
    if (_lastSyncAt == null) return 'Never';
    final local = _lastSyncAt!.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hour:$minute';
  }

  String get connectivityLabel {
    if (_connectionType == ConnectivityResult.wifi) return 'Wi-Fi';
    if (_connectionType == ConnectivityResult.mobile) return 'Cellular';
    if (_connectionType == ConnectivityResult.ethernet) return 'Ethernet';
    if (_connectionType == ConnectivityResult.vpn) return 'VPN';
    if (_connectionType == ConnectivityResult.bluetooth) return 'Bluetooth';
    if (_connectionType == ConnectivityResult.none) return 'Offline';
    return 'Network';
  }

  String? consumeLastCommunityError() {
    final error = _lastCommunityError;
    _lastCommunityError = null;
    return error;
  }

  String? consumeLastCommunitySupportMessage() {
    final message = _lastCommunitySupportMessage;
    _lastCommunitySupportMessage = null;
    return message;
  }

  void _applyConnectivityResults(List<ConnectivityResult> results) {
    final hasConnection = results.any((r) => r != ConnectivityResult.none);
    // Label with the first REAL connection: results like [none, wifi] are
    // possible and the first element alone would mislabel an online
    // device as offline.
    final primaryResult = results.firstWhere(
      (r) => r != ConnectivityResult.none,
      orElse: () => ConnectivityResult.none,
    );
    if (_isOnline == hasConnection && _connectionType == primaryResult) return;
    final wasOnline = _isOnline;
    _isOnline = hasConnection;
    _connectionType = primaryResult;
    if (!wasOnline && hasConnection && _initialized && _cloud.isEnabled) {
      unawaited(syncPendingMutations());
    }
    notifyListenersSafe();
  }

  Future<void> _initializeConnectivityMonitoring() async {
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

  Future<void> _readSyncMetadata() async {
    final prefs = await _prefs;
    final syncIso = prefs.getString(_syncTimestampKey);
    if (syncIso != null && syncIso.isNotEmpty) {
      _lastSyncAt = DateTime.tryParse(syncIso);
    }
    _lastSyncStatus =
        prefs.getString(_syncStatusKey) ??
        (_lastSyncAt == null ? 'Not synced yet' : 'Synced');
  }

  Future<void> _writeSyncMetadata() async {
    final prefs = await _prefs;
    if (_lastSyncAt != null) {
      await prefs.setString(_syncTimestampKey, _lastSyncAt!.toIso8601String());
    } else {
      await prefs.remove(_syncTimestampKey);
    }
    await prefs.setString(_syncStatusKey, _lastSyncStatus);
  }

  /// Notes that the account has everything of this device now. Only then may
  /// the time of the last backup change, because Settings shows it.
  Future<void> _markSyncSuccess(String message) async {
    _lastSyncAt = DateTime.now();
    _lastSyncStatus = message;
    await _writeSyncMetadata();
  }

  Future<void> _markSyncFailure(String message) async {
    _lastSyncStatus = message;
    await _writeSyncMetadata();
  }

  Future<void> _markSyncPending(String message) async {
    _lastSyncStatus = message;
    await _writeSyncMetadata();
  }

  String? normalizeYouTubeVideoId(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    // Already a video ID
    if (_youtubeIdPattern.hasMatch(trimmed)) {
      return trimmed;
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final host = uri.host.toLowerCase();
    String? candidate;

    if (host.contains('youtu.be')) {
      final path = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
      candidate = path.trim();
    } else if (host.contains('youtube.com') ||
        host.contains('youtube-nocookie.com')) {
      candidate = uri.queryParameters['v']?.trim();
      if (candidate == null || candidate.isEmpty) {
        final segments = uri.pathSegments;
        if (segments.isNotEmpty) {
          if (segments.first == 'embed' && segments.length > 1) {
            candidate = segments[1].trim();
          } else if (segments.first == 'shorts' && segments.length > 1) {
            candidate = segments[1].trim();
          }
        }
      }
    }

    if (candidate == null || !_youtubeIdPattern.hasMatch(candidate)) {
      return null;
    }
    return candidate;
  }

  void setCurrentUrl(String? url) {
    final normalized = normalizeYouTubeVideoId(url ?? '');
    final next = normalized ?? '';
    if (next == currentURL) return;
    currentURL = next;
    notifyListenersSafe();
  }

  // ==================== Cloud Data Operations ====================

  Future<String?> _resolveUserId() async {
    if (_isOtherAccount) return null;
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

  Map<String, dynamic> _decodeDataField(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Keep empty map when persisted payload is malformed.
      }
    }
    return <String, dynamic>{};
  }

  Map<String, dynamic> _buildLocalCacheSnapshot() {
    return <String, dynamic>{
      'version': 1,
      'cached_at': DateTime.now().toIso8601String(),
      'profile': <String, dynamic>{
        'name': name,
        'email': email,
        'age': age,
        'image': image,
        'post_num': postNum,
        'exer_num': exerNum,
        'first_time': firstTime,
      },
      'recovery_progress': <String, dynamic>{
        'weekly_speech_goal': weeklySpeechExerciseGoal,
        'weekly_physical_goal': weeklyPhysicalExerciseGoal,
        'sessions': recoverySessions
            .map((session) => Map<String, dynamic>.from(session))
            .toList(),
      },
      'logs': List<Map<String, dynamic>>.generate(
        log.length,
        (index) => <String, dynamic>{
          'id': index < logIDs.length ? logIDs[index] : '',
          'time': log[index].isNotEmpty ? log[index][0] : '',
          'symptom': log[index].length > 1 ? log[index][1] : '',
          'severity': log[index].length > 2 ? log[index][2] : '',
        },
      ),
      'schedules': List<Map<String, dynamic>>.generate(
        schedule.length,
        (index) => <String, dynamic>{
          'id': index < scheduleIDs.length ? scheduleIDs[index] : '',
          'name': schedule[index].isNotEmpty ? schedule[index][0] : '',
          'details': schedule[index].length > 1 ? schedule[index][1] : '',
          'days': schedule[index].length > 2 ? schedule[index][2] : '',
          'times': schedule[index].length > 3 ? schedule[index][3] : '',
        },
      ),
      'medication_events': medicationEvents
          .map((event) => Map<String, dynamic>.from(event))
          .toList(),
    };
  }

  /// Community content is cached under its own key so a symptom edit never
  /// pays to re-serialize and re-encrypt the whole feed.
  Map<String, dynamic> _buildCommunityCacheSnapshot() {
    return <String, dynamic>{
      'community_posts': List<Map<String, dynamic>>.from(
        communityPosts.map((post) => Map<String, dynamic>.from(post)),
      ),
      'community_comments': communityComments.map(
        (postId, comments) => MapEntry(
          postId,
          List<Map<String, dynamic>>.from(
            comments.map((comment) => Map<String, dynamic>.from(comment)),
          ),
        ),
      ),
      'drafts': {..._communityDrafts},
      'unconfirmed': {
        for (final MapEntry(:key, :value) in _unconfirmedIds.entries)
          key: {'id': value.id, 'sent_at': value.sentAt.toIso8601String()},
      },
    };
  }

  Future<void> _persistCommunityCache() async {
    final epoch = _accountEpoch;
    try {
      final prefs = await _prefs;
      final sealed = await _cacheStore.seal(
        jsonEncode(_buildCommunityCacheSnapshot()),
      );
      // The person signed out meanwhile, and their content was removed.
      if (epoch != _accountEpoch) return;
      await prefs.setString(_communityCacheKey, sealed);
    } catch (e, stackTrace) {
      _logger.warning('Unable to persist community cache', e, stackTrace);
    }
  }

  Future<void> _hydrateCommunityCache() async {
    try {
      final prefs = await _prefs;
      final raw = prefs.getString(_communityCacheKey);
      if (raw == null || raw.isEmpty) return;
      final opened = await _cacheStore.open(raw);
      if (opened == null) return;
      final decoded = jsonDecode(opened);
      if (decoded is! Map<String, dynamic>) return;
      _applyCommunitySnapshot(decoded);
    } catch (e, stackTrace) {
      _logger.warning('Unable to hydrate community cache', e, stackTrace);
    }
  }

  void _applyLocalCacheSnapshot(Map<String, dynamic> snapshot) {
    final profile = snapshot['profile'];
    if (profile is Map) {
      final profileMap = Map<String, dynamic>.from(profile);
      name = profileMap['name']?.toString() ?? '[Name]';
      email = profileMap['email']?.toString() ?? '[Email]';
      age = (profileMap['age'] as num?)?.toInt() ?? 0;
      image = _effectiveProfileImage(profileMap['image']?.toString());
      postNum = (profileMap['post_num'] as num?)?.toInt() ?? postNum;
      exerNum = (profileMap['exer_num'] as num?)?.toInt() ?? exerNum;
      firstTime = profileMap['first_time'] as bool? ?? firstTime;
    }

    final recoveryProgress = snapshot['recovery_progress'];
    if (recoveryProgress is Map) {
      final progressMap = Map<String, dynamic>.from(recoveryProgress);
      weeklySpeechExerciseGoal =
          (progressMap['weekly_speech_goal'] as num?)?.toInt() ??
          weeklySpeechExerciseGoal;
      weeklyPhysicalExerciseGoal =
          (progressMap['weekly_physical_goal'] as num?)?.toInt() ??
          weeklyPhysicalExerciseGoal;

      recoverySessions.clear();
      final sessions = progressMap['sessions'];
      if (sessions is List) {
        recoverySessions.addAll(
          sessions
              .whereType<Map>()
              .map(_normalizedRecoverySession)
              .whereType<Map<String, dynamic>>(),
        );
      } else {
        for (final id
            in progressMap['completed_exercise_video_ids'] as List<dynamic>? ??
                const <dynamic>[]) {
          _addLegacyRecoverySession(recoveryTypePhysical, id.toString());
        }
        for (final id
            in progressMap['completed_speech_video_ids'] as List<dynamic>? ??
                const <dynamic>[]) {
          _addLegacyRecoverySession(recoveryTypeSpeech, id.toString());
        }
      }
      exerNum = totalRecoverySessions;
    }

    log
      ..clear()
      ..addAll(
        (snapshot['logs'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((entry) {
              final map = Map<String, dynamic>.from(entry);
              return <String>[
                map['time']?.toString() ?? '',
                map['symptom']?.toString() ?? '',
                map['severity']?.toString() ?? '',
              ];
            }),
      );

    logIDs
      ..clear()
      ..addAll(
        (snapshot['logs'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (entry) =>
                  Map<String, dynamic>.from(entry)['id']?.toString() ?? '',
            ),
      );

    schedule
      ..clear()
      ..addAll(
        (snapshot['schedules'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((entry) {
              final map = Map<String, dynamic>.from(entry);
              final times = map['times']?.toString() ?? '';
              return <String>[
                map['name']?.toString() ?? '',
                map['details']?.toString() ?? '',
                map['days']?.toString() ?? '',
                if (times.isNotEmpty) times,
              ];
            }),
      );

    scheduleIDs
      ..clear()
      ..addAll(
        (snapshot['schedules'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map(
              (entry) =>
                  Map<String, dynamic>.from(entry)['id']?.toString() ?? '',
            ),
      );

    medicationEvents
      ..clear()
      ..addAll(
        (snapshot['medication_events'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((event) => Map<String, dynamic>.from(event)),
      );

    // Legacy snapshots carried community content inline; newer builds
    // store it under its own key.
    if (snapshot.containsKey('community_posts')) {
      _applyCommunitySnapshot(snapshot);
    }

    calcMeds();
    _invalidateAnalytics();
  }

  void _applyCommunitySnapshot(Map<String, dynamic> snapshot) {
    communityPosts
      ..clear()
      ..addAll(
        (snapshot['community_posts'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((post) => Map<String, dynamic>.from(post)),
      );

    communityComments.clear();
    final comments = snapshot['community_comments'];
    if (comments is Map) {
      comments.forEach((key, value) {
        final postId = key.toString();
        final rawThread = value is List ? value : const <dynamic>[];
        final thread = rawThread
            .whereType<Map>()
            .map((comment) => Map<String, dynamic>.from(comment))
            .toList();
        communityComments[postId] = thread;
      });
    }

    _communityDrafts.clear();
    if (snapshot['drafts'] case final Map drafts) {
      _communityDrafts.addAll(drafts.cast<String, String>());
    }
    _unconfirmedIds.clear();
    if (snapshot['unconfirmed'] case final Map unconfirmed) {
      for (final MapEntry(:key, :value) in unconfirmed.entries) {
        if (value case {'id': final String id, 'sent_at': final String at}) {
          final sentAt = DateTime.tryParse(at);
          if (sentAt != null) {
            _unconfirmedIds[key as String] = (id: id, sentAt: sentAt);
          }
        }
      }
    }

    _recalculateOwnPostCount();
  }

  /// Sets the reminders again after a change of the schedule. The result is
  /// in [MedicationReminderService.status].
  Future<void> _syncMedicationReminders() =>
      MedicationReminderService().syncFromSchedule(schedule);

  AppLifecycleListener? _reminderLifecycle;
  String? _remindedSchedule;

  /// Keeps the reminders right while the app runs. A schedule can also change
  /// through a restore or on another device, and the time zone and the
  /// permission can change while the app is in the background.
  void _watchMedicationReminders() {
    _reminderLifecycle ??= AppLifecycleListener(onResume: _refreshReminders);
    addListener(() {
      if (jsonEncode(schedule) != _remindedSchedule) _refreshReminders();
    });
    _refreshReminders();
  }

  void _refreshReminders() {
    // Records that could not be read yet look like an empty schedule, and
    // must not remove the reminders of the real one.
    if (schedule.isEmpty && !_hasHydratedLocalCache) return;
    _remindedSchedule = jsonEncode(schedule);
    unawaited(MedicationReminderService().refresh(schedule));
  }

  /// Profile "Posts" stat: counts only the signed-in user's posts in the
  /// fetched feed, never the feed size. When identity is unknown (offline
  /// cold start) the persisted value is kept rather than overwritten.
  void _recalculateOwnPostCount() {
    final uid = _cloud.cloudUserId;
    if (uid == null) return;
    postNum = communityPosts
        .where((post) => post['user_id']?.toString() == uid)
        .length;
  }

  Future<void> _hydrateFromLocalCache() async {
    try {
      final prefs = await _prefs;
      final raw = prefs.getString(_localCacheKey);
      if (raw == null || raw.isEmpty) return;
      final wasPlaintext = !raw.startsWith(EncryptedCacheStore.payloadPrefix);
      final opened = await _cacheStore.open(raw);
      if (opened == null) {
        if (_cacheStore.keystoreUnavailable) {
          // The key exists and cannot be read right now. The next write would
          // replace these records, so they are set aside for a later launch.
          localPersistenceFailed = true;
          await _setAside(_unopenedCachesKey, raw);
        }
        return;
      }
      final decoded = jsonDecode(opened);
      if (decoded is! Map<String, dynamic>) return;
      _applyLocalCacheSnapshot(decoded);
      await _hydrateCommunityCache();
      _hasHydratedLocalCache = true;
      _logger.info('Local cache hydrated');
      if (wasPlaintext && !_cacheStore.keystoreUnavailable) {
        // Migrate a legacy plaintext snapshot to sealed storage.
        await _persistLocalCache();
      }
      notifyListenersSafe();
    } catch (e, stackTrace) {
      _logger.warning('Unable to hydrate local cache', e, stackTrace);
    }
  }

  /// Encrypted caches that could not be opened at an earlier launch.
  static const String _unopenedCachesKey = 'parkiwell_unopened_caches_v1';

  /// The same for the queue of changes.
  static const String _unopenedJournalsKey = 'parkiwell_unopened_journals_v1';

  /// Keeps [raw] under [key] for a later launch. The same text can come again,
  /// because it also stays in its own place until something replaces it.
  Future<void> _setAside(String key, String raw) async {
    final prefs = await _prefs;
    final waiting = prefs.getStringList(key) ?? const <String>[];
    if (!waiting.contains(raw)) {
      await prefs.setStringList(key, <String>[...waiting, raw]);
    }
  }

  /// Sets the queue aside when it cannot be opened now, or adds the ones that
  /// were set aside to it. The newest change of each record wins.
  Future<void> _recoverUnopenedJournals() async {
    if (_journalStore.unopened case final raw?) {
      return _setAside(_unopenedJournalsKey, raw);
    }
    final prefs = await _prefs;
    final journals = prefs.getStringList(_unopenedJournalsKey);
    if (journals == null) return;
    final waiting = <String>[];
    for (final raw in journals) {
      final opened = await _cacheStore.open(raw);
      if (opened == null) {
        if (_cacheStore.keystoreUnavailable) waiting.add(raw);
        continue;
      }
      try {
        await _offlineSyncEngine.mergeEncoded(opened);
      } on FormatException catch (error, stackTrace) {
        _logger.error('A set aside queue is unreadable', error, stackTrace);
      } catch (error, stackTrace) {
        _logger.error('A set aside queue was not added', error, stackTrace);
        waiting.add(raw);
      }
    }
    if (waiting.isEmpty) {
      await prefs.remove(_unopenedJournalsKey);
    } else {
      await prefs.setStringList(_unopenedJournalsKey, waiting);
    }
  }

  bool _isDeletionQueued(SyncEntityType type, Object? id) =>
      _offlineSyncEngine.pendingMutations.any(
        (mutation) =>
            mutation.operation == SyncMutationOperation.delete &&
            mutation.entityKey == '${type.name}:$id',
      );

  /// Adds the records that [_hydrateFromLocalCache] set aside to the ones on
  /// this device.
  Future<void> _recoverUnopenedCaches() async {
    final prefs = await _prefs;
    final caches = prefs.getStringList(_unopenedCachesKey);
    if (caches == null) return;
    final waiting = <String>[];
    for (final raw in caches) {
      try {
        final opened = await _cacheStore.open(raw);
        if (opened == null) {
          if (_cacheStore.keystoreUnavailable) waiting.add(raw);
          continue;
        }
        final snapshot = jsonDecode(opened) as Map<String, dynamic>;
        // A record that the person deleted since then must not come back.
        for (final (key, type) in const [
          ('logs', SyncEntityType.log),
          ('schedules', SyncEntityType.schedule),
          ('medication_events', SyncEntityType.medicationEvent),
        ]) {
          (snapshot[key] as List?)?.removeWhere(
            (record) => record is Map && _isDeletionQueued(type, record['id']),
          );
        }
        final file = parseBackup(
          jsonEncode(<String, dynamic>{
            'backup_version': 1,
            // Without a time, any version in the account wins.
            if (isGuest) 'exported_at': snapshot['cached_at'],
            'snapshot': snapshot,
          }),
        );
        final preview = RestorePreview(
          plan: planRestore(file, _deviceRecords()),
          isComparedWithAccount: isGuest,
        );
        if (await restoreBackup(preview) == null) waiting.add(raw);
      } catch (error, stackTrace) {
        _logger.error('A set aside cache is unreadable', error, stackTrace);
      }
    }
    if (waiting.isEmpty) {
      await prefs.remove(_unopenedCachesKey);
    } else {
      await prefs.setStringList(_unopenedCachesKey, waiting);
    }
  }

  Future<void> _persistTail = Future<void>.value();

  /// Serializes snapshot writes: each request runs after the previous write
  /// finishes, so overlapping full-state serializations can never race or
  /// land out of order. A wedged predecessor (for example a stalled keystore
  /// call) is abandoned after a short grace period rather than blocking all
  /// future persistence. [_writeLocalCacheSnapshot] never throws, keeping
  /// the chain unbroken.
  ///
  /// A write that is queued and has not started yet covers every change made
  /// before it runs, so callers in that window share it.
  Future<void> _persistLocalCache() {
    final queued = _queuedPersist;
    if (queued != null) return queued;
    final next = _persistTail
        .timeout(const Duration(seconds: 5), onTimeout: () {})
        .then((_) {
          _queuedPersist = null;
          return _writeLocalCacheSnapshot();
        });
    _queuedPersist = next;
    _persistTail = next;
    return next;
  }

  Future<void>? _queuedPersist;

  /// True when the last local-cache write failed, meaning changes made in
  /// this session survive only in memory. Surfaced as a warning banner so a
  /// wedged keystore is never a silent data loss.
  bool localPersistenceFailed = false;

  int _persistGeneration = 0;

  /// Completes when a running restore ends. Null when none runs. No other
  /// write of the cache may land between the steps of a restore.
  Future<void>? _restoreRunning;

  Future<void> _writeLocalCacheSnapshot() async {
    while (_restoreRunning != null) {
      await _restoreRunning;
    }
    // The persist tail abandons a wedged predecessor after a timeout but
    // cannot cancel it; the generation stamp keeps that late writer from
    // clobbering a newer snapshot when it finally completes.
    final generation = ++_persistGeneration;
    try {
      final prefs = await _prefs;
      final snapshot = _buildLocalCacheSnapshot();
      final sealed = await _cacheStore.seal(jsonEncode(snapshot));
      if (generation != _persistGeneration) return;
      if (!await prefs.setString(_localCacheKey, sealed)) {
        throw StateError('The local cache was not stored');
      }
      if (localPersistenceFailed) {
        localPersistenceFailed = false;
        notifyListenersSafe();
      }
    } catch (e, stackTrace) {
      _logger.warning('Unable to persist local cache', e, stackTrace);
      if (!localPersistenceFailed) {
        localPersistenceFailed = true;
        notifyListenersSafe();
      }
    }
  }

  int get pendingMutationCount => _offlineSyncEngine.pendingCount;

  /// Health changes the server refused after repeated attempts. Exposed
  /// so settings can show WHAT could not sync, not just a count.
  List<SyncMutation> get deadLetteredMutations =>
      List.unmodifiable(_offlineSyncEngine.deadLetteredMutations);

  /// Puts every dead-lettered change back in the queue and kicks a sync.
  Future<int> retryDeadLetteredMutations() async {
    final requeued = await _offlineSyncEngine.requeueDeadLetters();
    if (requeued > 0) {
      await _markSyncPending('$requeued changes queued for retry');
      unawaited(syncPendingMutations());
      notifyListenersSafe();
    }
    return requeued;
  }

  Future<void> discardDeadLetteredMutations() async {
    await _offlineSyncEngine.discardDeadLetters();
    notifyListenersSafe();
  }

  /// True when the account may hold Motion Coach results that this device
  /// does not show.
  bool historyMayBeTruncated = false;

  /// True when the last [loadUser] copied everything in the account to this
  /// device and stored it here. Only then may the account be deleted while
  /// the person keeps their records.
  bool _accountCopyIsComplete = false;
  int get healthDataVersion => _healthDataVersion;

  LongitudinalAnalyticsResult get longitudinalInsights {
    return _analyticsCache ??= _longitudinalAnalytics.analyze(
      symptoms: _symptomObservations(),
      medicationEvents: _medicationAdherenceEvents(),
      therapySessions: _therapyObservations(),
    );
  }

  void _invalidateAnalytics() {
    _analyticsCache = null;
    _healthDataVersion += 1;
  }

  Iterable<SymptomObservation> _symptomObservations() sync* {
    for (final entry in log) {
      if (entry.length < 3) continue;
      final occurredAt = _parseLogTimestamp(entry[0]);
      if (occurredAt == null) continue;
      yield SymptomObservation(
        occurredAt: occurredAt,
        severity: _severityScore(entry[2]),
        symptom: entry[1],
      );
    }
  }

  Iterable<MedicationAdherenceEvent> _medicationAdherenceEvents() sync* {
    for (final event in medicationEvents) {
      final scheduledAt = DateTime.tryParse(
        event['scheduled_at']?.toString() ?? '',
      );
      if (scheduledAt == null) continue;
      final takenAt = DateTime.tryParse(event['taken_at']?.toString() ?? '');
      yield MedicationAdherenceEvent(
        medicationName: event['medication_name']?.toString() ?? 'Medication',
        scheduledAt: scheduledAt,
        takenAt: event['status'] == 'taken' ? takenAt : null,
      );
    }
  }

  Iterable<TherapyObservation> _therapyObservations() sync* {
    for (final session in recoverySessions) {
      final completedAt = _parseRecoverySessionDate(session['completed_at']);
      if (completedAt == null) continue;
      yield TherapyObservation(
        completedAt: completedAt,
        therapyType: session['type']?.toString() ?? 'therapy',
      );
    }
  }

  double _severityScore(String severity) {
    switch (severity.trim().toLowerCase()) {
      case 'very mild':
        return 1;
      case 'mild':
        return 2;
      case 'moderate':
        return 3;
      case 'severe':
        return 4;
      case 'very severe':
        return 5;
      default:
        return double.tryParse(severity) ?? 0;
    }
  }

  DateTime _nextMutationTimestamp() {
    final nowMicros = DateTime.now().toUtc().microsecondsSinceEpoch;
    _lastMutationMicros = max(nowMicros, _lastMutationMicros + 1);
    return DateTime.fromMicrosecondsSinceEpoch(
      _lastMutationMicros,
      isUtc: true,
    );
  }

  void _observeMutationTimestamp(DateTime timestamp) {
    _lastMutationMicros = max(
      _lastMutationMicros,
      timestamp.toUtc().microsecondsSinceEpoch,
    );
  }

  void _observeCloudVersions(Iterable<Map<String, dynamic>> records) {
    for (final record in records) {
      final timestamp = DateTime.tryParse(
        record['client_updated_at']?.toString() ?? '',
      );
      if (timestamp != null) _observeMutationTimestamp(timestamp);
    }
  }

  Future<void> _queueHealthMutation({
    required SyncEntityType entityType,
    required String entityId,
    required SyncMutationOperation operation,
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) async {
    await _offlineSyncEngine.enqueue(
      mutationId: _uuid.v4(),
      entityType: entityType,
      entityId: entityId,
      operation: operation,
      payload: _queuePayload(entityType, payload),
      clientUpdatedAt: _nextMutationTimestamp(),
    );
  }

  Future<int> _replayPendingMutations() async {
    // Health records stay queued on the device until there is an account that
    // may receive them.
    await _settleAccountDeletion();
    final String? owner = _backupOwner;
    if (owner == null) return 0;
    await _completeMotionBulkDeleteIfPending();
    if (_backupOwner != owner || _offlineSyncEngine.pendingCount == 0) {
      return 0;
    }

    if (!await _ensureCloudUserRecord(owner) || _backupOwner != owner) {
      await _markSyncPending(
        '${_offlineSyncEngine.pendingCount} changes pending',
      );
      return 0;
    }

    final preferences = MotionCoachPreferences.shared;
    if (!preferences.isLoaded) await preferences.load();
    if (_backupOwner != owner) return 0;
    final acknowledged = await _offlineSyncEngine.replay((mutations) async {
      final Set<String> skipped = <String>{};
      final List<Map<String, dynamic>> batch = [];
      for (final mutation in mutations) {
        if (!preferences.syncResultsEnabled &&
            mutation.entityType == SyncEntityType.motionSession &&
            mutation.operation == SyncMutationOperation.upsert) {
          skipped.add(mutation.mutationId);
        } else {
          batch.add(mutation.toRpcJson());
        }
      }
      if (batch.isEmpty) return skipped;
      return skipped..addAll(
        await _cloud.applyHealthMutations(batch, expectedUserId: owner),
      );
    });
    final deadLettered = _offlineSyncEngine.deadLetteredMutations.length;
    if (deadLettered > 0) {
      // Quarantined after repeated server rejections: unblocks the rest
      // of the journal, but the loss must never be silent.
      await _markSyncFailure(
        '$deadLettered ${deadLettered == 1 ? 'change' : 'changes'} could '
        'not be synced',
      );
    } else if (_offlineSyncEngine.pendingCount == 0) {
      await _markSyncSuccess('All changes synced');
    } else {
      await _markSyncPending(
        '${_offlineSyncEngine.pendingCount} changes pending',
      );
    }
    return acknowledged;
  }

  Future<bool> syncPendingMutations() async {
    final bool motionDeletePending = _hasMotionSweepPending(await _prefs);
    if (_offlineSyncEngine.pendingCount == 0 && !motionDeletePending) {
      return true;
    }
    if (!_cloud.isEnabled) {
      await _markSyncPending(
        '${_offlineSyncEngine.pendingCount} changes pending',
      );
      return false;
    }

    await _replayPendingMutations();
    notifyListenersSafe();
    return _offlineSyncEngine.pendingCount == 0 &&
        !_hasMotionSweepPending(await _prefs);
  }

  /// Puts the changes of the queue into the lists of records. They are newer
  /// than the cache and than what the account returned.
  ///
  /// After a load, [refused] has the changes that the server refused and whose
  /// record was here before and is not in the account. Such a record stays. Any
  /// other refused change can be older than what is here, so it waits on its
  /// own page until the person decides. [changes] has what was queued
  /// meanwhile, and [versions] the time of each loaded row. A row that another
  /// device changed later stays.
  void _applyPendingMutationsToLocalState({
    Iterable<SyncMutation> refused = const <SyncMutation>[],
    Iterable<SyncMutation> changes = const <SyncMutation>[],
    Map<String, DateTime?> versions = const <String, DateTime?>{},
  }) {
    // A guest has every record in the queue, so each lookup must be fast.
    // A record without an id keeps its place under a key of its own.
    const noId = '\u0000';
    Map<String, List<String>> byId(
      List<String> ids,
      List<List<String>> records,
    ) => <String, List<String>>{
      for (var i = 0; i < records.length; i += 1)
        i < ids.length && ids[i].isNotEmpty ? ids[i] : '$noId$i': records[i],
    };
    Map<String, Map<String, dynamic>> mapsById(
      List<Map<String, dynamic>> records,
    ) => <String, Map<String, dynamic>>{
      for (final (index, record) in records.indexed)
        record['id']?.toString() ?? '$noId$index': record,
    };

    final logs = byId(logIDs, log);
    final schedules = byId(scheduleIDs, schedule);
    final sessions = mapsById(recoverySessions);
    final events = mapsById(medicationEvents);
    for (final mutation in <SyncMutation>[
      ...refused,
      for (final change in changes)
        if (!(versions[change.entityKey]?.isAfter(change.clientUpdatedAt) ??
            false))
          change,
      ..._offlineSyncEngine.pendingMutations,
    ]) {
      final id = mutation.entityId;
      final isDeletion = mutation.operation == SyncMutationOperation.delete;
      String field(String name) => mutation.payload[name]?.toString() ?? '';
      switch (mutation.entityType) {
        case SyncEntityType.log:
          isDeletion
              ? logs.remove(id)
              : logs[id] = <String>[
                  field('time'),
                  field('symptom'),
                  field('severity'),
                ];
        case SyncEntityType.schedule:
          final times = field('times');
          isDeletion
              ? schedules.remove(id)
              : schedules[id] = <String>[
                  field('name'),
                  field('details'),
                  field('days'),
                  if (times.isNotEmpty) times,
                ];
        case SyncEntityType.recoverySession:
          final session = isDeletion
              ? null
              : _normalizedRecoverySession(<String, dynamic>{
                  ...mutation.payload,
                  'id': id,
                });
          if (isDeletion) sessions.remove(id);
          if (session != null) sessions[id] = session;
        case SyncEntityType.medicationEvent:
          isDeletion
              ? events.remove(id)
              : events[id] = <String, dynamic>{
                  ...mutation.payload,
                  'id': id,
                  'client_updated_at': mutation.clientUpdatedAt
                      .toIso8601String(),
                };
        case SyncEntityType.motionSession:
          // Local truth lives in MotionSessionHistory, which already holds
          // the record before its mutation is queued; nothing to re-apply.
          break;
      }
    }
    List<String> ids(Iterable<String> keys) => <String>[
      for (final key in keys) key.startsWith(noId) ? '' : key,
    ];
    final logRows = logs.values.toList();
    final scheduleRows = schedules.values.toList();
    log
      ..clear()
      ..addAll(logRows);
    logIDs
      ..clear()
      ..addAll(ids(logs.keys));
    schedule
      ..clear()
      ..addAll(scheduleRows);
    scheduleIDs
      ..clear()
      ..addAll(ids(schedules.keys));
    recoverySessions
      ..clear()
      ..addAll(sessions.values);
    medicationEvents
      ..clear()
      ..addAll(events.values);

    if (log.length > 1) {
      final order = List<int>.generate(log.length, (index) => index)
        ..sort((a, b) {
          final dateA = _parseLogTimestamp(log[a][0]);
          final dateB = _parseLogTimestamp(log[b][0]);
          if (dateA == null && dateB == null) return a.compareTo(b);
          if (dateA == null) return 1;
          if (dateB == null) return -1;
          return dateB.compareTo(dateA);
        });
      sortLog(order);
    }
    exerNum = totalRecoverySessions;
    calcMeds();
    _invalidateAnalytics();
  }

  String _normalizedDisplayName(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? _unnamedMember : trimmed;
  }

  String _effectiveProfileImage(String? candidate) {
    final trimmed = candidate?.trim() ?? '';
    return trimmed.isEmpty ? 'images/711128.png' : trimmed;
  }

  /// Only bundled asset references may be published to shared tables.
  /// Device file paths leak app sandbox identifiers to every reader, break
  /// on other devices, and go stale when the OS purges the picker cache.
  String _cloudSafeProfileImage(String? candidate) {
    final value = _effectiveProfileImage(candidate);
    return value.startsWith('images/') ? value : 'images/711128.png';
  }

  String? _ensuredUserRecordUid;

  Future<bool> _ensureCloudUserRecord(String uid) async {
    // Existence only needs proving once per session per uid; re-upserting
    // on every like and comment is a wasted round-trip.
    if (_ensuredUserRecordUid == uid) return true;
    final ensured = await _ensureCloudUserRecordUncached(uid);
    if (ensured) _ensuredUserRecordUid = uid;
    return ensured;
  }

  Future<bool> _ensureCloudUserRecordUncached(String uid) async {
    // A new row would look like an account that still exists.
    if (_accountDeletion != null || _isOtherAccount) return false;
    return _cloud.upsertUser(
      id: uid,
      name: _normalizedDisplayName(name == '[Name]' ? '' : name),
      age: age,
      profileImage: _cloudSafeProfileImage(image),
      email: email == '[Email]' ? null : email,
    );
  }

  /// Load user data from cloud backend
  /// True only when the last [loadUser] call reached the cloud and the
  /// profile row was definitively absent. Transient failures leave this
  /// false so boot logic never discards a stored user ID on a flaky call.
  bool profileConfirmedAbsent = false;

  Future<bool> loadUser() async {
    final key = '$_accountEpoch:$_backupOwner';
    while (true) {
      final running = _accountLoad;
      if (running == null) break;
      if (running.key == key) return running.result;
      // It belongs to an account that is not in use anymore.
      await running.result;
      if (identical(_accountLoad?.result, running.result)) _accountLoad = null;
    }
    final result = _loadUser();
    final load = _accountLoad = (key: key, result: result);
    try {
      return await result;
    } finally {
      if (identical(_accountLoad?.result, load.result)) _accountLoad = null;
    }
  }

  /// The load in progress. A second call for the same account shares it.
  ({String key, Future<bool> result})? _accountLoad;

  /// Counts sign-outs and other changes of who uses this device. A load that
  /// began before such a change must not write its rows afterwards.
  int _accountEpoch = 0;

  Future<bool> _loadUser() async {
    profileConfirmedAbsent = false;
    _accountCopyIsComplete = false;
    // A record can be saved and sent while the rows arrive, and is then
    // missing from rows that were read before it.
    final changes = _offlineSyncEngine.startRecording();
    try {
      await _settleAccountDeletion();
      // A guest has no cloud profile to load.
      // During a sign-in the session already exists, and the records of the
      // guest may not be queued yet.
      if (_accountMode == _guestMode || (hasProfile && isGuest)) {
        await _markSyncPending('Saved on this device');
        return true;
      }
      if (!_cloud.isEnabled) {
        _logger.warning('Cloud backend is not available for user loading.');
        await _markSyncPending('Cloud unavailable - showing local cache');
        return hasCachedData;
      }

      final uid = await _resolveUserId();
      // The rows of an account that is being deleted must not replace the
      // records here.
      if (uid == null || _accountDeletion != null) {
        _logger.debug('No account to load');
        return false;
      }

      final String? expectedOwner = _backupOwner;
      final epoch = _accountEpoch;
      bool isCurrent() =>
          epoch == _accountEpoch && _backupOwner == expectedOwner;
      await _replayPendingMutations();
      if (!isCurrent()) return false;
      final snapshot = await _healthSyncCoordinator.loadParallel(
        user: () => _cloud.getUser(uid),
        logs: () => _cloud.getLogs(uid),
        schedules: () => _cloud.getSchedules(uid),
        recoverySessions: () => _cloud.getRecoverySessions(uid),
        medicationEvents: () => _cloud.getMedicationEvents(uid),
        motionSessions: () => _cloud.getMotionSessions(uid),
      );
      if (!isCurrent()) return false;
      final userData = snapshot.user;
      if (userData == null) {
        // getUser rethrows on failure, so reaching null here means the
        // query succeeded and the row genuinely does not exist. Only a
        // full-account session can confirm absence: an anonymous session
        // querying a real account's row always sees nothing (RLS).
        profileConfirmedAbsent = _cloud.hasFullAccount;
        _logger.debug('User not found in cloud database');
        await _markSyncFailure('Cloud user profile not found');
        return false;
      }

      final userName = userData['name']?.toString().trim() ?? '';
      final userEmail = userData['email']?.toString().trim() ?? '';
      final userImage = userData['profile_image']?.toString().trim() ?? '';

      name = userName.isEmpty ? '[Name]' : userName;
      email = userEmail.isEmpty ? '[Email]' : userEmail;
      age = (userData['age'] as num?)?.toInt() ?? 0;
      final cloudImage = userImage.isEmpty ? 'images/711128.png' : userImage;
      // The cloud row never stores device file paths, so a locally picked
      // photo must survive sync instead of being reset to the default.
      final localIsDevicePhoto =
          image.isNotEmpty && !image.startsWith('images/');
      if (!(cloudImage == 'images/711128.png' && localIsDevicePhoto)) {
        image = cloudImage;
      }

      // The server reserves one community alias per account (identity
      // trigger); adopting it here keeps the member's public identity
      // stable across devices and reinstalls.
      final cloudAlias = userData['community_alias']?.toString().trim() ?? '';
      if (cloudAlias.isNotEmpty) {
        final aliasPrefs = await _prefs;
        await aliasPrefs.setString('community_alias', cloudAlias);
      }

      _observeCloudVersions(snapshot.logs);
      _observeCloudVersions(snapshot.schedules);
      _observeCloudVersions(snapshot.recoverySessions);
      _observeCloudVersions(snapshot.medicationEvents);
      _observeCloudVersions(snapshot.motionSessions);
      final waiting = _offlineSyncEngine.pendingCount;
      final motionComplete = await _mergeCloudMotionSessions(
        snapshot.motionSessions,
        owner: uid,
      );
      if (!isCurrent()) return false;
      if (_offlineSyncEngine.pendingCount > waiting) {
        await _replayPendingMutations();
        if (!isCurrent()) return false;
      }

      // The other lists are complete, because the backend service throws when
      // it cannot read every row.
      historyMayBeTruncated = !motionComplete;

      final versions = <String, DateTime?>{
        for (final (type, rows) in [
          (SyncEntityType.log, snapshot.logs),
          (SyncEntityType.schedule, snapshot.schedules),
          (SyncEntityType.recoverySession, snapshot.recoverySessions),
          (SyncEntityType.medicationEvent, snapshot.medicationEvents),
        ])
          for (final row in rows)
            '${type.name}:${row['id']}': _doseTime(row, 'client_updated_at'),
      };
      final customSymptoms = <String>{};
      final shown = <String>{
        for (final id in logIDs) '${SyncEntityType.log.name}:$id',
        for (final id in scheduleIDs) '${SyncEntityType.schedule.name}:$id',
        for (final session in recoverySessions)
          '${SyncEntityType.recoverySession.name}:${session['id']}',
        for (final event in medicationEvents)
          '${SyncEntityType.medicationEvent.name}:${event['id']}',
      };
      final refused = <SyncMutation>[
        for (final change in _offlineSyncEngine.deadLetteredMutations)
          if (shown.contains(change.entityKey) &&
              !versions.containsKey(change.entityKey))
            change,
      ];

      log.clear();
      logIDs.clear();
      for (final logEntry in snapshot.logs) {
        final parsedData = _decodeDataField(logEntry['data']);
        if (parsedData[_symptomNameField] case final String name) {
          customSymptoms.add(name);
        }
        log.add(<String>[
          (logEntry['event_time'] ?? parsedData['time'] ?? '').toString(),
          (logEntry['symptom'] ??
                  parsedData['symptom'] ??
                  logEntry['title'] ??
                  '')
              .toString(),
          (logEntry['severity'] ?? parsedData['severity'] ?? '').toString(),
        ]);
        logIDs.add((logEntry['id'] ?? '').toString());
      }
      sortTime();

      schedule.clear();
      scheduleIDs.clear();
      for (final scheduleEntry in snapshot.schedules) {
        final parsedData = _decodeDataField(scheduleEntry['data']);
        final scheduleTimes = (parsedData['times'] ?? '').toString();
        schedule.add(<String>[
          (parsedData['name'] ?? scheduleEntry['title'] ?? '').toString(),
          (scheduleEntry['details'] ?? parsedData['details'] ?? '').toString(),
          (scheduleEntry['days'] ?? parsedData['days'] ?? '').toString(),
          if (scheduleTimes.isNotEmpty) scheduleTimes,
        ]);
        scheduleIDs.add((scheduleEntry['id'] ?? '').toString());
      }

      recoverySessions
        ..clear()
        ..addAll(
          snapshot.recoverySessions
              .map(_normalizedRecoverySession)
              .whereType<Map<String, dynamic>>(),
        );
      exerNum = totalRecoverySessions;

      final doses = keepLocalDoseTimes(
        snapshot.medicationEvents,
        medicationEvents,
      );
      medicationEvents
        ..clear()
        ..addAll(doses);

      _applyPendingMutationsToLocalState(
        refused: refused,
        changes: changes.values,
        versions: versions,
      );
      calcMeds();
      _invalidateAnalytics();
      await _persistLocalCache();
      if (!isCurrent()) return false;
      await _addSymptomNames(customSymptoms);
      if (!isCurrent()) return false;
      _accountCopyIsComplete =
          !historyMayBeTruncated && !localPersistenceFailed;
      if (_offlineSyncEngine.pendingCount == 0) {
        await _markSyncSuccess('Synced successfully');
      } else {
        await _markSyncPending(
          '${_offlineSyncEngine.pendingCount} changes pending',
        );
      }
      notifyListenersSafe();
      _logger.info('User data loaded from cloud successfully');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error loading user', e, stackTrace);
      await _markSyncFailure('Sync failed - using local cache');
      return false;
    } finally {
      _offlineSyncEngine.stopRecording(changes);
    }
  }

  /// The field of a symptom entry that holds the name of a custom symptom.
  static const String _symptomNameField = 'custom_symptom';

  /// Adds the custom symptoms of the loaded entries to the ones here. Signing
  /// out removes the names, and without them an entry such as "Hand cramps:
  /// left hand" reads as one long note.
  Future<void> _addSymptomNames(Set<String> names) async {
    final store = CustomSymptomStore.shared;
    final known = <String>{for (final name in store.known) name.toLowerCase()};
    final missing = <String>[
      for (final name in names)
        if (!known.contains(name.toLowerCase())) name,
    ];
    if (missing.isEmpty) return;
    try {
      await store.restore(missing);
    } catch (error, stackTrace) {
      _logger.warning('Custom symptoms were not stored', error, stackTrace);
    }
  }

  /// What is queued for [payload]. The account keeps the text of a symptom
  /// entry as it is, so the name of a custom symptom travels with it.
  Map<String, dynamic> _queuePayload(
    SyncEntityType type,
    Map<String, dynamic> payload,
  ) {
    if (type != SyncEntityType.log || payload['symptom'] is! String) {
      return payload;
    }
    final name = splitSymptom(payload['symptom']).symptom;
    return name == null || commonSymptoms.contains(name)
        ? payload
        : <String, dynamic>{...payload, _symptomNameField: name};
  }

  Future<CloudAuthProfile?> signInWithGoogle() async {
    return _cloud.signInWithGoogle();
  }

  void cancelGoogleSignIn() => _cloud.cancelGoogleSignIn();

  Future<CloudAuthProfile?> signInWithApple() async {
    return _cloud.signInWithApple();
  }

  Future<CloudAuthProfile?> signUpWithEmailPassword({
    required String email,
    required String password,
  }) async {
    return _cloud.signUpWithEmailPassword(email: email, password: password);
  }

  Future<CloudAuthProfile?> signInWithEmailPassword({
    required String email,
    required String password,
  }) async {
    return _cloud.signInWithEmailPassword(email: email, password: password);
  }

  Future<bool?> isCurrentUserEmailVerified() async {
    return _cloud.isCurrentUserEmailVerified();
  }

  /// The last link from an email that nobody has answered.
  ValueListenable<AccountLink?> get accountLink => _cloud.accountLink;

  /// A link can sign in the member of this device again, for example while the
  /// backup is paused. Every other link needs an answer on the account screen.
  void _onAccountLink() {
    if (_cloud.accountLink.value case VerifiedLink(
      :final profile,
    ) when hasProfile && !isGuest && profile.userId == _userId) {
      _cloud.useVerifiedAccount(profile);
      unawaited(syncPendingMutations());
      notifyListenersSafe();
    }
  }

  Stream<void> get passwordRecoveryEvents => _cloud.passwordRecoveryEvents;
  bool get isPasswordRecoveryPending => _cloud.isPasswordRecoveryPending;

  Future<bool> resendEmailVerification(String email) async {
    return _cloud.resendEmailVerification(email);
  }

  Future<bool> requestPasswordReset(String email) async {
    return _cloud.requestPasswordReset(email);
  }

  Future<bool> updatePassword(String password) async {
    return _cloud.updatePassword(password);
  }

  Future<bool> syncNow({bool includeCommunity = true}) async {
    if (_isSyncInProgress) return false;

    _isSyncInProgress = true;
    notifyListenersSafe();

    try {
      if (!_cloud.isEnabled) {
        await _markSyncFailure('Cloud unavailable');
        return false;
      }
      await _settleAccountDeletion();
      if (_backupOwner == null) {
        await _markSyncPending(
          '${_offlineSyncEngine.pendingCount} changes pending',
        );
        return false;
      }

      final userLoaded = await loadUser();
      if (!userLoaded) {
        await _markSyncFailure('Sync failed');
        return false;
      }

      if (includeCommunity) {
        await loadCommunityPosts(limit: 100);
      }

      await _persistLocalCache();
      // loadUser may have left mutations queued (for example a replay batch
      // the server rejected); reporting success then would hide unsynced
      // health data behind a green banner.
      if (_offlineSyncEngine.pendingCount > 0) {
        await _markSyncPending(
          '${_offlineSyncEngine.pendingCount} changes pending',
        );
        return false;
      }
      await _markSyncSuccess('Synced successfully');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Manual sync failed', e, stackTrace);
      await _markSyncFailure('Sync failed');
      return false;
    } finally {
      _isSyncInProgress = false;
      notifyListenersSafe();
    }
  }

  /// Writes every record of this person as the text of a backup file.
  ///
  /// The file has what this device has. For a guest that is everything, and an
  /// account is loaded completely, so `history_complete` is false only when
  /// some Motion Coach results of the account are not on this device.
  Future<String> exportBackupJson() async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    final snapshot = _buildLocalCacheSnapshot();
    // A photo stays on its device, and its path means nothing elsewhere.
    snapshot['profile']['image'] = _cloudSafeProfileImage(image);
    final symptoms = CustomSymptomStore.shared;
    final payload = <String, dynamic>{
      'format': backupFormatName,
      'backup_version': backupVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'account_id': isGuest ? null : await getUID(),
      'history_complete': !historyMayBeTruncated,
      'record_counts': <String, int>{
        RecordKind.symptoms.name: log.length,
        RecordKind.medications.name: schedule.length,
        RecordKind.doses.name: medicationEvents.length,
        RecordKind.practice.name: recoverySessions.length,
        RecordKind.motion.name: history.entries.length,
      },
      'sync': <String, dynamic>{
        'last_sync_at': _lastSyncAt?.toIso8601String(),
        'last_sync_status': _lastSyncStatus,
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

  /// The records on this device, for a comparison with a backup file.
  DeviceRecords _deviceRecords({
    String? accountId,
    bool Function(String id, DateTime completedAt)? isMotionDeleted,
  }) {
    final snapshot = _buildLocalCacheSnapshot();
    final symptoms = CustomSymptomStore.shared;
    return DeviceRecords(
      records: <RecordKind, List<Map<String, dynamic>>>{
        RecordKind.symptoms: snapshot['logs'],
        RecordKind.medications: snapshot['schedules'],
        RecordKind.doses: medicationEvents,
        RecordKind.practice: recoverySessions,
        RecordKind.motion: <Map<String, dynamic>>[
          for (final entry in MotionSessionHistory.shared.entries)
            <String, dynamic>{
              'id': entry.id,
              'routine_id': entry.routineId,
              'completed_at': entry.completedAt.toIso8601String(),
            },
        ],
      },
      accountId: accountId,
      accountEmail: email == '[Email]' ? null : email,
      isGuest: isGuest,
      hasName: hasPersonalName,
      hasAge: age > 0,
      // On a profile without a stored mode, an address means an account.
      hasEmail:
          email != '[Email]' || (_accountMode == null && isCloudConfigured),
      weeklyGoals: (
        speech: weeklySpeechExerciseGoal,
        physical: weeklyPhysicalExerciseGoal,
      ),
      customSymptoms: symptoms.names,
      motionCapacity: MotionSessionHistory.maximumEntries,
      isMotionDeleted: isMotionDeleted ?? (_, _) => false,
    );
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
    if (isGuest) {
      // A profile from before local ids gets one, and the restore stores it.
      final id = _userId ??= _uuid.v4();
      return RestorePreview(
        plan: planRestore(file, _deviceRecords(accountId: id)),
        isComparedWithAccount: true,
        accountId: id,
      );
    }

    // Another device may have changed the account since the last load.
    final uid = await getUID();
    await loadUser();
    var isCompared = _accountCopyIsComplete;
    final deletedIds = _deletedMotionIds();
    DateTime? cutoff = uid == null
        ? null
        : _motionDeletionCutoff(await _prefs, uid);
    try {
      final remote = await _cloud.getMotionSessionDeletions(<String>[
        for (final record in file.of(RecordKind.motion))
          if (history.byId(record['id'] as String) == null)
            record['id'] as String,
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
        _deviceRecords(accountId: uid, isMotionDeleted: isMotionDeleted),
      ),
      isComparedWithAccount: isCompared,
      accountId: uid,
      isMotionDeleted: isMotionDeleted,
    );
  }

  /// Adds the records of a backup file to the ones on this device.
  ///
  /// Every store gets the new records or none does, also when the app stops in
  /// between. Returns what was added, or null when nothing was.
  Future<RestorePlan?> restoreBackup(RestorePreview preview) async {
    final done = Completer<void>();
    final RestorePlan plan;
    try {
      plan = await _offlineSyncEngine.exclusively((enqueueAll) async {
        // A write that hangs is abandoned here as in [_persistLocalCache]. The
        // new generation keeps it from landing later.
        await _persistTail.timeout(
          const Duration(seconds: 5),
          onTimeout: () {},
        );
        _restoreRunning = done.future;
        _persistGeneration += 1;
        return _storeRestore(preview, enqueueAll);
      });
    } catch (error, stackTrace) {
      _logger.error('Backup restore failed', error, stackTrace);
      return null;
    } finally {
      _restoreRunning = null;
      done.complete();
    }
    if (plan.changesAnything) {
      if (plan.added[RecordKind.medications]!.isNotEmpty) {
        unawaited(_syncMedicationReminders());
      }
      await _markSyncPending('Backup restored locally');
      unawaited(syncPendingMutations());
      notifyListenersSafe();
    }
    return plan;
  }

  Future<RestorePlan> _storeRestore(
    RestorePreview preview,
    EnqueueAll enqueueAll,
  ) async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    // The records may have changed since the person saw the preview.
    final plan = planRestore(
      preview.plan.file,
      _deviceRecords(
        accountId: preview.accountId,
        isMotionDeleted: preview.isMotionDeleted,
      ),
    );
    if (!plan.changesAnything) return plan;
    if (isGuest && await getUID() == null) await setUID(preview.accountId!);

    final deleted = <String>{
      for (final mutation in _offlineSyncEngine.pendingMutations)
        if (mutation.operation == SyncMutationOperation.delete)
          mutation.entityKey,
    };
    // Without a comparison, the account can hold a newer version of a record.
    // The time of the export then lets that version win.
    var exported = plan.file.exportedAt?.toUtc() ?? DateTime.utc(2000);
    if (exported.isAfter(DateTime.now())) exported = DateTime.now().toUtc();
    SyncMutation upsert(
      SyncEntityType type,
      String id,
      Map<String, dynamic> payload,
    ) {
      final isNew =
          preview.isComparedWithAccount || deleted.contains('${type.name}:$id');
      if (!isNew) exported = exported.add(const Duration(microseconds: 1));
      return _upsert(type, id, payload, at: isNew ? null : exported);
    }

    final records = plan.added;
    final motion = <MotionSessionRecord>[
      for (final record in records[RecordKind.motion]!)
        MotionSessionRecord.fromJson(record),
    ];
    final sessions = <Map<String, dynamic>>[
      for (final record in records[RecordKind.practice]!)
        // This also gives an early record the title of its video.
        ?_normalizedRecoverySession(<String, dynamic>{
          ...record,
          if (record['title'] == '') 'title': null,
        }),
    ];
    final doses = <Map<String, dynamic>>[];
    final mutations = <SyncMutation>[
      for (final record in records[RecordKind.symptoms]!)
        upsert(SyncEntityType.log, record['id'], <String, dynamic>{
          for (final field in const ['time', 'symptom', 'severity'])
            field: record[field],
        }),
      for (final record in records[RecordKind.medications]!)
        upsert(SyncEntityType.schedule, record['id'], <String, dynamic>{
          for (final field in const ['name', 'details', 'days', 'times'])
            field: record[field],
        }),
      for (final session in sessions)
        upsert(SyncEntityType.recoverySession, session['id'], session),
    ];
    for (final record in records[RecordKind.doses]!) {
      final mutation = upsert(
        SyncEntityType.medicationEvent,
        record['id'],
        _doseFields(record),
      );
      mutations.add(mutation);
      doses.add(<String, dynamic>{
        ...mutation.payload,
        'client_updated_at': mutation.clientUpdatedAt.toIso8601String(),
      });
    }
    for (final record in motion) {
      if (await _motionPayload(record) case final payload?) {
        mutations.add(upsert(SyncEntityType.motionSession, record.id, payload));
      }
    }

    final snapshot = _buildLocalCacheSnapshot();
    (snapshot['logs'] as List).addAll(records[RecordKind.symptoms]!);
    (snapshot['schedules'] as List).addAll(records[RecordKind.medications]!);
    (snapshot['medication_events'] as List).addAll(doses);
    final progress = snapshot['recovery_progress'] as Map<String, dynamic>;
    (progress['sessions'] as List).addAll(sessions);
    final speechGoal = plan.usesGoals ? plan.file.weeklySpeechGoal : null;
    final physicalGoal = plan.usesGoals ? plan.file.weeklyPhysicalGoal : null;
    if (speechGoal != null) progress['weekly_speech_goal'] = speechGoal;
    if (physicalGoal != null) progress['weekly_physical_goal'] = physicalGoal;
    final profile = snapshot['profile'] as Map<String, dynamic>;
    if (plan.name != null) profile['name'] = plan.name;
    if (plan.age != null) profile['age'] = plan.age;
    if (plan.email != null) profile['email'] = plan.email;

    final prefs = await _prefs;
    final guard = RestoreGuard(prefs);
    final symptoms = CustomSymptomStore.shared;
    final changesSymptoms =
        plan.customSymptoms.isNotEmpty || plan.formerSymptoms.isNotEmpty;
    try {
      await guard.begin(const <String>[
        _localCacheKey,
        SharedPreferencesMutationJournalStore.defaultStorageKey,
        CustomSymptomStore.storageKey,
        MotionSessionHistory.storageKey,
      ]);
      if (motion.isNotEmpty) await history.mergeFromCloud(motion);
      if (changesSymptoms) {
        await symptoms.restore(
          plan.customSymptoms,
          removed: plan.formerSymptoms,
        );
      }
      final sealed = await _cacheStore.seal(jsonEncode(snapshot));
      if (!await prefs.setString(_localCacheKey, sealed)) {
        throw StateError('The restored records were not stored');
      }
      await enqueueAll(mutations, commit: guard.commit);
    } catch (_) {
      try {
        await guard.rollBack();
        if (motion.isNotEmpty) await history.load();
        if (changesSymptoms) await symptoms.load();
      } catch (error, stackTrace) {
        _logger.error('The restore was not undone', error, stackTrace);
      }
      rethrow;
    }

    // Everything is stored now. The lists in memory follow in one step.
    if (speechGoal != null) weeklySpeechExerciseGoal = speechGoal;
    if (physicalGoal != null) weeklyPhysicalExerciseGoal = physicalGoal;
    name = plan.name ?? name;
    age = plan.age ?? age;
    email = plan.email ?? email;
    _hasHydratedLocalCache = true;
    // A result that is back must not be removed as deleted later.
    _motionDeletedLocally.removeAll(motion.map((record) => record.id));
    _applyPendingMutationsToLocalState();
    return plan;
  }

  /// Checks and restores the text of a backup file in one step.
  Future<bool> importBackupJson(String rawJson) async {
    try {
      final preview = await previewRestore(parseBackup(rawJson));
      return await restoreBackup(preview) != null;
    } catch (error, stackTrace) {
      _logger.error('Backup import failed', error, stackTrace);
      return false;
    }
  }

  SyncMutation _upsert(
    SyncEntityType type,
    String id,
    Map<String, dynamic> payload, {
    DateTime? at,
  }) => SyncMutation(
    mutationId: _uuid.v4(),
    entityType: type,
    entityId: id,
    operation: SyncMutationOperation.upsert,
    payload: _queuePayload(type, payload),
    clientUpdatedAt: at ?? _nextMutationTimestamp(),
    // The queue numbers it.
    sequence: 0,
  );

  /// Queues each record of this device that has no change in the queue yet, so
  /// that an account receives it. An account that already has a version of the
  /// record keeps its own, because these have the oldest time. A record whose
  /// last change was refused is newer than that, and replaces the refused one.
  Future<void> _queueUnqueuedRecords() async {
    void fillIds(List<String> ids, int length) {
      while (ids.length < length) {
        ids.add('');
      }
      for (var i = 0; i < length; i += 1) {
        if (ids[i].trim().isEmpty) ids[i] = _uuid.v4();
      }
    }

    fillIds(logIDs, log.length);
    fillIds(scheduleIDs, schedule.length);
    final queued = <String>{
      for (final mutation in _offlineSyncEngine.pendingMutations)
        mutation.entityKey,
    };
    final refused = <String>{
      for (final mutation in _offlineSyncEngine.deadLetteredMutations)
        mutation.entityKey,
    };
    final snapshot = _buildLocalCacheSnapshot();
    final all = <(SyncEntityType, List<Map<String, dynamic>>)>[
      (SyncEntityType.log, snapshot['logs']),
      (SyncEntityType.schedule, snapshot['schedules']),
      (SyncEntityType.recoverySession, recoverySessions),
      (
        SyncEntityType.medicationEvent,
        [for (final event in medicationEvents) _doseFields(event)],
      ),
    ];
    await _offlineSyncEngine.enqueueAll(<SyncMutation>[
      for (final (type, records) in all)
        for (final record in records)
          if (record['id'] case final String id
              when id.isNotEmpty && !queued.contains('${type.name}:$id'))
            _upsert(
              type,
              id,
              Map<String, dynamic>.from(record),
              at: refused.contains('${type.name}:$id')
                  ? null
                  : DateTime.utc(2000),
            ),
    ]);
  }

  /// Why the last [createOrSyncAuthenticatedUser] refused the account, or null.
  AuthFailure? signInFailure;

  /// Decides whether the records on this device may go to the account that
  /// just signed in. Returns false when they may not, or when that is unknown.
  Future<bool> _admitSignedInAccount(String? userEmail) async {
    if (!_isOtherAccount) {
      await _settleAccountDeletion(keepsSession: true);
      return _accountDeletion == null;
    }
    // An address belongs to one account. The same address with a new id means
    // that the account of these records was deleted.
    final address = userEmail?.trim().toLowerCase() ?? '';
    if (address.isEmpty || address != email.trim().toLowerCase()) {
      signInFailure = AuthFailure.otherAccount;
      await _cloud.endSessionOnDevice();
      return false;
    }
    await _confirmAccountDeletion(
      _userId!,
      keepsRecords: _accountDeletion?.keepsRecords ?? true,
    );
    await _finishAccountDeletion(keepsSession: true);
    return _accountDeletion == null;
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
      if (!await _admitSignedInAccount(userEmail)) return false;

      // The id is stored only once the account has its row, so that a failure
      // changes nothing here.
      final uid = _cloud.cloudUserId;
      if (uid == null) return false;

      var normalizedName = _normalizedDisplayName(displayName);
      if (preferExistingName) {
        // Sign-in flows only derive a fallback name (email prefix or provider
        // metadata); never let that overwrite the name the user chose.
        final existing = await _cloud.getUser(uid);
        final existingName = existing?['name']?.toString().trim();
        if (existingName != null &&
            existingName.isNotEmpty &&
            existingName != '[Name]') {
          normalizedName = existingName;
        }
      }
      final normalizedEmail = (userEmail != null && userEmail.trim().isNotEmpty)
          ? userEmail.trim()
          : null;
      // A photo stays on the device, so the account gets no path to it.
      final normalizedImage = _effectiveProfileImage(profileImage ?? image);

      // The sign-in call has already replaced the session here, so isGuest
      // is false. The stored mode still tells a local profile apart.
      final wasLocalProfile = hasProfile && _accountMode != _memberMode;
      // Profiles from before the mode was stored have none.
      final wasGuest =
          wasLocalProfile && (_accountMode == _guestMode || email == '[Email]');

      final synced = await _cloud.upsertUser(
        overwrite: true,
        id: uid,
        name: normalizedName,
        age: age,
        profileImage: _cloudSafeProfileImage(normalizedImage),
        email: normalizedEmail,
      );
      if (!synced) return false;
      // Loading the account replaces the lists on this device, so a record of
      // a guest that is not in the queue by then would be lost. When it cannot
      // be queued, this device stays the one of a guest.
      if (wasGuest) await _queueUnqueuedRecords();
      if (wasLocalProfile) await _queueGuestMotionSessions();
      await setUID(uid);
      saveConsentRecord();

      name = normalizedName;
      email = normalizedEmail ?? '[Email]';
      image = normalizedImage;
      firstTime = false;
      await _setAccountMode(_memberMode);

      await loadUser();
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error syncing authenticated user', e, stackTrace);
      return false;
    }
  }

  /// Queues motion results saved before the account existed. The other
  /// records are already in the mutation journal. Motion results enter it
  /// only under an account because their backup has its own preference.
  Future<void> _queueGuestMotionSessions() async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    await _offlineSyncEngine.enqueueAll(
      await _motionMutations(history.entries),
    );
  }

  Future<List<SyncMutation>> _motionMutations(
    Iterable<MotionSessionRecord> records,
  ) async => <SyncMutation>[
    for (final record in records)
      if (await _motionPayload(record) case final payload?)
        _upsert(SyncEntityType.motionSession, record.id, payload),
  ];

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
      await setUID(uid);
      name = _normalizedDisplayName(displayName);
      email = (userEmail != null && userEmail.trim().isNotEmpty)
          ? userEmail.trim()
          : '[Email]';
      image = _effectiveProfileImage(profileImage ?? image);
      firstTime = false;
      await _setAccountMode(_guestMode);
      await _markSyncPending('Saved on this device');
      await _persistLocalCache();
      notifyListenersSafe();
      _logger.info('Local-only user created');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating local user', e, stackTrace);
      return false;
    }
  }

  /// Create a new user in cloud database
  Future<bool> createUser(String userName, int age) async {
    try {
      if (!_cloud.isEnabled) return false;

      final uid = await _resolveUserId();
      if (uid == null || _accountDeletion != null) return false;

      final normalizedName = _normalizedDisplayName(userName);
      final created = await _cloud.upsertUser(
        overwrite: true,
        id: uid,
        name: normalizedName,
        age: age,
        profileImage: _cloudSafeProfileImage(image),
        email: email == '[Email]' ? null : email,
      );
      if (!created) return false;

      await setUID(uid);
      name = normalizedName;
      this.age = age;

      await _persistLocalCache();
      await _markSyncSuccess('Profile created');
      notifyListenersSafe();
      _logger.info('User created successfully');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating user', e, stackTrace);
      return false;
    }
  }

  /// Update user data in cloud database
  Future<bool> updateUser({
    String? userName,
    int? age,
    String? profileImage,
    String? userEmail,
  }) async {
    try {
      if (isGuest) {
        if (userName != null) name = _normalizedDisplayName(userName);
        if (age != null) this.age = age;
        if (profileImage != null) image = _effectiveProfileImage(profileImage);
        if (userEmail != null) {
          email = userEmail.trim().isEmpty ? '[Email]' : userEmail.trim();
        }
        await _persistLocalCache();
        notifyListenersSafe();
        return true;
      }
      if (!_cloud.isEnabled) return false;

      final uid = await _resolveUserId();
      if (uid == null || _accountDeletion != null) return false;

      final nextName = userName != null
          ? _normalizedDisplayName(userName)
          : name;
      final nextEmail = userEmail != null
          ? (userEmail.trim().isEmpty ? '[Email]' : userEmail.trim())
          : email;
      final nextAge = age ?? this.age;
      final nextImage = profileImage != null
          ? _effectiveProfileImage(profileImage)
          : _effectiveProfileImage(image);
      final updated = await _cloud.upsertUser(
        overwrite: true,
        id: uid,
        name: nextName,
        age: nextAge,
        // Device file paths stay local; the cloud row only ever holds
        // bundled asset references.
        profileImage: _cloudSafeProfileImage(nextImage),
        email: nextEmail == '[Email]' ? null : nextEmail,
      );
      if (!updated) return false;

      name = nextName;
      email = nextEmail;
      this.age = nextAge;
      image = nextImage;

      await _persistLocalCache();
      await _markSyncSuccess('Profile updated');
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating user', e, stackTrace);
      return false;
    }
  }

  /// Save a new log entry
  Future<bool> saveLog(String time, String symptom, String severity) async {
    try {
      final logId = _uuid.v4();
      final payload = <String, dynamic>{
        'time': time,
        'symptom': symptom,
        'severity': severity,
      };

      await _queueHealthMutation(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      final entry = <String>[time, symptom, severity];
      // An account that was loaded while the queue was written has already
      // added the entry from it.
      final index = logIDs.indexOf(logId);
      if (index < 0) {
        log.add(entry);
        logIDs.add(logId);
      } else {
        log[index] = entry;
      }
      sortTime();
      _invalidateAnalytics();
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error saving log', e, stackTrace);
      return false;
    }
  }

  /// Update an existing log entry
  /// ID-addressed so a background reload or re-sort between the moment the
  /// UI captured the entry and the moment the user confirms can never edit
  /// a different medical record.
  Future<bool> updateLogEntryById(
    String logId,
    String time,
    String symptom,
    String severity,
  ) async {
    try {
      if (!logIDs.contains(logId)) return false;

      final payload = <String, dynamic>{
        'time': time,
        'symptom': symptom,
        'severity': severity,
      };

      await _queueHealthMutation(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      // The list can change while the queue is written.
      final index = logIDs.indexOf(logId);
      if (index >= 0) {
        log[index] = <String>[time, symptom, severity];
        sortTime();
      }
      _invalidateAnalytics();
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating log', e, stackTrace);
      return false;
    }
  }

  /// Delete a log entry by its stable ID (see [updateLogEntryById]).
  Future<bool> deleteLogById(String logId) async {
    try {
      if (!logIDs.contains(logId)) return false;

      await _queueHealthMutation(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.delete,
      );

      // The list can change while the queue is written.
      final index = logIDs.indexOf(logId);
      if (index >= 0) {
        log.removeAt(index);
        logIDs.removeAt(index);
      }
      _invalidateAnalytics();
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting log', e, stackTrace);
      return false;
    }
  }

  /// Save a new schedule entry
  Future<bool> saveSchedule(
    String medName,
    String details,
    String days, {
    String doseTimes = '',
  }) async {
    try {
      final scheduleId = _uuid.v4();
      final payload = <String, dynamic>{
        'name': medName,
        'details': details,
        'days': days,
        'times': doseTimes,
      };

      await _queueHealthMutation(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      final row = <String>[
        medName,
        details,
        days,
        if (doseTimes.isNotEmpty) doseTimes,
      ];
      // An account that was loaded while the queue was written has already
      // added the medication from it.
      final index = scheduleIDs.indexOf(scheduleId);
      if (index < 0) {
        schedule.add(row);
        scheduleIDs.add(scheduleId);
      } else {
        schedule[index] = row;
      }
      calcMeds();
      _invalidateAnalytics();
      unawaited(_syncMedicationReminders());
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error saving schedule', e, stackTrace);
      return false;
    }
  }

  /// Update an existing schedule entry by its stable ID
  /// (see [updateLogEntryById] for why identity beats position).
  Future<bool> updateScheduleEntryById(
    String scheduleId,
    String medName,
    String details,
    String days, {
    String doseTimes = '',
  }) async {
    try {
      if (!scheduleIDs.contains(scheduleId)) return false;

      final payload = <String, dynamic>{
        'name': medName,
        'details': details,
        'days': days,
        'times': doseTimes,
      };

      await _queueHealthMutation(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.upsert,
        payload: payload,
      );

      // The list can be reloaded while the queue is written.
      final index = scheduleIDs.indexOf(scheduleId);
      if (index >= 0) {
        schedule[index] = <String>[
          medName,
          details,
          days,
          if (doseTimes.isNotEmpty) doseTimes,
        ];
      }
      calcMeds();
      _invalidateAnalytics();
      unawaited(_syncMedicationReminders());
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating schedule', e, stackTrace);
      return false;
    }
  }

  /// Delete a schedule entry by its stable ID (see [updateLogEntryById]).
  Future<bool> deleteScheduleEntryById(String scheduleId) async {
    try {
      if (!scheduleIDs.contains(scheduleId)) return false;

      await _queueHealthMutation(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.delete,
      );

      // The list can be reloaded while the queue is written.
      final index = scheduleIDs.indexOf(scheduleId);
      if (index >= 0) {
        schedule.removeAt(index);
        scheduleIDs.removeAt(index);
      }
      calcMeds();
      _invalidateAnalytics();
      unawaited(_syncMedicationReminders());
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting schedule', e, stackTrace);
      return false;
    }
  }

  /// Doses that are being saved. A second tap finds its dose here before the
  /// first one has reached the list of records.
  final Set<String> _dosesInFlight = {};

  Future<DoseWrite> _guardDose(
    String key,
    Future<DoseWrite> Function() write,
  ) async {
    if (!_dosesInFlight.add(key)) {
      return (result: DoseResult.alreadyRecorded, change: null);
    }
    try {
      return await write();
    } catch (e, stackTrace) {
      _logger.error('Error saving a dose record', e, stackTrace);
      return (result: DoseResult.notSaved, change: null);
    } finally {
      _dosesInFlight.remove(key);
    }
  }

  static DateTime? _doseTime(Map<String, dynamic> event, String field) =>
      DateTime.tryParse(event[field]?.toString() ?? '');

  Map<String, dynamic>? _doseEventById(String eventId) => medicationEvents
      .where((event) => event['id']?.toString() == eventId)
      .firstOrNull;

  /// The newest event of [scheduleId] for the local time [scheduledAt]. Two can
  /// exist after changes on two devices.
  Map<String, dynamic>? _doseEventAt(String scheduleId, DateTime scheduledAt) {
    Map<String, dynamic>? newest;
    for (final event in medicationEvents) {
      if (event['schedule_id']?.toString() != scheduleId) continue;
      final at = readDoseTimes(event)?.scheduled;
      if (at == null || !at.isAtSameMomentAs(scheduledAt)) continue;
      if (isNewerVersion(
        newest?['client_updated_at'],
        event['client_updated_at'],
      )) {
        continue;
      }
      newest = event;
    }
    return newest;
  }

  bool _hasDoseNear(String scheduleId, DateTime time, DoseMark mark) {
    final field = mark == DoseMark.taken ? 'taken_at' : 'scheduled_at';
    return medicationEvents.any((event) {
      if (event['schedule_id']?.toString() != scheduleId) return false;
      if (event['status'] != mark.status) return false;
      final at = _doseTime(event, field);
      return at != null && at.difference(time).abs() < doseRepeatWindow;
    });
  }

  /// Queues [event] for the account, then puts it in the list of records.
  /// Throws when the queue cannot be written, and changes nothing then.
  Future<DoseWrite> _writeDoseEvent(
    Map<String, dynamic> event, {
    required Map<String, dynamic>? before,
  }) async {
    final id = event['id'].toString();
    final version = _nextMutationTimestamp();
    await _offlineSyncEngine.enqueue(
      mutationId: _uuid.v4(),
      entityType: SyncEntityType.medicationEvent,
      entityId: id,
      operation: SyncMutationOperation.upsert,
      payload: event,
      clientUpdatedAt: version,
    );
    final saved = {...event, 'client_updated_at': version.toIso8601String()};
    // The records can be reloaded while the queue is written, so the position
    // is looked up only now.
    final index = medicationEvents.indexWhere(
      (item) => item['id']?.toString() == id,
    );
    if (index < 0) {
      medicationEvents.add(saved);
    } else {
      medicationEvents[index] = saved;
    }
    _invalidateAnalytics();
    await _persistLocalCache();
    // The queue on the device keeps the change safe, so the button does not
    // wait for the network.
    unawaited(syncPendingMutations());
    notifyListenersSafe();
    return (
      result: DoseResult.saved,
      change: DoseChange(eventId: id, before: before, version: version),
    );
  }

  /// The fields of a dose record that the account stores.
  static Map<String, dynamic> _doseFields(Map<String, dynamic> event) => {
    for (final field in const [
      'id',
      'schedule_id',
      'medication_name',
      'scheduled_at',
      'taken_at',
      'status',
    ])
      field: event[field],
    // A database without this column ignores it.
    scheduledLocalField: ?event[scheduledLocalField],
  };

  /// Records a dose that has no record yet.
  ///
  /// [slot] is its scheduled time. Without one, the dose is outside the
  /// schedule and becomes a record of its own. [takenAt] is [now] unless the
  /// person gave another time. An existing record is never changed: see
  /// [changeDose].
  Future<DoseWrite> recordDose(
    String scheduleId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? slot,
    DateTime? takenAt,
  }) => _guardDose('$scheduleId@$slot', () async {
    final index = scheduleIDs.indexOf(scheduleId);
    if (index < 0) return (result: DoseResult.gone, change: null);
    final time = takenAt ?? now;
    if (time.isAfter(now)) {
      return (result: DoseResult.futureTime, change: null);
    }
    if (slot == null && _hasDoseNear(scheduleId, time, mark)) {
      return (result: DoseResult.recordedNearby, change: null);
    }
    final scheduledAt = slot ?? unscheduledDoseTime(time);
    final cleared = _doseEventAt(scheduleId, scheduledAt);
    if (cleared != null && DoseMark.of(cleared['status']) != DoseMark.open) {
      return (result: DoseResult.alreadyRecorded, change: null);
    }
    return _writeDoseEvent({
      'id': cleared?['id'] ?? _uuid.v4(),
      'schedule_id': scheduleId,
      'medication_name': schedule[index][0],
      'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      scheduledLocalField: localDoseTime(scheduledAt),
      'taken_at': mark == DoseMark.taken
          ? time.toUtc().toIso8601String()
          : null,
      'status': mark.status,
    }, before: cleared == null ? null : _doseFields(cleared));
  });

  /// Changes the record [eventId], or clears it with [DoseMark.open].
  ///
  /// The scheduled time and the name stay as they were recorded, also when the
  /// medication has a different schedule by now.
  Future<DoseWrite> changeDose(
    String eventId, {
    required DoseMark mark,
    required DateTime now,
    DateTime? takenAt,
  }) => _guardDose(eventId, () async {
    final event = _doseEventById(eventId);
    final times = event == null ? null : readDoseTimes(event);
    if (event == null ||
        times == null ||
        DoseMark.of(event['status']) == DoseMark.open) {
      return (result: DoseResult.gone, change: null);
    }
    final time = takenAt ?? now;
    if (time.isAfter(now)) {
      return (result: DoseResult.futureTime, change: null);
    }
    final taken = mark == DoseMark.taken;
    final known = times.taken;
    if (event['status'] == mark.status &&
        (!taken || (known != null && known.isAtSameMomentAs(time)))) {
      return (result: DoseResult.alreadyRecorded, change: null);
    }
    var identity = times.scheduled;
    if (taken && !isScheduledTime(identity)) {
      identity = unscheduledDoseTime(time);
      // Two events at one moment count as one dose, so this record would hide
      // the other one.
      final other = _doseEventAt(event['schedule_id'].toString(), identity);
      if (other != null &&
          other['id'] != event['id'] &&
          DoseMark.of(other['status']) != DoseMark.open) {
        return (result: DoseResult.recordedNearby, change: null);
      }
    }
    final before = _doseFields(event);
    return _writeDoseEvent({
      ...before,
      // Both fields use the clock on which the person gives the time taken.
      if (taken) ...{
        'scheduled_at': identity.toUtc().toIso8601String(),
        scheduledLocalField: localDoseTime(identity),
      },
      'taken_at': taken ? time.toUtc().toIso8601String() : null,
      'status': mark.status,
    }, before: before);
  });

  /// Whether the record still is what [change] made it.
  bool isLatestDoseChange(DoseChange change) {
    final event = _doseEventById(change.eventId);
    final version = event == null
        ? null
        : _doseTime(event, 'client_updated_at');
    return version != null && version.isAtSameMomentAs(change.version);
  }

  /// Puts a record back to what it was before [change]. A record that the
  /// change created is cleared. A newer change to the record is kept.
  Future<DoseWrite> undoDose(DoseChange change) =>
      _guardDose(change.eventId, () async {
        final event = _doseEventById(change.eventId);
        if (event == null) return (result: DoseResult.gone, change: null);
        if (!isLatestDoseChange(change)) {
          return (result: DoseResult.changedSince, change: null);
        }
        final current = _doseFields(event);
        return _writeDoseEvent(
          change.before ??
              {...current, 'taken_at': null, 'status': DoseMark.open.status},
          before: current,
        );
      });

  /// Delete entire account and all associated data
  /// True when the last account deletion removed data rows but could not
  /// remove the auth sign-in identity (edge function not deployed). The UI
  /// reads this to tell the user the truth about what was deleted.
  bool accountDeletionWasPartial = false;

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

  /// A deletion of the account [uid] that was asked for and whose end is not
  /// complete on this device. It is stored before the request, because the
  /// answer can get lost and the app can stop at any moment. While it is here,
  /// nothing is sent to the account, and its rows replace nothing.
  ({String uid, bool keepsRecords, bool isConfirmed})? _accountDeletion;

  static const String _accountDeletionKey = 'parkiwell_account_deletion_v1';

  /// True while the request runs. Until its answer, the account can still
  /// exist without that meaning anything.
  bool _isDeletingAccount = false;

  /// True when nobody knows yet whether the account was deleted.
  bool get isAccountDeletionUnconfirmed =>
      _accountDeletion?.isConfirmed == false && !_isDeletingAccount;

  /// True when a deletion without an answer turned out to have failed.
  bool accountDeletionFailed = false;

  Future<void> _setAccountDeletion(
    ({String uid, bool keepsRecords, bool isConfirmed})? deletion,
  ) async {
    final prefs = await _prefs;
    final isStored = deletion == null
        ? await prefs.remove(_accountDeletionKey)
        : await prefs.setStringList(_accountDeletionKey, <String>[
            deletion.uid,
            deletion.keepsRecords ? 'keep' : 'erase',
            deletion.isConfirmed ? 'gone' : 'asked',
          ]);
    if (!isStored && deletion != null) {
      throw StateError('The account deletion was not stored');
    }
    _accountDeletion = deletion;
  }

  /// Notes that the account is gone. When that cannot be stored, it still
  /// counts until the app stops, and the next launch asks the server again.
  Future<void> _confirmAccountDeletion(
    String uid, {
    required bool keepsRecords,
  }) async {
    final deletion = (uid: uid, keepsRecords: keepsRecords, isConfirmed: true);
    try {
      await _setAccountDeletion(deletion);
    } catch (error, stackTrace) {
      _accountDeletion = deletion;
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

  /// Finds out how a deletion without an answer ended, and finishes it on this
  /// device or forgets it.
  Future<void> _settleAccountDeletion({bool keepsSession = false}) =>
      _deletionSettling ??= _settleDeletion(
        keepsSession: keepsSession,
      ).whenComplete(() => _deletionSettling = null);

  Future<void>? _deletionSettling;

  Future<void> _settleDeletion({required bool keepsSession}) async {
    final deletion = _accountDeletion;
    if (deletion == null || _isDeletingAccount) return;
    if (!deletion.isConfirmed) {
      final isGone = await _isAccountGone(deletion.uid);
      if (isGone == null || !identical(_accountDeletion, deletion)) return;
      if (!isGone) {
        // Deleting row by row can stop halfway. The queue then brings back
        // what is missing in the account.
        await _queueUnqueuedRecords();
        await _setAccountDeletion(null);
        accountDeletionFailed = true;
        notifyListenersSafe();
        return;
      }
      await _confirmAccountDeletion(
        deletion.uid,
        keepsRecords: deletion.keepsRecords,
      );
    }
    await _finishAccountDeletion(keepsSession: keepsSession);
  }

  /// Does on this device what the person asked for, after the account is gone.
  /// A step that fails is repeated at the next launch.
  Future<void> _finishAccountDeletion({bool keepsSession = false}) =>
      _accountDeletion!.keepsRecords
      ? _continueAsGuest(keepsSession: keepsSession)
      : _eraseDevice(keepsSession: keepsSession);

  /// Deletes the account of [uid] with everything stored in it.
  ///
  /// Returns whether the account is gone. When it is not known,
  /// [isAccountDeletionUnconfirmed] is true afterwards.
  Future<bool> _deleteOnlineAccount(
    String uid, {
    required bool keepsRecords,
  }) async {
    accountDeletionFailed = false;
    await _setAccountDeletion((
      uid: uid,
      keepsRecords: keepsRecords,
      isConfirmed: false,
    ));
    // A load that runs now could read the account while it is deleted.
    _accountEpoch += 1;
    _ensuredUserRecordUid = null;
    _isDeletingAccount = true;
    try {
      var isGone = await _requestAccountDeletion(uid)
          ? true
          : await _isAccountGone(uid);
      if (isGone == null) return false;
      if (!isGone) {
        if (accountDeletionWasPartial) await _queueUnqueuedRecords();
        accountDeletionWasPartial = false;
        await _setAccountDeletion(null);
        return false;
      }
      await _confirmAccountDeletion(uid, keepsRecords: keepsRecords);
      return true;
    } finally {
      _isDeletingAccount = false;
    }
  }

  Future<bool> _requestAccountDeletion(String uid) async {
    accountDeletionWasPartial = false;
    // Prefer the delete_account edge function: it removes the auth
    // identity (email, OAuth linkage) as well as the data rows, which
    // the client cannot do with the publishable key alone.
    switch (await _cloud.deleteAccountViaFunction()) {
      case AccountDeletionResult.failed:
        _logger.error('Server-side account deletion failed');
        return false;
      case AccountDeletionResult.unavailable:
        // Function not deployed: fall back to row-level deletion. The
        // auth identity survives in this mode; surface that honestly
        // instead of claiming full deletion.
        _logger.warning(
          'delete_account function unavailable; deleting rows only',
        );
        accountDeletionWasPartial = true;
        if (!await _cloud.deleteUser(uid)) {
          _logger.error('Failed to delete user from cloud database');
          return false;
        }
      case AccountDeletionResult.partial:
        accountDeletionWasPartial = true;
      case AccountDeletionResult.deleted:
        accountDeletionWasPartial = false;
    }
    return true;
  }

  /// True when the last [stopOnlineStorage] deleted nothing because this
  /// device did not receive a complete copy of the records.
  bool accountCopyFailed = false;

  /// Withdraws the consent to store health data in an account.
  ///
  /// The account and everything in it are deleted. The records on this device
  /// stay, and the person continues as a guest. Returns false when nothing was
  /// deleted, and [accountCopyFailed] then tells whether the reason was that
  /// not every record could be copied to this device. It also returns false
  /// while [isAccountDeletionUnconfirmed] is true.
  Future<bool> stopOnlineStorage() async {
    accountCopyFailed = false;
    if (_accountDeletion case final deletion?) {
      try {
        if (!deletion.keepsRecords) {
          await _setAccountDeletion((
            uid: deletion.uid,
            keepsRecords: true,
            isConfirmed: deletion.isConfirmed,
          ));
        }
        await _settleAccountDeletion();
      } catch (error, stackTrace) {
        _logger.error('The deletion was not settled', error, stackTrace);
      }
      if (_accountDeletion case final open?) return open.isConfirmed;
      if (_userId != deletion.uid) return true;
    }
    if (!_cloud.hasFullAccount) return false;
    // The account can hold records from another device, so they are copied
    // here before the only other copy is deleted.
    final uid = await _resolveUserId();
    if (uid == null || !await loadUser() || !_accountCopyIsComplete) {
      accountCopyFailed = true;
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

  /// Turns this device into the one of a guest who has every record that is
  /// here. [keepsSession] is for someone who just signed in to a new account.
  Future<void> _continueAsGuest({bool keepsSession = false}) async {
    _endAccountUse();
    try {
      if (!keepsSession) {
        await _cloud.endSessionOnDevice();
        await SecureSessionStorage().removePersistedSession();
        await LegalAcceptance.shared.withdraw(LegalConsent.healthData);
      }
      await _forgetCommunityIdentity();
      communityPosts.clear();
      communityComments.clear();
      email = '[Email]';
      _lastSyncAt = null;
      _ensuredUserRecordUid = null;
      await setUID(_uuid.v4());
      await _setAccountMode(_guestMode);
      // An account created later receives the records through the queue.
      await _queueUnqueuedRecords();
      await _markSyncPending('Saved on this device');
      await _persistLocalCache();
      await _setAccountDeletion(null);
    } catch (e, stackTrace) {
      // The account is gone, so the person must not be told otherwise. The
      // next launch repeats these steps.
      _logger.error('Local cleanup after deletion failed', e, stackTrace);
    }
    notifyListenersSafe();
  }

  /// Removes what belongs to one member of the community. Anything left
  /// behind would leak their feed, likes, identity preference, and block list
  /// into the next sign-in on a shared device.
  Future<void> _forgetCommunityIdentity() async {
    _blockedUserIds = null;
    _blockedUsersSynced = false;
    _lastCommunitySupportMessage = null;
    _communityDrafts.clear();
    _unconfirmedIds.clear();
    final prefs = await _prefs;
    for (final key in [
      'community_alias',
      _communityCacheKey,
      _blockedUsersKey,
      _pendingBlockOpsKey,
      _postTimesKey,
      _useRealNameKey,
    ]) {
      await prefs.remove(key);
    }
  }

  /// The unfinished text for [key], or an empty string.
  String communityDraft(String key) => _communityDrafts[key] ?? '';

  /// Keeps unfinished text in the encrypted community cache of this device.
  /// An empty [text] removes it.
  Future<void> saveCommunityDraft(String key, String text) async {
    if (text.trim() == communityDraft(key).trim()) return;
    // Moves the draft to the end, so that the oldest one is dropped first.
    _communityDrafts.remove(key);
    if (text.trim().isNotEmpty) _communityDrafts[key] = text;
    while (_communityDrafts.length > 20) {
      _communityDrafts.remove(_communityDrafts.keys.first);
    }
    await _persistCommunityCache();
  }

  /// The ids of posts and comments that were sent without an answer.
  ///
  /// The server can have saved such a text. Sending it again under the same
  /// id then changes nothing there, instead of publishing it twice. The same
  /// words on another day are a new text.
  final Map<String, ({String id, DateTime sentAt})> _unconfirmedIds = {};

  /// The id for [text]. It is stored before the text is sent, so that it also
  /// survives a restart.
  Future<String> _idForSending(String text) async {
    final now = DateTime.now();
    _unconfirmedIds.removeWhere(
      (_, sent) => now.difference(sent.sentAt) > const Duration(days: 1),
    );
    final id = _unconfirmedIds
        .putIfAbsent(text, () => (id: _uuid.v4(), sentAt: now))
        .id;
    await _persistCommunityCache();
    return id;
  }

  Future<bool> deleteAccount() async {
    try {
      // A guest's records exist only on this device, so there is no server
      // copy to delete first.
      if (isGuest) {
        accountDeletionWasPartial = false;
        return await _eraseDevice();
      }
      // Without a session nothing can be asked of the server.
      final uid = _cloud.hasFullAccount ? await _resolveUserId() : null;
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

  /// Removes the results in memory too when the stored ones cannot be removed.
  Future<void> _clearMotionHistory() async {
    try {
      await MotionSessionHistory.shared.clear();
    } finally {
      _motionDeletedLocally.clear();
      await MotionSessionHistory.shared.load();
    }
  }

  /// Removes everything that this app keeps on the device, and returns whether
  /// all of it is gone. After the deletion of an account, the next launch
  /// repeats an erasure that was not complete.
  Future<bool> _eraseDevice({bool keepsSession = false}) async {
    final deletion = _accountDeletion;
    _endAccountUse();

    log.clear();
    logIDs.clear();
    schedule.clear();
    scheduleIDs.clear();
    medicationEvents.clear();
    communityPosts.clear();
    communityComments.clear();
    recoverySessions.clear();
    name = '[Name]';
    email = '[Email]';
    image = 'images/711128.png';
    postNum = 0;
    exerNum = 0;
    weeklySpeechExerciseGoal = 4;
    weeklyPhysicalExerciseGoal = 4;
    firstTime = true;
    age = 0;
    _userId = null;
    _accountMode = null;
    hasExplicitTheme = false;
    _accountDeletion = null;

    // Someone who just signed in to a new account agreed for that account.
    final consent = keepsSession ? LegalAcceptance.shared.toRecord() : null;
    final prefs = await SharedPreferences.getInstance();
    final isComplete = await _runAll([
      _offlineSyncEngine.clear,
      () async {
        if (!await prefs.clear()) {
          throw StateError('The stored settings were not removed');
        }
      },
      CareFocusStore.shared.clear,
      LegalAcceptance.shared.clear,
      if (consent != null) () => LegalAcceptance.shared.merge(consent),
      CustomSymptomStore.shared.clear,
      // prefs.clear() removed the stored motion history, but the shared
      // in-memory instance still holds the decoded entries.
      _clearMotionHistory,
      MotionCoachPreferences.shared.load,
      // Rotate away the encryption key so any surviving ciphertext copies
      // are permanently unreadable, and drop the keystore-held auth session
      // for the deleted identity.
      _cacheStore.destroyKey,
      if (!keepsSession) ...[
        _cloud.endSessionOnDevice,
        SecureSessionStorage().removePersistedSession,
      ],
      _forgetCommunityIdentity,
      MedicationReminderService().forget,
      _deleteStoredAvatarFiles,
    ]);
    if (!isComplete && deletion != null) {
      await _runAll([() => _setAccountDeletion(deletion)]);
    }
    _lastSyncAt = null;
    _lastSyncStatus = 'Not synced yet';
    _hasHydratedLocalCache = false;
    _invalidateAnalytics();

    notifyListenersSafe();
    return isComplete;
  }

  /// Keeps a load or a write that began before now from storing records of
  /// the person who used this device.
  void _endAccountUse() {
    _accountEpoch += 1;
    _persistGeneration += 1;
    historyMayBeTruncated = false;
  }

  /// Sign out current user while preserving app preferences like theme.
  Future<bool> signOut() async {
    try {
      final cloudSignedOut = await _cloud.signOut();
      _endAccountUse();

      log.clear();
      logIDs.clear();
      schedule.clear();
      scheduleIDs.clear();
      medicationEvents.clear();
      communityPosts.clear();
      communityComments.clear();
      recoverySessions.clear();
      name = '[Name]';
      email = '[Email]';
      image = 'images/711128.png';
      postNum = 0;
      exerNum = 0;
      weeklySpeechExerciseGoal = 4;
      weeklyPhysicalExerciseGoal = 4;
      firstTime = true;
      age = 0;
      page = 0;
      _lastCommunityError = null;
      _userId = null;
      _accountDeletion = null;
      accountDeletionFailed = false;

      final prefs = await SharedPreferences.getInstance();
      await _runAll([
        _offlineSyncEngine.clear,
        () => _setAccountMode(null),
        CareFocusStore.shared.clear,
        LegalAcceptance.shared.clear,
        CustomSymptomStore.shared.clear,
        // The next person on this device makes the two choices about results
        // for themselves. LegalAcceptance.clear() removed the consents.
        for (final key in const <String>[
          'userID',
          _localCacheKey,
          _unopenedCachesKey,
          _unopenedJournalsKey,
          _accountDeletionKey,
          _syncStatusKey,
          _syncTimestampKey,
          _legacyMotionBulkDeletePendingKey,
          MotionCoachPreferences.syncResultsKey,
          MotionCoachPreferences.aiSummaryKey,
        ])
          () => prefs.remove(key),
        _forgetCommunityIdentity,
        // Health traces beyond the cache: pending reminders would name the
        // signed-out user's medications to the next device user, and the
        // avatar file is outside prefs entirely. Motion coach scores are
        // motor-progression health data under their own storage key, so they
        // must not survive into the next sign-in either.
        _clearMotionHistory,
        MotionCoachPreferences.shared.load,
        MedicationReminderService().forget,
        _deleteStoredAvatarFiles,
      ]);
      _lastSyncAt = null;
      _lastSyncStatus = 'Not synced yet';
      _hasHydratedLocalCache = false;
      _invalidateAnalytics();

      notifyListenersSafe();
      return cloudSignedOut;
    } catch (e, stackTrace) {
      _logger.error('Error signing out', e, stackTrace);
      return false;
    }
  }

  // ==================== Community Operations ====================

  static const String _useRealNameKey = 'community_use_real_name';

  /// Posting in a disease-specific community discloses a diagnosis, so the
  /// display name is a persistent alias unless the user opts in to their
  /// real name.
  Future<String> communityDisplayName() async {
    final prefs = await _prefs;
    final useRealName = prefs.getBool(_useRealNameKey) ?? false;
    if (useRealName && name.trim().isNotEmpty && name != '[Name]') {
      return name.trim();
    }

    final existingAlias = prefs.getString('community_alias');
    if (existingAlias != null && existingAlias.trim().isNotEmpty) {
      return existingAlias;
    }

    // Secure RNG and a 900k space keep aliases practically collision-free,
    // so two members are unlikely to appear under the same name.
    final alias = 'Member-${Random.secure().nextInt(900000) + 100000}';
    await prefs.setString('community_alias', alias);
    return alias;
  }

  Future<bool> getCommunityUseRealName() async {
    final prefs = await _prefs;
    return prefs.getBool(_useRealNameKey) ?? false;
  }

  Future<void> setCommunityUseRealName(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_useRealNameKey, value);
    notifyListenersSafe();
  }

  Future<List<Map<String, dynamic>>> loadCommunityPosts({
    int limit = 50,
  }) async {
    try {
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        await _markSyncPending('Cloud unavailable - showing local cache');
        return communityPosts;
      }

      final cloudPosts = await _cloud.getCommunityPosts(limit: limit);
      final normalizedPosts = await _withPostDetails(cloudPosts);
      final uid = await _resolveUserId();

      communityPosts
        ..clear()
        ..addAll(normalizedPosts);
      hasMoreCommunityPosts = cloudPosts.length >= limit;
      _recalculateOwnPostCount();
      if (uid != null) {
        // Exact server-side count: the feed-window-derived number both
        // undercounts and fluctuates as the window moves.
        final ownCount = await _cloud.getOwnPostCount(uid);
        if (ownCount != null) postNum = ownCount;
      }
      await _persistCommunityCache();
      notifyListenersSafe();
      return communityPosts;
    } catch (e, stackTrace) {
      // Still return the cache so the feed renders, but record the
      // failure: rendering stale data as fresh with no signal hides
      // being offline from the user.
      _lastCommunityError = "Couldn't refresh the feed. Showing saved posts.";
      _logger.error('Error loading community posts', e, stackTrace);
      return communityPosts;
    }
  }

  /// True when the last feed page came back full, meaning older posts
  /// likely exist beyond the loaded window.
  bool hasMoreCommunityPosts = false;

  /// Appends the next (older) page of the feed below the loaded window.
  /// Returns the number of posts added.
  Future<int> loadOlderCommunityPosts({int limit = 50}) async {
    try {
      if (!_cloud.isEnabled || communityPosts.isEmpty) return 0;
      final oldest = communityPosts
          .map(
            (post) => DateTime.tryParse(post['created_at']?.toString() ?? ''),
          )
          .whereType<DateTime>()
          .fold<DateTime?>(
            null,
            (min, value) => min == null || value.isBefore(min) ? value : min,
          );
      if (oldest == null) return 0;

      final page = await _cloud.getCommunityPosts(limit: limit, before: oldest);
      hasMoreCommunityPosts = page.length >= limit;
      if (page.isEmpty) {
        notifyListenersSafe();
        return 0;
      }

      final existingIds = communityPosts
          .map((post) => post['id']?.toString() ?? '')
          .toSet();
      var added = 0;
      for (final post in await _withPostDetails(page)) {
        final postId = post['id']?.toString() ?? '';
        if (postId.isEmpty || existingIds.contains(postId)) continue;
        communityPosts.add(post);
        added += 1;
      }
      notifyListenersSafe();
      return added;
    } catch (e, stackTrace) {
      _logger.error('Error loading older community posts', e, stackTrace);
      _lastCommunityError = "Couldn't load older posts.";
      return 0;
    }
  }

  /// Copies of [posts] with the number of comments and whether this member
  /// likes them.
  Future<List<Map<String, dynamic>>> _withPostDetails(
    List<Map<String, dynamic>> posts,
  ) async {
    final postIds = [
      for (final post in posts)
        if (post['id']?.toString() case final id? when id.isNotEmpty) id,
    ];
    if (postIds.isEmpty) return [];
    final uid = await _resolveUserId();
    final (liked, commentCounts) = await (
      uid == null
          ? Future.value(<String>{})
          : _cloud.getLikedPostIds(userId: uid, postIds: postIds),
      _cloud.getCommunityCommentCounts(postIds),
    ).wait;
    return [
      for (final post in posts)
        {
          ...post,
          'liked_by_me': liked.contains(post['id']?.toString()),
          'comment_count': commentCounts[post['id']?.toString()] ?? 0,
        },
    ];
  }

  /// One page of the posts on the server that pass the filters, or null when
  /// the server could not be asked. The saved feed does not change.
  Future<List<Map<String, dynamic>>?> findCommunityPosts({
    required int limit,
    String search = '',
    String? topic,
    bool onlyMine = false,
    bool oldestFirst = false,
    DateTime? after,
  }) async {
    if (!_cloud.isEnabled) return null;
    try {
      final uid = onlyMine ? await _resolveUserId() : null;
      if (onlyMine && uid == null) return null;
      return await _withPostDetails(
        await _cloud.getCommunityPosts(
          limit: limit,
          before: after,
          search: search,
          topic: topic,
          authorId: uid,
          oldestFirst: oldestFirst,
        ),
      );
    } catch (e, stackTrace) {
      _logger.error('Error searching community posts', e, stackTrace);
      return null;
    }
  }

  Future<bool> createCommunityPost({
    required String content,
    String? category,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      if (!await _ensureCloudUserRecord(uid)) {
        _lastCommunityError =
            "Couldn't confirm your account. Sign in again, and then retry.";
        return false;
      }

      if (!await _underPostRateLimit()) {
        _lastCommunityError =
            "You've reached the posting limit for now. Try again later.";
        return false;
      }

      final moderation = _moderation.moderateContent(
        content,
        allowLinks: false,
        userId: uid,
      );
      if (moderation.crisisDetected) {
        _lastCommunitySupportMessage = moderation.supportMessage;
      }
      if (!moderation.isApproved) {
        _lastCommunityError =
            moderation.rejectionReason ??
            'This post does not follow the community guidelines.';
        return false;
      }

      final safeContent = (moderation.sanitizedContent ?? content).trim();
      if (safeContent.isEmpty) {
        _lastCommunityError = 'Enter some text before you publish.';
        return false;
      }

      final sending = 'post:$safeContent';
      final postId = await _idForSending(sending);
      final displayName = await communityDisplayName();
      final createdAt = DateTime.now().toIso8601String();

      final publicName = await _cloud.saveCommunityPost(
        id: postId,
        userId: uid,
        userName: displayName,
        content: safeContent,
        category: category,
        profileImage: _cloudSafeProfileImage(image),
      );
      if (publicName == null) {
        _lastCommunityError =
            "Couldn't publish your post. Check your connection and try again.";
        return false;
      }
      _unconfirmedIds.remove(sending);
      await _recordPostForRateLimit();

      // A refresh after a first attempt can have brought the post already.
      communityPosts.removeWhere((post) => post['id'] == postId);
      communityPosts.insert(0, <String, dynamic>{
        'id': postId,
        'user_id': uid,
        'user_name': publicName,
        'profile_image': _cloudSafeProfileImage(image),
        'content': safeContent,
        'category': category,
        'likes': 0,
        'created_at': createdAt,
        'updated_at': createdAt,
      });
      _recalculateOwnPostCount();
      await _persistCommunityCache();
      await _markSyncPending('Community post synced');
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating community post', e, stackTrace);
      _lastCommunityError =
          CloudBackendService.communityRejectionMessage(e) ??
          "Couldn't publish your post. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> updateCommunityPost({
    required String postId,
    required String content,
    String? category,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      final moderation = _moderation.moderateContent(
        content,
        allowLinks: false,
        userId: uid,
      );
      if (moderation.crisisDetected) {
        _lastCommunitySupportMessage = moderation.supportMessage;
      }
      if (!moderation.isApproved) {
        _lastCommunityError =
            moderation.rejectionReason ??
            'This post does not follow the community guidelines.';
        return false;
      }

      final safeContent = (moderation.sanitizedContent ?? content).trim();
      if (safeContent.isEmpty) {
        _lastCommunityError = 'Enter some text before you publish.';
        return false;
      }

      final updated = await _cloud.updateCommunityPost(
        postId: postId,
        content: safeContent,
        category: category,
      );
      if (!updated) {
        _lastCommunityError =
            "Couldn't save your changes. Check your connection and try again.";
        return false;
      }

      final index = communityPosts.indexWhere((post) => post['id'] == postId);
      if (index != -1) {
        communityPosts[index]['content'] = safeContent;
        communityPosts[index]['category'] = category;
        communityPosts[index]['updated_at'] = DateTime.now().toIso8601String();
      }

      await _persistCommunityCache();
      await _markSyncPending('Community post update synced');
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating community post', e, stackTrace);
      _lastCommunityError =
          "Couldn't save your changes. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> deleteCommunityPost(String postId) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final deleted = await _cloud.deleteCommunityPost(postId);
      if (!deleted) {
        _lastCommunityError =
            "Couldn't delete your post. Check your connection and try again.";
        return false;
      }

      communityPosts.removeWhere((post) => post['id'] == postId);
      communityComments.remove(postId);
      _recalculateOwnPostCount();
      await _persistCommunityCache();
      await _markSyncPending('Community post deletion synced');
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting community post', e, stackTrace);
      _lastCommunityError =
          "Couldn't delete your post. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> likeCommunityPost(String postId) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      if (!await _ensureCloudUserRecord(uid)) {
        _lastCommunityError =
            "Couldn't confirm your account. Sign in again, and then retry.";
        return false;
      }

      final likeResult = await _cloud.likeCommunityPost(
        postId: postId,
        userId: uid,
      );
      if (likeResult == null) {
        _lastCommunityError =
            "Couldn't update your like. Check your connection and try again.";
        return false;
      }
      // likeResult false means the like already existed; treat as success
      // so a tremor-induced double tap is never punished with an error.

      final idx = communityPosts.indexWhere((p) => p['id'] == postId);
      if (idx != -1) {
        final likes = (communityPosts[idx]['likes'] as num?)?.toInt() ?? 0;
        if (likeResult) communityPosts[idx]['likes'] = likes + 1;
        communityPosts[idx]['liked_by_me'] = true;
      }
      await _persistCommunityCache();
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error liking post', e, stackTrace);
      _lastCommunityError =
          "Couldn't update your like. Check your connection and try again.";
      return false;
    }
  }

  static const String _postTimesKey = 'community_post_times_v1';

  /// Local posting rate limit backing [ContentModerationService.maxPostsPerHour].
  /// The server enforces the same 10/hour cap from an append-only audit
  /// (enforce_community_content); this keeps a well-behaved client from
  /// ever hitting the server error path.
  Future<List<DateTime>> _recentPostTimes() async {
    final prefs = await _prefs;
    final now = DateTime.now();
    return (prefs.getStringList(_postTimesKey) ?? const <String>[])
        .map(DateTime.tryParse)
        .whereType<DateTime>()
        .where((t) => now.difference(t) < const Duration(hours: 1))
        .toList();
  }

  Future<bool> _underPostRateLimit() async {
    final recent = await _recentPostTimes();
    return recent.length < ContentModerationService.maxPostsPerHour;
  }

  /// Recorded only after a post actually saves, so failed or moderated
  /// attempts never consume the hourly quota.
  Future<void> _recordPostForRateLimit() async {
    final prefs = await _prefs;
    final recent = await _recentPostTimes()
      ..add(DateTime.now());
    await prefs.setStringList(
      _postTimesKey,
      recent.map((t) => t.toIso8601String()).toList(),
    );
  }

  static const String _blockedUsersKey = 'community_blocked_users_v1';
  Set<String>? _blockedUserIds;

  bool _blockedUsersSynced = false;

  static const String _pendingBlockOpsKey = 'community_pending_block_ops_v1';

  /// The member of an entry such as "block|id".
  static String _memberOfBlockOp(String op) =>
      op.substring(op.indexOf('|') + 1);

  /// The members whose block or unblock the server has not confirmed yet.
  Set<String> _pendingBlockMembers(SharedPreferences prefs) => {
    for (final op in prefs.getStringList(_pendingBlockOpsKey) ?? const [])
      _memberOfBlockOp(op),
  };

  Future<void>? _blockFlush;

  /// Sends the unconfirmed blocks and unblocks, one at a time.
  Future<void> _flushPendingBlockOps() =>
      _blockFlush ??= _sendPendingBlockOps();

  /// A member is sent the way they are listed on this device, which is what
  /// the person chose last. An older entry can therefore not undo it.
  Future<void> _sendPendingBlockOps() async {
    final prefs = await _prefs;
    final failed = <String>{};
    bool isBlocked(String member) => _blockedUserIds?.contains(member) ?? false;
    try {
      while (true) {
        final member = _pendingBlockMembers(
          prefs,
        ).difference(failed).firstOrNull;
        final uid = member == null ? null : await _resolveUserId();
        if (member == null || uid == null) return;
        final blocked = isBlocked(member);
        final ok = await _cloud.setUserBlock(
          blockerId: uid,
          blockedId: member,
          blocked: blocked,
        );
        // The person changed their mind while this was sent.
        if (blocked != isBlocked(member)) continue;
        if (ok) {
          await _setPendingBlockOp(prefs, member, null);
        } else {
          failed.add(member);
        }
      }
    } finally {
      _blockFlush = null;
    }
  }

  /// Replaces every entry of [member] with [op], or removes them.
  Future<void> _setPendingBlockOp(
    SharedPreferences prefs,
    String member,
    String? op,
  ) => prefs.setStringList(_pendingBlockOpsKey, [
    for (final other in prefs.getStringList(_pendingBlockOpsKey) ?? const [])
      if (_memberOfBlockOp(other) != member) other,
    ?op,
  ]);

  /// The entry is stored before it is sent, so it survives a failure and the
  /// end of the app.
  Future<void> _writeBlockOp(String userId, {required bool blocked}) async {
    await _setPendingBlockOp(
      await _prefs,
      userId,
      '${blocked ? 'block' : 'unblock'}|$userId',
    );
    await _flushPendingBlockOps();
  }

  Future<Set<String>> blockedUserIds() async {
    final prefs = await _prefs;
    _blockedUserIds ??=
        (prefs.getStringList(_blockedUsersKey) ?? const <String>[]).toSet();
    // The server list is authoritative once per session: replacing (not
    // unioning) means an unblock made on another device actually takes
    // effect here. A member whose change is unconfirmed, or changed during
    // the fetch, stays as the person chose. On fetch failure the local set is
    // kept untouched.
    if (!_blockedUsersSynced && _cloud.isEnabled) {
      final uid = await _resolveUserId();
      if (uid != null) {
        final epoch = _accountEpoch;
        await _flushPendingBlockOps();
        final before = {...?_blockedUserIds};
        final unconfirmed = _pendingBlockMembers(prefs);
        final remote = await _cloud.getBlockedUserIds(uid);
        final local = _blockedUserIds;
        if (remote != null && local != null && epoch == _accountEpoch) {
          final own = {
            ...unconfirmed,
            ..._pendingBlockMembers(prefs),
            ...before.difference(local),
            ...local.difference(before),
          };
          _blockedUsersSynced = true;
          _blockedUserIds = {
            ...remote.difference(own),
            ...local.intersection(own),
          };
          await prefs.setStringList(
            _blockedUsersKey,
            _blockedUserIds!.toList(),
          );
        }
      }
    }
    return _blockedUserIds ?? {};
  }

  /// Blocks hide the member locally and are stored server-side so they
  /// follow the account across devices.
  Future<void> blockCommunityUser(String userId) async {
    final blocked = await blockedUserIds();
    if (userId.trim().isEmpty || !blocked.add(userId)) return;
    final prefs = await _prefs;
    await prefs.setStringList(_blockedUsersKey, blocked.toList());
    unawaited(_writeBlockOp(userId, blocked: true));
    notifyListenersSafe();
  }

  Future<void> unblockCommunityUser(String userId) async {
    final blocked = await blockedUserIds();
    if (!blocked.remove(userId)) return;
    final prefs = await _prefs;
    await prefs.setStringList(_blockedUsersKey, blocked.toList());
    unawaited(_writeBlockOp(userId, blocked: false));
    notifyListenersSafe();
  }

  Future<bool> reportCommunityPost(String postId, {String? reason}) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }
      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }
      final reported = await _cloud.reportCommunityPost(
        postId: postId,
        reason: reason,
      );
      if (!reported) {
        _lastCommunityError =
            "Couldn't send your report. Check your connection and try again.";
      }
      return reported;
    } catch (e, stackTrace) {
      _logger.error('Error reporting post', e, stackTrace);
      _lastCommunityError =
          "Couldn't send your report. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> reportCommunityComment(
    String commentId, {
    String? reason,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }
      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }
      final reported = await _cloud.reportCommunityComment(
        commentId: commentId,
        reason: reason,
      );
      if (!reported) {
        _lastCommunityError =
            "Couldn't send your report. Check your connection and try again.";
      }
      return reported;
    } catch (e, stackTrace) {
      _logger.error('Error reporting comment', e, stackTrace);
      _lastCommunityError =
          "Couldn't send your report. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> unlikeCommunityPost(String postId) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      final result = await _cloud.unlikeCommunityPost(
        postId: postId,
        userId: uid,
      );
      if (result == null) {
        _lastCommunityError =
            "Couldn't update your like. Check your connection and try again.";
        return false;
      }

      final idx = communityPosts.indexWhere((p) => p['id'] == postId);
      if (idx != -1) {
        final likes = (communityPosts[idx]['likes'] as num?)?.toInt() ?? 0;
        if (result && likes > 0) communityPosts[idx]['likes'] = likes - 1;
        communityPosts[idx]['liked_by_me'] = false;
      }
      await _persistCommunityCache();
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error unliking post', e, stackTrace);
      _lastCommunityError =
          "Couldn't update your like. Check your connection and try again.";
      return false;
    }
  }

  /// Brings the answers on this device and in the account together. The
  /// latest one counts, so a consent withdrawn on another device ends here
  /// too. A failure changes nothing, and the next launch tries again.
  void saveConsentRecord() => unawaited(_syncConsentRecord());

  Future<void> _syncConsentRecord() async {
    if (_isOtherAccount) return;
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

  Future<bool> deleteCommunityComment({
    required String postId,
    required String commentId,
  }) async {
    const failure =
        "Couldn't delete your comment. Check your connection and try again.";
    try {
      _lastCommunityError = null;
      if (!await _cloud.deleteCommunityComment(commentId)) {
        _lastCommunityError = failure;
        return false;
      }
      communityComments[postId]?.removeWhere((c) => c['id'] == commentId);
      final index = communityPosts.indexWhere((post) => post['id'] == postId);
      if (index != -1) {
        final count =
            (communityPosts[index]['comment_count'] as num?)?.toInt() ?? 0;
        communityPosts[index]['comment_count'] = max(count - 1, 0);
      }
      await _persistCommunityCache();
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting comment', e, stackTrace);
      _lastCommunityError = failure;
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> loadCommunityComments(
    String postId,
  ) async {
    try {
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return communityComments[postId] ?? <Map<String, dynamic>>[];
      }

      final cloudComments = await _cloud.getCommunityComments(postId);
      communityComments[postId] = cloudComments;
      await _persistCommunityCache();
      notifyListenersSafe();
      return cloudComments;
    } catch (e, stackTrace) {
      _logger.error('Error loading comments', e, stackTrace);
      _lastCommunityError = "Couldn't load comments.";
      return communityComments[postId] ?? <Map<String, dynamic>>[];
    }
  }

  Future<bool> createCommunityComment({
    required String postId,
    required String content,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      if (!await _ensureCloudUserRecord(uid)) {
        _lastCommunityError =
            "Couldn't confirm your account. Sign in again, and then retry.";
        return false;
      }

      final moderation = _moderation.moderateContent(
        content,
        allowLinks: false,
        userId: uid,
      );
      if (moderation.crisisDetected) {
        _lastCommunitySupportMessage = moderation.supportMessage;
      }
      if (!moderation.isApproved) {
        _lastCommunityError =
            moderation.rejectionReason ??
            'This comment does not follow the community guidelines.';
        return false;
      }

      final safeContent = (moderation.sanitizedContent ?? content).trim();
      if (safeContent.isEmpty) {
        _lastCommunityError = 'Enter a comment before you post it.';
        return false;
      }

      final sending = 'comment:$postId:$safeContent';
      final commentId = await _idForSending(sending);
      final displayName = await communityDisplayName();
      final createdAt = DateTime.now().toIso8601String();

      final publicName = await _cloud.saveCommunityComment(
        id: commentId,
        postId: postId,
        userId: uid,
        userName: displayName,
        content: safeContent,
        profileImage: _cloudSafeProfileImage(image),
      );
      if (publicName == null) {
        _lastCommunityError =
            "Couldn't post your comment. Check your connection and try again.";
        return false;
      }

      _unconfirmedIds.remove(sending);

      final cache = communityComments.putIfAbsent(
        postId,
        () => <Map<String, dynamic>>[],
      )..removeWhere((comment) => comment['id'] == commentId);
      cache.add(<String, dynamic>{
        'id': commentId,
        'post_id': postId,
        'user_id': uid,
        'user_name': publicName,
        'profile_image': _cloudSafeProfileImage(image),
        'content': safeContent,
        'created_at': createdAt,
      });

      final postIdx = communityPosts.indexWhere((post) => post['id'] == postId);
      if (postIdx != -1) {
        final current =
            (communityPosts[postIdx]['comment_count'] as num?)?.toInt() ?? 0;
        communityPosts[postIdx]['comment_count'] = current + 1;
      }

      await _persistCommunityCache();
      await _markSyncPending('Community comment synced');
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating comment', e, stackTrace);
      _lastCommunityError =
          CloudBackendService.communityRejectionMessage(e) ??
          "Couldn't post your comment. Check your connection and try again.";
      return false;
    }
  }

  // Legacy method for compatibility

  /// Get in-memory cache statistics for debugging

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    _reminderLifecycle?.dispose();
    super.dispose();
  }
}
