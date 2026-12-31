import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/settings/account_snapshot.dart';
import 'package:parkiwell/settings/left_behind_notice.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/state/record_sync.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A guest moves to a new phone. iOS copies the preferences there and leaves
/// the key behind, because the key belongs to one device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Singleton singleton;

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final sealed = await EncryptedCacheStore().seal(
      jsonEncode({
        'version': 1,
        'profile': {'name': 'Janet', 'age': 71, 'first_time': false},
        'recovery_progress': {'sessions': <Object?>[]},
        'logs': [
          {
            'id': 'l',
            'time': '08:00, 1 March 2026',
            'symptom': 'Tremor',
            'severity': 'Mild',
          },
        ],
        'schedules': <Object?>[],
        'medication_events': <Object?>[],
      }),
    );
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      RecordSync.localCacheKey: sealed,
      'parkiwell_account_mode_v1': 'guest',
      'userID': 'local',
    });
    singleton = Singleton();
    await singleton.initialize();
  });

  Future<String?> stored() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getString(RecordSync.leftBehindKey);
  }

  test('the app knows it, also after a new record replaced the old '
      'text', () async {
    expect(singleton.leftBehind.value, LeftBehind.records);
    await singleton.saveLog('08:00, 2 March 2026', 'Sleep', 'Mild');
    expect(singleton.leftBehind.value, LeftBehind.records);
    expect(await stored(), 'records');
  });

  testWidgets('the person is told until they dismiss it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: const Scaffold(body: LeftBehindNotice()),
      ),
    );
    expect(find.text("Your earlier records can't be opened here"), findsOne);
    expect(
      find.text(
        "They're encrypted, and only your previous device can open them.",
      ),
      findsOne,
    );
    expect(find.text('Restore from a backup file'), findsOne);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.byType(Text), findsNothing);
    expect(await tester.runAsync(stored), isNull);
  });

  test('nothing is said after the person erased this device', () async {
    await singleton.saveLog('08:00, 2 March 2026', 'Sleep', 'Mild');
    final prefs = await SharedPreferences.getInstance();
    final sealed = prefs.getString(RecordSync.localCacheKey)!;
    expect(await singleton.eraseDevice(), isTrue);
    expect(singleton.leftBehind.value, isNull);
    expect(await stored(), isNull);
    // The device kept the text, although the app removed it.
    await prefs.setString(RecordSync.localCacheKey, sealed);
    expect(await EncryptedCacheStore().open(sealed), isNull);
    expect(await EncryptedCacheStore().isKeyMissing(), isFalse);
  });

  test('a guest learns before the move that records do not move', () {
    final guest = describeBackup(
      (
        isGuest: true,
        accountsAvailable: true,
        signedIn: false,
        storageAllowed: false,
        name: null,
        email: null,
        online: true,
        syncing: false,
        lastBackup: null,
        checkedAt: null,
        waiting: 0,
        refused: 0,
        olderHistoryHidden: false,
        saveFailed: false,
        resultsNotBackedUp: false,
        resultsKeptHere: 0,
        unopened: false,
        mayLeaveAccount: false,
        deletion: DeletionState.none,
      ),
      DateTime(2026, 12, 30),
      is24Hour: false,
    );
    expect(
      guest.detail,
      contains("Your records won't automatically transfer to a new phone."),
    );
  });
}
