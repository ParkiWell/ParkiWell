import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../legal/legal_acceptance.dart';

/// User preferences for how live coaching is delivered, and whether the person
/// has met Motion Coach.
///
/// Spoken cues and haptic taps are delivery channels, not measurements, so
/// they are the person's choice: some find speech during exercise
/// distracting, others rely on it. Large on-screen text always stays on;
/// these toggles never reduce coaching below a visible channel.
class MotionCoachPreferences extends ChangeNotifier {
  MotionCoachPreferences({SharedPreferences? preferences})
    : _preferences = preferences;

  static const String speechKey = 'parkiwell_motion_coach_speech_enabled_v1';
  static const String hapticsKey = 'parkiwell_motion_coach_haptics_enabled_v1';
  static const String syncResultsKey = 'parkiwell_motion_coach_sync_enabled_v1';
  static const String aiSummaryKey = 'parkiwell_motion_coach_ai_summary_v1';
  static const String autoStartKey = 'parkiwell_motion_coach_auto_start_v1';
  static const String autoStartOfferedKey =
      'parkiwell_motion_coach_auto_start_offered_v1';
  static const String introducedKey = 'parkiwell_motion_coach_introduced_v1';

  /// An earlier version stored this once it had explained the live page, which
  /// counts as an introduction.
  static const String _practicedKey = 'parkiwell_motion_coach_practice_v1';

  /// Process-wide instance so every screen observes the same toggles.
  static final MotionCoachPreferences shared = MotionCoachPreferences();

  SharedPreferences? _preferences;
  bool _speechEnabled = true;
  bool _hapticsEnabled = true;
  bool _syncResultsEnabled = true;
  bool _aiSummaryEnabled = false;
  bool _startsAutomatically = false;
  bool _wasAutoStartOffered = false;
  bool _isIntroduced = false;
  bool _loaded = false;

  bool get isLoaded => _loaded;
  bool get speechEnabled => _speechEnabled;
  bool get hapticsEnabled => _hapticsEnabled;

  /// Whether an exercise starts ten seconds after the person is in position,
  /// for someone who can neither raise a hand nor reach the phone. Off by
  /// default, because nothing should start by itself.
  bool get startsAutomatically => _startsAutomatically;

  /// Whether a session has offered [startsAutomatically] before.
  bool get wasAutoStartOffered => _wasAutoStartOffered;

  /// Whether the person has said if they want to see how Motion Coach works,
  /// on its front page or before their first exercise with the camera.
  bool get isIntroduced => _isIntroduced;

  /// Whether derived session results (scores and repetition counts, never
  /// video or pose data) are backed up to the signed-in account.
  bool get syncResultsEnabled => _syncResultsEnabled;

  /// Whether the optional cloud AI summary may be requested for a synced
  /// session. Off by default: it is the only motion coach feature that
  /// sends derived scores to an AI service, so it needs consent to the
  /// current wording of the request.
  bool get aiSummaryEnabled =>
      _aiSummaryEnabled && LegalAcceptance.shared.has(LegalConsent.aiSummary);

  Future<void> load() async {
    final SharedPreferences preferences = await _resolve();
    _speechEnabled = preferences.getBool(speechKey) ?? true;
    _hapticsEnabled = preferences.getBool(hapticsKey) ?? true;
    _syncResultsEnabled = preferences.getBool(syncResultsKey) ?? true;
    _aiSummaryEnabled = preferences.getBool(aiSummaryKey) ?? false;
    _startsAutomatically = preferences.getBool(autoStartKey) ?? false;
    _wasAutoStartOffered = preferences.getBool(autoStartOfferedKey) ?? false;
    _isIntroduced =
        preferences.getBool(introducedKey) ??
        preferences.getBool(_practicedKey) ??
        false;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setSpeechEnabled(bool enabled) async {
    if (_speechEnabled == enabled) return;
    _speechEnabled = enabled;
    notifyListeners();
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(speechKey, enabled);
  }

  Future<void> setHapticsEnabled(bool enabled) async {
    if (_hapticsEnabled == enabled) return;
    _hapticsEnabled = enabled;
    notifyListeners();
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(hapticsKey, enabled);
  }

  Future<void> setStartsAutomatically(bool enabled) async {
    if (_startsAutomatically == enabled) return;
    _startsAutomatically = enabled;
    notifyListeners();
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(autoStartKey, enabled);
  }

  Future<void> setAutoStartOffered() async {
    if (_wasAutoStartOffered) return;
    _wasAutoStartOffered = true;
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(autoStartOfferedKey, true);
  }

  Future<void> setIntroduced() async {
    if (_isIntroduced) return;
    _isIntroduced = true;
    notifyListeners();
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(introducedKey, true);
  }

  Future<void> setSyncResultsEnabled(bool enabled) async {
    if (_syncResultsEnabled == enabled) return;
    _syncResultsEnabled = enabled;
    notifyListeners();
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(syncResultsKey, enabled);
  }

  /// Turns the summary on, which records the consent, or off, which withdraws
  /// it.
  Future<void> setAiSummaryEnabled(bool enabled) async {
    if (aiSummaryEnabled == enabled) return;
    _aiSummaryEnabled = enabled;
    final acceptance = LegalAcceptance.shared;
    await (enabled
        ? acceptance.give(LegalConsent.aiSummary)
        : acceptance.withdraw(LegalConsent.aiSummary));
    notifyListeners();
    final SharedPreferences preferences = await _resolve();
    await preferences.setBool(aiSummaryKey, enabled);
  }

  Future<SharedPreferences> _resolve() async =>
      _preferences ??= await SharedPreferences.getInstance();
}
