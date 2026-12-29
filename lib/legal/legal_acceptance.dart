import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What a person agreed to, in which version, and when.
///
/// The Terms and the consent to store health data in an account are separate
/// answers. State health privacy laws do not accept agreement to general
/// terms as consent to process health data.
class LegalAcceptance extends ChangeNotifier {
  LegalAcceptance._();

  static final LegalAcceptance shared = LegalAcceptance._();

  /// The date of the documents in `legal/`. Change both together when a
  /// change is material, and everyone is asked again at the next launch.
  static const String version = '2026-12-28';

  static const String storageKey = 'parkiwell_legal_acceptance_v1';

  String? _termsVersion;
  DateTime? _termsAt;
  String? _healthVersion;
  DateTime? _healthAt;

  bool get hasAcceptedTerms => _termsVersion == version;
  bool get hasHealthConsent => _healthVersion == version;

  /// The answers in the form kept on the device and with the account.
  Map<String, String> toRecord() => {
    'terms_version': ?_termsVersion,
    'terms_accepted_at': ?_termsAt?.toUtc().toIso8601String(),
    'health_consent_version': ?_healthVersion,
    'health_consent_at': ?_healthAt?.toUtc().toIso8601String(),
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
    DateTime? time(String key) => DateTime.tryParse('${record[key]}');
    _termsVersion = record['terms_version'] as String?;
    _termsAt = time('terms_accepted_at');
    _healthVersion = record['health_consent_version'] as String?;
    _healthAt = time('health_consent_at');
    notifyListeners();
  }

  Future<void> acceptTerms() {
    _termsVersion = version;
    _termsAt = DateTime.now();
    return _save();
  }

  Future<void> consentToHealthData() {
    _healthVersion = version;
    _healthAt = DateTime.now();
    return _save();
  }

  /// Forgets every answer. The next person on this device answers for
  /// themselves.
  Future<void> clear() {
    _termsVersion = _healthVersion = null;
    _termsAt = _healthAt = null;
    return _save();
  }

  Future<void> _save() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(toRecord()));
  }
}
