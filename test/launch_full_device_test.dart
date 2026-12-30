import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'account_fixture.dart';

/// The first launch after an update, on a device without room for the lists
/// that the new version stores in another form.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('one store that fails does not hide or lose the records', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = EncryptedCacheStore();
    SharedPreferences.setMockInitialValues({
      'parkiwell_account_mode_v1': 'guest',
      'userID': 'local',
      'parkiwell_custom_symptoms_v1': ['Hand cramps'],
      'parkiwell_local_cache_v1': await store.seal(
        jsonEncode({
          'version': 1,
          'cached_at': '2026-12-28T10:00:00.000',
          'profile': {'name': 'Ada', 'email': '[Email]', 'age': 70},
          'recovery_progress': {'sessions': <Object?>[]},
          'logs': [
            for (var i = 0; i < 50; i++)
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
    final prefs = await SharedPreferences.getInstance();
    final platform = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = FullStore(platform);
    final singleton = Singleton();
    await singleton.initialize();
    await singleton.localReady;
    SharedPreferencesStorePlatform.instance = platform;

    expect(singleton.name, 'Ada');
    expect(singleton.log, hasLength(50));
    expect(CustomSymptomStore.shared.names, ['Hand cramps']);
    expect(
      await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild'),
      isNotNull,
    );
    final cache = await store.open(
      prefs.getString('parkiwell_local_cache_v1')!,
    );
    expect((jsonDecode(cache!) as Map)['logs'], hasLength(51));
  });
}
