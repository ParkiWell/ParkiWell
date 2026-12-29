import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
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
    _offlineSyncEngine = OfflineSyncEngine(
      EncryptedMutationJournalStore(
        SharedPreferencesMutationJournalStore(_prefs),
        _cacheStore,
      ),
    );
  }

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
  String? _lastCommunityError;
  String? _lastCommunitySupportMessage;

  /// Initialize singleton services
  static const String _accountModeKey = 'parkiwell_account_mode_v1';
  static const String _guestMode = 'guest';
  static const String _memberMode = 'account';
  String? _accountMode;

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
    final savedDark = prefs.getBool('theme');
    if (savedDark != null) {
      hasExplicitTheme = true;
      colorMode = savedDark ? 1 : 0;
    }
    await CareFocusStore.shared.load();
    await LegalAcceptance.shared.load();
    await CustomSymptomStore.shared.load();
  }

  Future<void> initialize({bool isProduction = false}) async {
    if (_initialized) return;

    _logger.init(isProduction: isProduction);
    await _offlineSyncEngine.initialize();
    for (final mutation in _offlineSyncEngine.pendingMutations) {
      _observeMutationTimestamp(mutation.clientUpdatedAt);
    }
    await _loadLocalPreferences();
    await _readSyncMetadata();
    await _hydrateFromLocalCache();
    _applyPendingMutationsToLocalState();
    if (!_localReady.isCompleted) _localReady.complete();
    if (_offlineSyncEngine.pendingCount > 0) {
      await _persistLocalCache();
    }
    await _initializeConnectivityMonitoring();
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
    // Covers a record that could not be saved when the person answered.
    saveConsentRecord();
    if (hasProfile && isGuest) {
      await _markSyncPending('Saved on this device');
    } else if (_cloud.isEnabled) {
      await _replayPendingMutations();
      if (_offlineSyncEngine.pendingCount == 0) {
        await _markSyncSuccess('Cloud connected');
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
    final String? owner = _backupOwner;
    if (owner == null) return;
    final MotionCoachPreferences preferences = MotionCoachPreferences.shared;
    if (!preferences.isLoaded) await preferences.load();
    if (!preferences.syncResultsEnabled) return;
    final DateTime? deletionCutoff = _motionDeletionCutoff(await _prefs, owner);
    if (deletionCutoff != null && !record.completedAt.isAfter(deletionCutoff)) {
      return;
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
      return;
    }
    try {
      if (_backupOwner != owner || !preferences.syncResultsEnabled) {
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
  String? get _backupOwner =>
      _cloud.hasFullAccount && LegalAcceptance.shared.allowsAccountStorage
      ? _cloud.cloudUserId
      : null;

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
    final String? owner = _backupOwner;
    if (owner == null) {
      await store.clear();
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
      if (_backupOwner != owner) return;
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

  /// Delete one synced motion session locally and from the account.
  Future<bool> deleteMotionSession(String id) async {
    final String? owner = _backupOwner;
    final bool removed = await MotionSessionHistory.shared.removeById(id);
    _motionDeletedLocally.add(id);
    if (owner == null || _backupOwner != owner) return removed;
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

  /// Fold cloud motion session rows into local history (restore path).
  final Set<String> _motionDeletedLocally = <String>{};

  Future<void> _mergeCloudMotionSessions(
    List<Map<String, dynamic>> rows, {
    required String owner,
  }) async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (_backupOwner != owner) return;
    try {
      if (!history.isLoaded) await history.load();
    } on Object catch (error, stackTrace) {
      _logger.warning('Motion history could not be loaded', error, stackTrace);
      return;
    }
    final ({DateTime? cutoff, Set<String> deletedIds}) remote;
    try {
      remote = await _cloud.getMotionSessionDeletions(
        history.entries.map((entry) => entry.id).toList(),
      );
    } on Object catch (error, stackTrace) {
      _logger.warning(
        'Motion deletion state could not be loaded',
        error,
        stackTrace,
      );
      return;
    }
    final prefs = await _prefs;
    if (_backupOwner != owner) return;
    DateTime? cutoff = _motionDeletionCutoff(prefs, owner);
    final DateTime? remoteCutoff = remote.cutoff;
    if (remoteCutoff != null &&
        (cutoff == null || remoteCutoff.isAfter(cutoff))) {
      cutoff = remoteCutoff;
    }
    final Set<String> deletedIds = <String>{
      ..._motionDeletedLocally,
      ...remote.deletedIds,
      for (final mutation in _offlineSyncEngine.pendingMutations)
        if (mutation.entityType == SyncEntityType.motionSession &&
            mutation.operation == SyncMutationOperation.delete)
          mutation.entityId,
      for (final mutation in _offlineSyncEngine.deadLetteredMutations)
        if (mutation.entityType == SyncEntityType.motionSession &&
            mutation.operation == SyncMutationOperation.delete)
          mutation.entityId,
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
    if (records.length > MotionSessionHistory.maximumEntries) {
      // The account holds more than this device keeps; say so instead of
      // letting the older sessions vanish silently.
      historyMayBeTruncated = true;
    }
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

    final index = recoverySessions.indexWhere(
      (session) => session['id']?.toString() == trimmedId,
    );
    if (index == -1) return false;

    await _queueHealthMutation(
      entityType: SyncEntityType.recoverySession,
      entityId: trimmedId,
      operation: SyncMutationOperation.delete,
    );
    recoverySessions.removeAt(index);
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
    };
  }

  Future<void> _persistCommunityCache() async {
    try {
      final prefs = await _prefs;
      final sealed = await _cacheStore.seal(
        jsonEncode(_buildCommunityCacheSnapshot()),
      );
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

    _recalculateOwnPostCount();
  }

  /// Slots dropped from the last reminder sync because the plan exceeded
  /// the platform pending-notification cap. Non-zero means the user's
  /// furthest-out doses have no reminder and the UI should say so.
  int droppedReminderSlots = 0;

  Future<void> _syncMedicationReminders() async {
    final dropped = await MedicationReminderService().syncFromSchedule(
      schedule,
    );
    if (dropped != droppedReminderSlots) {
      droppedReminderSlots = dropped;
      notifyListenersSafe();
    }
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
      if (opened == null) return;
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

  Future<void> _writeLocalCacheSnapshot() async {
    // The persist tail abandons a wedged predecessor after a timeout but
    // cannot cancel it; the generation stamp keeps that late writer from
    // clobbering a newer snapshot when it finally completes.
    final generation = ++_persistGeneration;
    try {
      final prefs = await _prefs;
      final snapshot = _buildLocalCacheSnapshot();
      final sealed = await _cacheStore.seal(jsonEncode(snapshot));
      if (generation != _persistGeneration) return;
      await prefs.setString(_localCacheKey, sealed);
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
    if (_offlineSyncEngine.pendingCount == 0) {
      await _markSyncSuccess('All changes synced');
    }
    notifyListenersSafe();
  }

  /// True when the last cloud load returned exactly the fetch cap for any
  /// entity, meaning older history exists server-side that is not shown
  /// on this device.
  bool historyMayBeTruncated = false;
  int get healthDataVersion => _healthDataVersion;

  LongitudinalAnalyticsResult get longitudinalInsights {
    return _analyticsCache ??= _longitudinalAnalytics.analyze(
      symptoms: _symptomObservations(),
      medicationEvents: _medicationAdherenceEvents(),
      therapySessions: _therapyObservations(),
      weeklyTherapyGoal: weeklySpeechExerciseGoal + weeklyPhysicalExerciseGoal,
      expectedDosesByWeekday: _expectedDosesByWeekday(),
    );
  }

  /// Expected doses per weekday from the medication schedule, so adherence
  /// compares taken doses to the plan instead of to itself.
  Map<int, int> _expectedDosesByWeekday() {
    const dayNumbers = <String, int>{
      'Monday': DateTime.monday,
      'Tuesday': DateTime.tuesday,
      'Wednesday': DateTime.wednesday,
      'Thursday': DateTime.thursday,
      'Friday': DateTime.friday,
      'Saturday': DateTime.saturday,
      'Sunday': DateTime.sunday,
    };
    return <int, int>{
      for (final entry in medsPerDay.entries)
        if (dayNumbers.containsKey(entry.key))
          dayNumbers[entry.key]!: entry.value.round(),
    };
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
      payload: payload,
      clientUpdatedAt: _nextMutationTimestamp(),
    );
  }

  Future<int> _replayPendingMutations() async {
    // Health records stay queued on the device until there is an account that
    // may receive them.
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

  void _applyPendingMutationsToLocalState() {
    for (final mutation in _offlineSyncEngine.pendingMutations) {
      switch (mutation.entityType) {
        case SyncEntityType.log:
          _applyPendingLogMutation(mutation);
        case SyncEntityType.schedule:
          _applyPendingScheduleMutation(mutation);
        case SyncEntityType.recoverySession:
          _applyPendingRecoveryMutation(mutation);
        case SyncEntityType.medicationEvent:
          _applyPendingMedicationMutation(mutation);
        case SyncEntityType.motionSession:
          // Local truth lives in MotionSessionHistory, which already holds
          // the record before its mutation is queued; nothing to re-apply.
          break;
      }
    }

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

  void _applyPendingLogMutation(SyncMutation mutation) {
    final index = logIDs.indexOf(mutation.entityId);
    if (mutation.operation == SyncMutationOperation.delete) {
      if (index >= 0) {
        log.removeAt(index);
        logIDs.removeAt(index);
      }
      return;
    }

    final entry = <String>[
      mutation.payload['time']?.toString() ?? '',
      mutation.payload['symptom']?.toString() ?? '',
      mutation.payload['severity']?.toString() ?? '',
    ];
    if (index >= 0) {
      log[index] = entry;
    } else {
      log.add(entry);
      logIDs.add(mutation.entityId);
    }
  }

  void _applyPendingScheduleMutation(SyncMutation mutation) {
    final index = scheduleIDs.indexOf(mutation.entityId);
    if (mutation.operation == SyncMutationOperation.delete) {
      if (index >= 0) {
        schedule.removeAt(index);
        scheduleIDs.removeAt(index);
      }
      return;
    }

    final mutationTimes = mutation.payload['times']?.toString() ?? '';
    final entry = <String>[
      mutation.payload['name']?.toString() ?? '',
      mutation.payload['details']?.toString() ?? '',
      mutation.payload['days']?.toString() ?? '',
      if (mutationTimes.isNotEmpty) mutationTimes,
    ];
    if (index >= 0) {
      schedule[index] = entry;
    } else {
      schedule.add(entry);
      scheduleIDs.add(mutation.entityId);
    }
  }

  void _applyPendingRecoveryMutation(SyncMutation mutation) {
    final index = recoverySessions.indexWhere(
      (session) => session['id']?.toString() == mutation.entityId,
    );
    if (mutation.operation == SyncMutationOperation.delete) {
      if (index >= 0) recoverySessions.removeAt(index);
      return;
    }

    final normalized = _normalizedRecoverySession(<String, dynamic>{
      ...mutation.payload,
      'id': mutation.entityId,
    });
    if (normalized == null) return;
    if (index >= 0) {
      recoverySessions[index] = normalized;
    } else {
      recoverySessions.add(normalized);
    }
  }

  void _applyPendingMedicationMutation(SyncMutation mutation) {
    final index = medicationEvents.indexWhere(
      (event) => event['id']?.toString() == mutation.entityId,
    );
    if (mutation.operation == SyncMutationOperation.delete) {
      if (index >= 0) medicationEvents.removeAt(index);
      return;
    }

    final event = <String, dynamic>{
      ...mutation.payload,
      'id': mutation.entityId,
      'client_updated_at': mutation.clientUpdatedAt.toIso8601String(),
    };
    if (index >= 0) {
      medicationEvents[index] = event;
    } else {
      medicationEvents.add(event);
    }
  }

  /// Local cap on adherence events. Every event is re-serialized and
  /// re-encrypted on each write, and analytics scan them per access. An
  /// account keeps the full history, so a member's device holds a rolling
  /// window. A guest has no other copy, so nothing is removed.
  static const int _maxLocalMedicationEvents = 2000;

  void _pruneLocalMedicationEvents() {
    if (isGuest || medicationEvents.length <= _maxLocalMedicationEvents) {
      return;
    }
    medicationEvents.sort((a, b) {
      final aTime = DateTime.tryParse(a['scheduled_at']?.toString() ?? '');
      final bTime = DateTime.tryParse(b['scheduled_at']?.toString() ?? '');
      if (aTime == null || bTime == null) return 0;
      return aTime.compareTo(bTime);
    });
    medicationEvents.removeRange(
      0,
      medicationEvents.length - _maxLocalMedicationEvents,
    );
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
    profileConfirmedAbsent = false;
    try {
      // A guest has no cloud profile to load.
      if (hasProfile && isGuest) {
        await _markSyncPending('Saved on this device');
        return true;
      }
      if (!_cloud.isEnabled) {
        _logger.warning('Cloud backend is not available for user loading.');
        await _markSyncPending('Cloud unavailable - showing local cache');
        return hasCachedData;
      }

      final uid = await _resolveUserId();
      if (uid == null) {
        _logger.debug('No cloud user ID found');
        return false;
      }

      final String? expectedOwner = _backupOwner;
      await _replayPendingMutations();
      if (_backupOwner != expectedOwner) return false;
      final snapshot = await _healthSyncCoordinator.loadParallel(
        user: () => _cloud.getUser(uid),
        logs: () => _cloud.getLogs(uid),
        schedules: () => _cloud.getSchedules(uid),
        recoverySessions: () => _cloud.getRecoverySessions(uid),
        medicationEvents: () => _cloud.getMedicationEvents(uid),
        motionSessions: () => _cloud.getMotionSessions(uid),
      );
      if (_backupOwner != expectedOwner) return false;
      // A result exactly at the fetch cap almost certainly means older
      // rows were cut off server-side; surface it instead of letting a
      // long-term patient's early history vanish without a trace.
      historyMayBeTruncated =
          snapshot.logs.length >= 5000 ||
          snapshot.recoverySessions.length >= 5000 ||
          snapshot.medicationEvents.length >= 5000 ||
          snapshot.motionSessions.length >= 500;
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
      await _mergeCloudMotionSessions(snapshot.motionSessions, owner: uid);

      log.clear();
      logIDs.clear();
      for (final logEntry in snapshot.logs) {
        final parsedData = _decodeDataField(logEntry['data']);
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

      medicationEvents
        ..clear()
        ..addAll(
          snapshot.medicationEvents.map(
            (event) => Map<String, dynamic>.from(event),
          ),
        );

      _applyPendingMutationsToLocalState();
      calcMeds();
      _invalidateAnalytics();
      await _persistLocalCache();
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
    }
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

  Stream<CloudAuthProfile> get cloudVerifiedSignIns => _cloud.verifiedSignIns;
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

  Future<String> exportBackupJson() async {
    final MotionSessionHistory history = MotionSessionHistory.shared;
    if (!history.isLoaded) await history.load();
    final payload = <String, dynamic>{
      'backup_version': 1,
      'exported_at': DateTime.now().toIso8601String(),
      'sync': <String, dynamic>{
        'last_sync_at': _lastSyncAt?.toIso8601String(),
        'last_sync_status': _lastSyncStatus,
      },
      'snapshot': _buildLocalCacheSnapshot(),
      'custom_symptoms': CustomSymptomStore.shared.names,
      // Kept beside (not inside) the snapshot: the snapshot format belongs
      // to the shared health cache, while motion history has its own store.
      'motion_sessions': <Object?>[
        for (final MotionSessionRecord entry in history.entries) entry.toJson(),
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<bool> importBackupJson(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return false;
      final snapshot = decoded['snapshot'];
      if (snapshot is! Map<String, dynamic>) return false;

      _applyLocalCacheSnapshot(snapshot);
      _hasHydratedLocalCache = true;
      if (decoded['custom_symptoms'] case final List<Object?> names) {
        await CustomSymptomStore.shared.restore(names);
      }
      final Object? motionSessions = decoded['motion_sessions'];
      if (motionSessions is List) {
        final List<MotionSessionRecord> records = <MotionSessionRecord>[];
        for (final Object? value in motionSessions) {
          try {
            records.add(
              MotionSessionRecord.fromJson(
                Map<String, Object?>.from(value! as Map),
              ),
            );
          } catch (_) {
            // One unreadable backup entry must not abort the import.
          }
        }
        final MotionSessionHistory history = MotionSessionHistory.shared;
        if (!history.isLoaded) await history.load();
        final Set<String> known = <String>{
          for (final MotionSessionRecord entry in history.entries) entry.id,
        };
        await history.mergeFromCloud(records);
        // Only newly imported records are re-uploaded. Re-upserting ones
        // the account already holds would overwrite their sync timestamps
        // for no benefit (their evidence documents are preserved
        // server-side regardless).
        for (final MotionSessionRecord record in records) {
          if (known.contains(record.id)) continue;
          await queueMotionSessionSync(
            record: record,
            evaluation: const <String, Object?>{},
          );
        }
      }
      // Restored entities must enter the mutation journal, or the next
      // successful cloud load would clear local state, repopulate it from
      // the server, and silently destroy everything just restored.
      await _enqueueRestoredSnapshotMutations();
      await _persistLocalCache();
      await _markSyncPending('Backup restored locally');
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Backup import failed', e, stackTrace);
      return false;
    }
  }

  Future<void> _enqueueRestoredSnapshotMutations() async {
    for (var i = 0; i < log.length; i += 1) {
      if (log[i].length < 3) continue;
      if (i >= logIDs.length || logIDs[i].trim().isEmpty) {
        while (logIDs.length <= i) {
          logIDs.add('');
        }
        logIDs[i] = _uuid.v4();
      }
      await _queueHealthMutation(
        entityType: SyncEntityType.log,
        entityId: logIDs[i],
        operation: SyncMutationOperation.upsert,
        payload: <String, dynamic>{
          'time': log[i][0],
          'symptom': log[i][1],
          'severity': log[i][2],
        },
      );
    }
    for (var i = 0; i < schedule.length; i += 1) {
      if (schedule[i].length < 3) continue;
      if (i >= scheduleIDs.length || scheduleIDs[i].trim().isEmpty) {
        while (scheduleIDs.length <= i) {
          scheduleIDs.add('');
        }
        scheduleIDs[i] = _uuid.v4();
      }
      await _queueHealthMutation(
        entityType: SyncEntityType.schedule,
        entityId: scheduleIDs[i],
        operation: SyncMutationOperation.upsert,
        payload: <String, dynamic>{
          'name': schedule[i][0],
          'details': schedule[i][1],
          'days': schedule[i][2],
          'times': schedule[i].length > 3 ? schedule[i][3] : '',
        },
      );
    }
    for (final session in recoverySessions) {
      final id = session['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      await _queueHealthMutation(
        entityType: SyncEntityType.recoverySession,
        entityId: id,
        operation: SyncMutationOperation.upsert,
        payload: Map<String, dynamic>.from(session),
      );
    }
    for (final event in medicationEvents) {
      final id = event['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      await _queueHealthMutation(
        entityType: SyncEntityType.medicationEvent,
        entityId: id,
        operation: SyncMutationOperation.upsert,
        payload: Map<String, dynamic>.from(event),
      );
    }
  }

  Future<bool> createOrSyncAuthenticatedUser({
    required String displayName,
    String? userEmail,
    String? profileImage,
    bool preferExistingName = false,
  }) async {
    try {
      if (!_cloud.isEnabled) return false;

      final uid = await _resolveUserId();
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
      final prefs = await _prefs;
      await prefs.setString('userID', uid);

      final synced = await _cloud.upsertUser(
        overwrite: true,
        id: uid,
        name: normalizedName,
        age: age,
        profileImage: _cloudSafeProfileImage(normalizedImage),
        email: normalizedEmail,
      );
      if (!synced) return false;
      saveConsentRecord();

      name = normalizedName;
      email = normalizedEmail ?? '[Email]';
      image = normalizedImage;
      firstTime = false;
      await _setAccountMode(_memberMode);
      if (wasLocalProfile) await _queueGuestMotionSessions();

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
    for (final MotionSessionRecord record in history.entries) {
      await queueMotionSessionSync(
        record: record,
        evaluation: const <String, Object?>{},
      );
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
      if (uid == null) return false;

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

      final prefs = await _prefs;
      await prefs.setString('userID', uid);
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
      if (uid == null) return false;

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

      log.add(<String>[time, symptom, severity]);
      logIDs.add(logId);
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
      final index = logIDs.indexOf(logId);
      if (index < 0) return false;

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

      log[index] = <String>[time, symptom, severity];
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
      _logger.error('Error updating log', e, stackTrace);
      return false;
    }
  }

  /// Delete a log entry by its stable ID (see [updateLogEntryById]).
  Future<bool> deleteLogById(String logId) async {
    try {
      final index = logIDs.indexOf(logId);
      if (index < 0) return false;

      await _queueHealthMutation(
        entityType: SyncEntityType.log,
        entityId: logId,
        operation: SyncMutationOperation.delete,
      );

      log.removeAt(index);
      logIDs.removeAt(index);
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

      schedule.add(<String>[
        medName,
        details,
        days,
        if (doseTimes.isNotEmpty) doseTimes,
      ]);
      scheduleIDs.add(scheduleId);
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
      final index = scheduleIDs.indexOf(scheduleId);
      if (index < 0) return false;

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

      schedule[index] = <String>[
        medName,
        details,
        days,
        if (doseTimes.isNotEmpty) doseTimes,
      ];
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
      final index = scheduleIDs.indexOf(scheduleId);
      if (index < 0) return false;

      await _queueHealthMutation(
        entityType: SyncEntityType.schedule,
        entityId: scheduleId,
        operation: SyncMutationOperation.delete,
      );

      schedule.removeAt(index);
      scheduleIDs.removeAt(index);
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

  /// Nearest configured dose time for [scheduleId] on the day of
  /// [reference], or null when the schedule has no per-dose times. Binding
  /// events to real slots keeps adherence timing honest: recording
  /// scheduled_at = taken_at would score every dose as perfectly on time.
  DateTime? nearestDoseSlot(String scheduleId, DateTime reference) {
    final index = scheduleIDs.indexOf(scheduleId);
    if (index < 0 || schedule[index].length < 4) return null;
    final local = reference.toLocal();
    DateTime? best;
    var bestDistance = const Duration(days: 999);
    for (final raw in schedule[index][3].split(',')) {
      final parts = raw.trim().split(':');
      if (parts.length != 2) continue;
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour == null || minute == null) continue;
      // Check the adjacent days too: a 23:00 dose taken at 00:30 must
      // bind to yesterday's slot, not one 22.5 hours in the future.
      for (var dayOffset = -1; dayOffset <= 1; dayOffset += 1) {
        final slot = DateTime(
          local.year,
          local.month,
          local.day + dayOffset,
          hour,
          minute,
        );
        final distance = local.difference(slot).abs();
        if (distance < bestDistance) {
          bestDistance = distance;
          best = slot;
        }
      }
    }
    return best?.toUtc();
  }

  /// True when a dose is already recorded for this schedule at the same
  /// slot (or, for slotless medications, within a short window), so a
  /// tremor double-tap can never fabricate phantom doses. The slotless
  /// window is deliberately small: an as-needed medication legitimately
  /// gets several doses per day, and a day-wide window would silently
  /// drop the second one from the adherence record.
  static const Duration _slotlessDoseDedupeWindow = Duration(minutes: 10);

  bool hasRecordedDoseFor(String scheduleId, DateTime scheduledAt) {
    return _recordedDoseEventFor(scheduleId, scheduledAt) != null;
  }

  Map<String, dynamic>? _recordedDoseEventFor(
    String scheduleId,
    DateTime scheduledAt,
  ) {
    final slotUtc = scheduledAt.toUtc();
    final slotless = nearestDoseSlot(scheduleId, DateTime.now()) == null;
    for (final event in medicationEvents) {
      if (event['schedule_id']?.toString() != scheduleId) continue;
      // The server writes the same moment with a different offset suffix, so
      // the times are compared and not their text.
      final eventScheduled = DateTime.tryParse(
        event['scheduled_at']?.toString() ?? '',
      );
      if (eventScheduled == null) continue;
      if (eventScheduled.isAtSameMomentAs(slotUtc)) return event;
      if (!slotless) continue;
      if (eventScheduled.toUtc().difference(slotUtc).abs() <
          _slotlessDoseDedupeWindow) {
        return event;
      }
    }
    return null;
  }

  Future<bool> recordMedicationTakenById(
    String scheduleId, {
    DateTime? takenAt,
    DateTime? scheduledAt,
    String status = 'taken',
  }) async {
    try {
      final scheduleIndex = scheduleIDs.indexOf(scheduleId);
      if (scheduleIndex < 0) return false;
      final now = (takenAt ?? DateTime.now()).toUtc();
      final slot = scheduledAt ?? nearestDoseSlot(scheduleId, now) ?? now;
      final existing = _recordedDoseEventFor(scheduleId, slot);
      if (existing != null) {
        // A mis-tap must be correctable: marking a slot taken after it was
        // recorded as skipped (or vice versa) updates the same event
        // instead of refusing, so one tremor tap can never permanently
        // falsify the adherence record.
        if (existing['status'] == status) return false;
        existing['status'] = status;
        existing['taken_at'] = status == 'taken' ? now.toIso8601String() : null;
        await _queueHealthMutation(
          entityType: SyncEntityType.medicationEvent,
          entityId: existing['id'].toString(),
          operation: SyncMutationOperation.upsert,
          payload: Map<String, dynamic>.from(existing),
        );
        _invalidateAnalytics();
        await _persistLocalCache();
        unawaited(syncPendingMutations());
        notifyListenersSafe();
        return true;
      }
      final eventId = _uuid.v4();
      final event = <String, dynamic>{
        'id': eventId,
        'schedule_id': scheduleId,
        'medication_name': schedule[scheduleIndex][0],
        'scheduled_at': slot.toUtc().toIso8601String(),
        'taken_at': status == 'taken' ? now.toIso8601String() : null,
        'status': status,
      };

      await _queueHealthMutation(
        entityType: SyncEntityType.medicationEvent,
        entityId: eventId,
        operation: SyncMutationOperation.upsert,
        payload: event,
      );
      medicationEvents.add(event);
      _pruneLocalMedicationEvents();
      _invalidateAnalytics();
      await _persistLocalCache();
      // Local persistence is the durability guarantee (mutation journal);
      // the network replay must not hold the save button hostage on a
      // flaky connection.
      unawaited(syncPendingMutations());
      notifyListenersSafe();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error recording medication event', e, stackTrace);
      return false;
    }
  }

  int medicationDosesTakenForSchedule(String scheduleId) {
    return medicationEvents.where((event) {
      return event['schedule_id']?.toString() == scheduleId &&
          event['status'] == 'taken';
    }).length;
  }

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

  /// Deletes the account of [uid] with everything stored in it.
  Future<bool> _deleteOnlineAccount(String uid) async {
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
        if (!await _cloud.deleteUser(uid)) {
          _logger.error('Failed to delete user from cloud database');
          return false;
        }
        accountDeletionWasPartial = true;
      case AccountDeletionResult.partial:
        accountDeletionWasPartial = true;
      case AccountDeletionResult.deleted:
        accountDeletionWasPartial = false;
    }
    return true;
  }

  /// Withdraws the consent to store health data in an account.
  ///
  /// The account and everything in it are deleted. The records on this device
  /// stay, and the person continues as a guest. Returns false when nothing was
  /// deleted.
  Future<bool> stopOnlineStorage() async {
    if (!_cloud.hasFullAccount) return false;
    // The account can hold records from another device, so they are copied
    // here before the only other copy is deleted.
    final uid = await _resolveUserId();
    if (uid == null || !await loadUser()) return false;
    if (!await _deleteOnlineAccount(uid)) return false;

    try {
      await _cloud.endSessionOnDevice();
      await SecureSessionStorage().removePersistedSession();
      await LegalAcceptance.shared.withdraw(LegalConsent.healthData);
      await _forgetCommunityIdentity();
      communityPosts.clear();
      communityComments.clear();
      email = '[Email]';
      _lastSyncAt = null;
      _ensuredUserRecordUid = null;
      historyMayBeTruncated = false;
      await setUID(_uuid.v4());
      await _setAccountMode(_guestMode);
      // An account created later receives the records through the journal.
      await _offlineSyncEngine.clear();
      await _enqueueRestoredSnapshotMutations();
      await _markSyncPending('Saved on this device');
      await _persistLocalCache();
    } catch (e, stackTrace) {
      // The account is gone, so the person must not be told otherwise.
      _logger.error('Local cleanup after deletion failed', e, stackTrace);
    }
    notifyListenersSafe();
    return true;
  }

  /// Removes what belongs to one member of the community. Anything left
  /// behind would leak their feed, likes, identity preference, and block list
  /// into the next sign-in on a shared device.
  Future<void> _forgetCommunityIdentity() async {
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
    _blockedUserIds = null;
    _blockedUsersSynced = false;
    _lastCommunitySupportMessage = null;
  }

  Future<bool> deleteAccount() async {
    try {
      // A guest's records exist only on this device, so there is no server
      // copy to delete first.
      final uid = isGuest ? null : await _resolveUserId();
      if (uid == null) accountDeletionWasPartial = false;
      if (uid != null) {
        if (!await _deleteOnlineAccount(uid)) return false;
      }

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

      final prefs = await SharedPreferences.getInstance();
      await _offlineSyncEngine.clear();
      await prefs.clear();
      _accountMode = null;
      hasExplicitTheme = false;
      await CareFocusStore.shared.clear();
      await LegalAcceptance.shared.clear();
      await CustomSymptomStore.shared.clear();
      // prefs.clear() removed the stored motion history, but the shared
      // in-memory instance still holds the decoded entries.
      await MotionSessionHistory.shared.clear();
      _motionDeletedLocally.clear();
      await MotionCoachPreferences.shared.load();
      // Rotate away the encryption key so any surviving ciphertext copies
      // are permanently unreadable, and drop the keystore-held auth session
      // for the deleted identity.
      await _cacheStore.destroyKey();
      await _cloud.endSessionOnDevice();
      await SecureSessionStorage().removePersistedSession();
      await MedicationReminderService().cancelAll();
      await _deleteStoredAvatarFiles();
      _blockedUserIds = null;
      _blockedUsersSynced = false;
      _lastCommunitySupportMessage = null;
      _lastSyncAt = null;
      _lastSyncStatus = 'Not synced yet';
      _hasHydratedLocalCache = false;
      _invalidateAnalytics();

      notifyListenersSafe();
      _logger.info('Account deleted successfully');
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting account', e, stackTrace);
      return false;
    }
  }

  /// Sign out current user while preserving app preferences like theme.
  Future<bool> signOut() async {
    try {
      final cloudSignedOut = await _cloud.signOut();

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

      final prefs = await SharedPreferences.getInstance();
      await _offlineSyncEngine.clear();
      await _setAccountMode(null);
      await CareFocusStore.shared.clear();
      await LegalAcceptance.shared.clear();
      await CustomSymptomStore.shared.clear();
      await prefs.remove('userID');
      await prefs.remove(_localCacheKey);
      await prefs.remove(_syncStatusKey);
      await prefs.remove(_syncTimestampKey);
      await _forgetCommunityIdentity();
      // Health traces beyond the cache: pending reminders would name the
      // signed-out user's medications to the next device user, and the
      // avatar file lives outside prefs entirely. Motion coach scores are
      // motor-progression health data under their own storage key, so they
      // must not survive into the next sign-in either.
      await MotionSessionHistory.shared.clear();
      _motionDeletedLocally.clear();
      // The next person on this device makes these choices for themselves.
      // LegalAcceptance.clear() above removed the consents.
      await prefs.remove(MotionCoachPreferences.syncResultsKey);
      await prefs.remove(MotionCoachPreferences.aiSummaryKey);
      await MotionCoachPreferences.shared.load();
      await prefs.remove(_legacyMotionBulkDeletePendingKey);
      await MedicationReminderService().cancelAll();
      await _deleteStoredAvatarFiles();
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
      final uid = await _resolveUserId();
      final postIds = cloudPosts
          .map((post) => post['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
      Set<String> likedPostIds = <String>{};
      Map<String, int> commentCounts = <String, int>{};

      if (postIds.isNotEmpty) {
        final metadata = await Future.wait<dynamic>(<Future<dynamic>>[
          uid == null
              ? Future<Set<String>>.value(<String>{})
              : _cloud.getLikedPostIds(userId: uid, postIds: postIds),
          _cloud.getCommunityCommentCounts(postIds),
        ]);
        likedPostIds = Set<String>.from(metadata[0] as Set);
        commentCounts = Map<String, int>.from(metadata[1] as Map);
      }

      final normalizedPosts = cloudPosts.map((post) {
        final copy = Map<String, dynamic>.from(post);
        final postId = copy['id']?.toString() ?? '';
        copy['liked_by_me'] = likedPostIds.contains(postId);
        copy['comment_count'] = commentCounts[postId] ?? 0;
        return copy;
      }).toList();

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

      final uid = await _resolveUserId();
      final postIds = page
          .map((post) => post['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
      Set<String> likedPostIds = <String>{};
      Map<String, int> commentCounts = <String, int>{};
      if (postIds.isNotEmpty) {
        final metadata = await Future.wait<dynamic>(<Future<dynamic>>[
          uid == null
              ? Future<Set<String>>.value(<String>{})
              : _cloud.getLikedPostIds(userId: uid, postIds: postIds),
          _cloud.getCommunityCommentCounts(postIds),
        ]);
        likedPostIds = Set<String>.from(metadata[0] as Set);
        commentCounts = Map<String, int>.from(metadata[1] as Map);
      }

      final existingIds = communityPosts
          .map((post) => post['id']?.toString() ?? '')
          .toSet();
      var added = 0;
      for (final post in page) {
        final copy = Map<String, dynamic>.from(post);
        final postId = copy['id']?.toString() ?? '';
        if (postId.isEmpty || existingIds.contains(postId)) continue;
        copy['liked_by_me'] = likedPostIds.contains(postId);
        copy['comment_count'] = commentCounts[postId] ?? 0;
        communityPosts.add(copy);
        added += 1;
      }
      notifyListenersSafe();
      return added;
    } catch (e, stackTrace) {
      _logger.error('Error loading older community posts', e, stackTrace);
      return 0;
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

      final postId = _uuid.v4();
      final displayName = await communityDisplayName();
      final createdAt = DateTime.now().toIso8601String();

      final saved = await _cloud.saveCommunityPost(
        id: postId,
        userId: uid,
        userName: displayName,
        content: safeContent,
        category: category,
        profileImage: _cloudSafeProfileImage(image),
      );
      if (!saved) {
        _lastCommunityError =
            "Couldn't publish your post. Check your connection and try again.";
        return false;
      }
      await _recordPostForRateLimit();

      communityPosts.insert(0, <String, dynamic>{
        'id': postId,
        'user_id': uid,
        'user_name': displayName,
        'profile_image': _cloudSafeProfileImage(image),
        'content': safeContent,
        'category': category,
        'likes': 0,
        'created_at': createdAt,
        'updated_at': createdAt,
      });
      _recalculateOwnPostCount();
      await _persistCommunityCache();
      await _markSyncSuccess('Community post synced');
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
      await _markSyncSuccess('Community post update synced');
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
      await _markSyncSuccess('Community post deletion synced');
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

  /// Retries block/unblock writes that failed (offline, transient). Runs
  /// before adopting the server list so a subway-tunnel block of a
  /// harasser can never be silently reverted by the next session's fetch.
  Future<void> _flushPendingBlockOps(String uid) async {
    final prefs = await _prefs;
    final pending = prefs.getStringList(_pendingBlockOpsKey);
    if (pending == null || pending.isEmpty) return;
    final remaining = <String>[];
    for (final op in pending) {
      final parts = op.split('|');
      if (parts.length != 2) continue;
      final ok = await _cloud.setUserBlock(
        blockerId: uid,
        blockedId: parts[1],
        blocked: parts[0] == 'block',
      );
      if (!ok) remaining.add(op);
    }
    await prefs.setStringList(_pendingBlockOpsKey, remaining);
  }

  Future<void> _writeBlockOp(String userId, {required bool blocked}) async {
    final uid = await _resolveUserId();
    final prefs = await _prefs;
    final op = '${blocked ? 'block' : 'unblock'}|$userId';
    if (uid == null) {
      final pending = prefs.getStringList(_pendingBlockOpsKey) ?? <String>[];
      await prefs.setStringList(_pendingBlockOpsKey, [...pending, op]);
      return;
    }
    final ok = await _cloud.setUserBlock(
      blockerId: uid,
      blockedId: userId,
      blocked: blocked,
    );
    if (!ok) {
      final pending = prefs.getStringList(_pendingBlockOpsKey) ?? <String>[];
      await prefs.setStringList(_pendingBlockOpsKey, [...pending, op]);
    }
  }

  Future<Set<String>> blockedUserIds() async {
    final prefs = await _prefs;
    _blockedUserIds ??=
        (prefs.getStringList(_blockedUsersKey) ?? const <String>[]).toSet();
    // The server list is authoritative once per session: replacing (not
    // unioning) means an unblock made on another device actually takes
    // effect here. Pending local ops are flushed first so an offline
    // block survives; on fetch failure the local set is kept untouched.
    if (!_blockedUsersSynced && _cloud.isEnabled) {
      final uid = await _resolveUserId();
      if (uid != null) {
        await _flushPendingBlockOps(uid);
        final stillPending =
            (prefs.getStringList(_pendingBlockOpsKey) ?? const <String>[])
                .isNotEmpty;
        final remote = await _cloud.getBlockedUserIds(uid);
        if (remote != null && !stillPending) {
          _blockedUsersSynced = true;
          _blockedUserIds = {...remote};
          await prefs.setStringList(
            _blockedUsersKey,
            _blockedUserIds!.toList(),
          );
        }
      }
    }
    return _blockedUserIds!;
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
        return communityComments[postId] ?? <Map<String, dynamic>>[];
      }

      final cloudComments = await _cloud.getCommunityComments(postId);
      communityComments[postId] = cloudComments;
      await _persistCommunityCache();
      notifyListenersSafe();
      return cloudComments;
    } catch (e, stackTrace) {
      _logger.error('Error loading comments', e, stackTrace);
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

      final commentId = _uuid.v4();
      final displayName = await communityDisplayName();
      final createdAt = DateTime.now().toIso8601String();

      final saved = await _cloud.saveCommunityComment(
        id: commentId,
        postId: postId,
        userId: uid,
        userName: displayName,
        content: safeContent,
        profileImage: _cloudSafeProfileImage(image),
      );
      if (!saved) {
        _lastCommunityError =
            "Couldn't post your comment. Check your connection and try again.";
        return false;
      }

      final cache = communityComments.putIfAbsent(
        postId,
        () => <Map<String, dynamic>>[],
      );
      cache.add(<String, dynamic>{
        'id': commentId,
        'post_id': postId,
        'user_id': uid,
        'user_name': displayName,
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
      await _markSyncSuccess('Community comment synced');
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
    super.dispose();
  }
}
