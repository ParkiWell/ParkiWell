import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_fixture.dart';

/// What a sign-in does with the records and the profile that are already on
/// this device or in the account.
///
/// Run with the backend settings, as described in account_load_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('sign-in of a guest', () {}, skip: 'Needs the backend settings.');
    return;
  }

  final server = AccountServer();
  late final Singleton singleton;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await connectTo(server);
    singleton = Singleton();
    await singleton.initialize();
  });

  Future<bool> signIn([String person = 'ada']) async {
    await LegalAcceptance.shared.acceptTerms();
    await LegalAcceptance.shared.consentToHealthData();
    await singleton.signInWithEmailPassword(
      email: '$person@example.com',
      password: 'long enough',
    );
    return singleton.createOrSyncAuthenticatedUser(
      displayName: person,
      userEmail: '$person@example.com',
      preferExistingName: true,
    );
  }

  Future<void> sendEverything() async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await singleton.syncPendingMutations();
    expect(singleton.pendingMutationCount, 0);
  }

  setUp(() async {
    server.reset();
    await singleton.signOut();
  });

  group('a guest who has the medication of their earlier account', () {
    Map<String, Object?> row(
      String id, {
      String times = '08:00',
      Map<String, Object?> more = const {},
    }) => {
      'id': id,
      'title': 'Levodopa',
      'data': jsonEncode({
        'name': 'Levodopa',
        'details': '1 tablet',
        'days': 'Everyday',
        'times': times,
        ...more,
      }),
      'details': '1 tablet',
      'days': 'Everyday',
      'client_updated_at': '2026-11-01T00:00:00Z',
    };

    final slot = DateTime(2026, 12, 29, 8);

    /// Starts without an account, adds the medication, and records a dose.
    Future<void> startAsGuest() async {
      await singleton.createLocalOnlyUser();
      await singleton.saveSchedule(
        'Levodopa',
        '1 tablet',
        'Everyday',
        doseTimes: '08:00',
      );
      await singleton.recordDose(
        singleton.scheduleIDs.single,
        mark: DoseMark.taken,
        now: slot.add(const Duration(minutes: 5)),
        slot: slot,
      );
    }

    test('has it once, with the dose of this device', () async {
      server.rows['schedules'] = [
        row('earlier', more: {'starts_at': '2026-10-01T08:00:00.000'}),
      ];
      await startAsGuest();
      expect(await signIn(), isTrue);
      await sendEverything();

      expect(singleton.scheduleIDs, ['earlier']);
      expect(singleton.medicationEvents.single['schedule_id'], 'earlier');
      expect(
        server.rows['medication_events']!.single['schedule_id'],
        'earlier',
      );
      final kept = server.rows['schedules']!.single;
      expect(kept['id'], 'earlier');
      expect(kept['data'], contains('starts_at'));
    });

    test('has both when the schedules differ', () async {
      server.rows['schedules'] = [row('earlier', times: '08:00,12:00')];
      await startAsGuest();
      final own = singleton.scheduleIDs.single;
      expect(await signIn(), isTrue);
      await sendEverything();

      expect(singleton.scheduleIDs, unorderedEquals(['earlier', own]));
      expect(singleton.medicationEvents.single['schedule_id'], own);
      expect(server.rows['schedules'], hasLength(2));
    });

    test('has both when the one in the account was stopped', () async {
      server.rows['schedules'] = [
        row('earlier', more: {'ends_at': '2026-11-01T00:00:00.000'}),
      ];
      await startAsGuest();
      expect(await signIn(), isTrue);
      expect(singleton.scheduleIDs, hasLength(2));
    });

    test('stays a guest when the account cannot be read', () async {
      server.rows['schedules'] = [row('earlier')];
      await startAsGuest();
      server.failing.add('schedules');
      expect(await signIn(), isFalse);
      expect(singleton.schedule, hasLength(1));
      expect(server.rows['medication_events'], isNull);

      server.failing.clear();
      expect(await signIn(), isTrue);
      expect(singleton.scheduleIDs, ['earlier']);
    });
  });
}
