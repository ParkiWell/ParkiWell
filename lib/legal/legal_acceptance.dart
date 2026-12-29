import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One question that ParkiWell asks before it handles information.
///
/// Each has its own answer. State health privacy laws do not accept agreement
/// to general terms as consent to process health data, or consent to one use
/// as consent to another.
enum LegalConsent {
  terms('terms_version', 'terms_accepted_at', 'terms_withdrawn_at'),
  healthData(
    'health_consent_version',
    'health_consent_at',
    'health_consent_withdrawn_at',
  ),
  motionCoach(
    'motion_coach_consent_version',
    'motion_coach_consent_at',
    'motion_coach_consent_withdrawn_at',
  ),
  // The motion_summary function reads this version before it sends anything.
  aiSummary(
    'ai_summary_consent_version',
    'ai_summary_consent_at',
    'ai_summary_consent_withdrawn_at',
  );

  const LegalConsent(this._versionKey, this._givenKey, this._withdrawnKey);

  final String _versionKey;
  final String _givenKey;
  final String _withdrawnKey;
}

/// The version a person agreed to, or null when they withdrew, and when.
typedef _Answer = ({String? version, DateTime at});

/// What a person agreed to, in which version, and when.
///
/// An account keeps a copy, so an answer given on one device also counts on
/// the others. The latest answer to each question wins.
class LegalAcceptance extends ChangeNotifier {
  LegalAcceptance._();

  static final LegalAcceptance shared = LegalAcceptance._();

  /// The date of the documents in `legal/`. Change both together when a
  /// change is material, and everyone is asked again.
  static const String version = '2026-12-28';

  static const String storageKey = 'parkiwell_legal_acceptance_v1';

  final Map<LegalConsent, _Answer> _answers = {};

  bool has(LegalConsent consent) => _answers[consent]?.version == version;

  bool get hasAcceptedTerms => has(LegalConsent.terms);
  bool get hasHealthConsent => has(LegalConsent.healthData);

  /// Whether health records may be sent to an account.
  bool get allowsAccountStorage => hasAcceptedTerms && hasHealthConsent;

  /// The answers in the form kept on the device and with the account.
  Map<String, String> toRecord() => {
    for (final MapEntry(key: consent, value: answer) in _answers.entries) ...{
      consent._versionKey: ?answer.version,
      answer.version == null ? consent._withdrawnKey : consent._givenKey: answer
          .at
          .toUtc()
          .toIso8601String(),
    },
  };

  static Map<LegalConsent, _Answer> _parse(Map<Object?, Object?> record) {
    DateTime? time(String key) => DateTime.tryParse('${record[key]}');
    return {
      for (final consent in LegalConsent.values)
        if (record[consent._versionKey] case final String version)
          consent: (
            version: version,
            at:
                time(consent._givenKey) ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
          )
        else if (time(consent._withdrawnKey) case final at?)
          consent: (version: null, at: at),
    };
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    Object? stored;
    try {
      stored = jsonDecode(prefs.getString(storageKey) ?? '{}');
    } on FormatException {
      stored = null;
    }
    // An unreadable record counts as no answer, so the person is asked again.
    _answers
      ..clear()
      ..addAll(_parse(stored is Map ? stored : const {}));
    notifyListeners();
  }

  /// Takes over each answer in [record] that is newer than the one here.
  Future<void> merge(Map<Object?, Object?> record) async {
    var changed = false;
    _parse(record).forEach((consent, answer) {
      final own = _answers[consent];
      if (own != null && !answer.at.isAfter(own.at)) return;
      _answers[consent] = answer;
      changed = true;
    });
    if (changed) await _save();
  }

  /// Records a yes to [consent], given at [at] or now.
  Future<void> give(LegalConsent consent, {DateTime? at}) {
    _answers[consent] = (version: version, at: at ?? DateTime.now());
    return _save();
  }

  /// Records that [consent] ended now. The time stays, so that an older yes
  /// on another device does not bring it back.
  Future<void> withdraw(LegalConsent consent) async {
    if (_answers[consent]?.version == null) return;
    _answers[consent] = (version: null, at: DateTime.now());
    await _save();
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
