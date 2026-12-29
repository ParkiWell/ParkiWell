import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One question that ParkiWell asks before it handles information.
///
/// Each has its own answer. State health privacy laws do not accept agreement
/// to general terms as consent to process health data, or consent to one use
/// as consent to another.
enum LegalConsent {
  terms('terms_version', 'terms_accepted_at'),
  healthData('health_consent_version', 'health_consent_at'),
  motionCoach('motion_coach_consent_version', 'motion_coach_consent_at'),
  aiSummary('ai_summary_consent_version', 'ai_summary_consent_at');

  const LegalConsent(this._versionKey, this._timeKey);

  final String _versionKey;
  final String _timeKey;
}

/// What a person agreed to, in which version, and when.
class LegalAcceptance extends ChangeNotifier {
  LegalAcceptance._();

  static final LegalAcceptance shared = LegalAcceptance._();

  /// The date of the documents in `legal/`. Change both together when a
  /// change is material, and everyone is asked again.
  static const String version = '2026-12-28';

  static const String storageKey = 'parkiwell_legal_acceptance_v1';

  final Map<LegalConsent, ({String version, DateTime? at})> _answers = {};

  bool has(LegalConsent consent) => _answers[consent]?.version == version;

  bool get hasAcceptedTerms => has(LegalConsent.terms);
  bool get hasHealthConsent => has(LegalConsent.healthData);

  /// Whether health records may be sent to an account.
  bool get allowsAccountStorage => hasAcceptedTerms && hasHealthConsent;

  /// The answers in the form kept on the device and with the account.
  Map<String, String> toRecord() => {
    for (final MapEntry(key: consent, value: answer) in _answers.entries) ...{
      consent._versionKey: answer.version,
      consent._timeKey: ?answer.at?.toUtc().toIso8601String(),
    },
  };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    Object? stored;
    try {
      stored = jsonDecode(prefs.getString(storageKey) ?? '{}');
    } on FormatException {
      stored = null;
    }
    // An unreadable record counts as no answer, so the person is asked again.
    final record = stored is Map ? stored : const <String, Object?>{};
    _answers.clear();
    for (final consent in LegalConsent.values) {
      if (record[consent._versionKey] case final String version) {
        _answers[consent] = (
          version: version,
          at: DateTime.tryParse('${record[consent._timeKey]}'),
        );
      }
    }
    notifyListeners();
  }

  /// Records a yes to [consent], given at [at] or now.
  Future<void> give(LegalConsent consent, {DateTime? at}) {
    _answers[consent] = (version: version, at: at ?? DateTime.now());
    return _save();
  }

  Future<void> withdraw(LegalConsent consent) async {
    if (_answers.remove(consent) != null) await _save();
  }

  Future<void> acceptTerms({DateTime? at}) => give(LegalConsent.terms, at: at);

  Future<void> consentToHealthData({DateTime? at}) =>
      give(LegalConsent.healthData, at: at);

  /// Forgets every answer. The next person on this device answers for
  /// themselves.
  Future<void> clear() {
    _answers.clear();
    return _save();
  }

  Future<void> _save() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(toRecord()));
  }
}
