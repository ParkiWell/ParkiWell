import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A launch at which the device cannot give out the encryption key. The
/// records are intact, and the next save must not replace them.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('records that cannot be opened are set aside', () async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (_) async => throw PlatformException(code: 'locked'),
    );
    const sealed = 'enc.v1:the-records-of-three-years';
    const queue = 'enc.v1:the-changes-of-a-week';
    SharedPreferences.setMockInitialValues({
      'parkiwell_account_mode_v1': 'guest',
      'parkiwell_local_cache_v1': sealed,
      'parkiwell_pending_mutations_v1': queue,
      // An earlier launch that failed has set the same text aside.
      'parkiwell_unopened_caches_v1': [sealed],
    });
    final singleton = Singleton();
    await singleton.initialize();
    expect(singleton.log, isEmpty);

    await singleton.saveLog('08:00, 1 March 2026', 'Tremor', 'Mild');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('parkiwell_local_cache_v1'), isNot(sealed));
    expect(prefs.getStringList('parkiwell_unopened_caches_v1'), [sealed]);
    expect(prefs.getString('parkiwell_pending_mutations_v1'), isNot(queue));
    expect(prefs.getStringList('parkiwell_unopened_journals_v1'), [queue]);

    // Signing out needs no key.
    await CustomSymptomStore.shared.add('Hand cramps');
    await singleton.signOut();
    expect(CustomSymptomStore.shared.known, isEmpty);
    expect(prefs.getStringList('parkiwell_unopened_journals_v1'), isNull);
  });
}
