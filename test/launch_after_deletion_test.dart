import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_fixture.dart';

/// The app stopped between the deletion of the account and the switch to a
/// guest. Run with the backend settings, as account_load_test.dart describes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('launch', () {}, skip: 'Needs the backend settings.');
    return;
  }

  test('the next launch keeps every record and makes a guest', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final server = AccountServer()..hasProfile = false;
    await connectTo(server, session: accountSession());
    SharedPreferences.setMockInitialValues({
      'parkiwell_account_mode_v1': 'account',
      'userID': adaId,
      'parkiwell_account_deletion_v1': [
        adaId,
        'keep',
        'asked',
        '2026-12-28T10:00:00.000Z',
      ],
      'parkiwell_local_cache_v1': await EncryptedCacheStore().seal(
        jsonEncode({
          'version': 1,
          'cached_at': '2026-12-28T10:00:00.000',
          'profile': {'name': 'Ada', 'email': 'ada@example.com', 'age': 70},
          'recovery_progress': {'sessions': <Object?>[]},
          'logs': [
            for (var i = 0; i < 100; i++)
              {
                'id': 'log-$i',
                'time': '09:00, 1 July 2026',
                'symptom': 'Tremor',
                'severity': 'Mild',
              },
          ],
          'schedules': <Object?>[],
          'medication_events': <Object?>[],
        }),
      ),
    });
    await LegalAcceptance.shared.acceptTerms();
    await LegalAcceptance.shared.consentToHealthData();
    final singleton = Singleton();
    await singleton.initialize();
    expect(await singleton.loadUser(), isTrue);

    expect(singleton.isGuest, isTrue);
    expect(singleton.log, hasLength(100));
    expect(singleton.pendingMutationCount, 100);
    expect(server.hasProfile, isFalse, reason: 'No new row was made.');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('parkiwell_account_deletion_v1'), isFalse);
    expect(prefs.getString('userID'), isNot(adaId));
  });
}
