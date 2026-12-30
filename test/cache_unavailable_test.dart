import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/set_aside.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'account_fixture.dart';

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

    // A record that is deleted now can be in the text that waits.
    await singleton.deleteLogById(singleton.logIDs.single);
    expect(
      prefs.getStringList('parkiwell_deleted_while_unopened_v1'),
      hasLength(1),
    );

    // Signing out needs no key.
    await CustomSymptomStore.shared.add('Hand cramps');
    await singleton.signOut();
    expect(CustomSymptomStore.shared.known, isEmpty);
    expect(prefs.getKeys().where((key) => key.contains('unopened')), isEmpty);
  });

  testWidgets('a backup file and erasing say what cannot be opened', (
    tester,
  ) async {
    final singleton = Singleton();
    Future<Object?> exported() async =>
        (jsonDecode((await tester.runAsync(singleton.exportBackupJson))!)
            as Map)['history_complete'];
    final notice = find.textContaining(
      "Some earlier records or changes can't be opened right now",
    );
    Future<void> openExport() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const ErasePage(isGuest: true),
        ),
      );
      await tester.pump();
    }

    expect(await exported(), isTrue);
    await openExport();
    expect(notice, findsNothing);
    await tester.pumpWidget(const SizedBox());

    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(SetAside.cachesKey, ['enc.v1:earlier']);
      await singleton.syncPendingMutations();
    });
    expect(await exported(), isFalse);
    await openExport();
    expect(notice, findsOneWidget);
    await tester.ensureVisible(find.text('Export a backup file first'));
    await tester.pump();
    await tester.tap(find.text('Export a backup file first'));
    await tester.pumpAndSettle();
    expect(find.textContaining('are not in the file'), findsOneWidget);
  });

  test('a text counts as set aside only once the device has it', () async {
    SharedPreferences.setMockInitialValues({});
    final setAside = SetAside(
      SharedPreferences.getInstance(),
      EncryptedCacheStore(),
    );
    final platform = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = FullStore(platform);
    // The preferences show the text in memory after the first attempt.
    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(
        setAside.keep(SetAside.cachesKey, 'enc.v1:earlier'),
        throwsStateError,
      );
    }
    SharedPreferencesStorePlatform.instance = platform;
    await setAside.keep(SetAside.cachesKey, 'enc.v1:earlier');
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    expect(prefs.getStringList(SetAside.cachesKey), ['enc.v1:earlier']);
  });
}
