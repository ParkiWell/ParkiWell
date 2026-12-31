import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_fixture.dart';
import 'phone.dart';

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
      expect(kept['data'], contains('2026-10-01T08:00:00.000'));
    });

    test('keeps the past of the schedule that is older', () async {
      final started = DateTime(2026, 10, 5, 9);
      await singleton.createLocalOnlyUser();
      await singleton.saveSchedule(
        'Levodopa',
        '1 tablet',
        'Everyday',
        doseTimes: '07:00',
        now: started,
      );
      await singleton.updateScheduleEntryById(
        singleton.scheduleIDs.single,
        'Levodopa',
        '1 tablet',
        'Everyday',
        doseTimes: '08:00',
        now: DateTime(2026, 11, 2, 9),
      );
      final here = [...singleton.schedule.single];
      server.rows['schedules'] = [
        row(
          'earlier',
          more: {'starts_at': '2026-12-20T08:00:00.000', 'color': 'blue'},
        ),
      ];
      expect(await signIn(), isTrue);
      await sendEverything();

      expect(singleton.scheduleIDs, ['earlier']);
      expect(singleton.schedule.single, here);
      final kept = server.rows['schedules']!.single;
      final data = jsonDecode(kept['data']! as String) as Map;
      expect(data['starts_at'], '2026-10-05T08:00:00.000');
      expect(data['earlier'], hasLength(1));
      expect(data['color'], 'blue');
    });

    test('takes no change of the times from the account with it', () async {
      // The guest has had 9:00 AM since October. The account had 7:00 AM until
      // December, and starts later.
      final slot = DateTime(2026, 11, 10, 9);
      await singleton.createLocalOnlyUser();
      await singleton.saveSchedule(
        'Levodopa',
        '1 tablet',
        'Everyday',
        doseTimes: '09:00',
        now: DateTime(2026, 10, 5, 9),
      );
      await singleton.recordDose(
        singleton.scheduleIDs.single,
        mark: DoseMark.taken,
        now: slot,
        slot: slot,
      );
      server.rows['schedules'] = [
        row(
          'earlier',
          times: '09:00',
          more: {
            'starts_at': '2026-11-01T06:00:00.000',
            'earlier': [
              {
                'until': '2026-12-01T00:00:00.000',
                'days': 'Everyday',
                'times': '07:00',
              },
            ],
          },
        ),
      ];
      expect(await signIn(), isTrue);
      await sendEverything();

      final day = dosesOfMedication(
        schedule: singleton.schedule,
        scheduleIds: singleton.scheduleIDs,
        doses: singleton.doses,
        scheduleId: 'earlier',
        day: slot,
        now: DateTime(2026, 12, 29),
      );
      expect((day.single.slot, day.single.isOpen), (slot, false));
      final kept = server.rows['schedules']!.single;
      expect(jsonDecode(kept['data']! as String), isNot(contains('earlier')));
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

  test('signing in again keeps the contact address, age, and '
      'picture', () async {
    expect(await signIn(), isTrue);
    await singleton.updateUser(
      userName: 'Ada',
      age: 71,
      userEmail: 'carer@example.com',
      profileImage: 'images/avatar-2.png',
    );
    await singleton.signOut();
    expect(await signIn(), isTrue);
    expect(server.profile['email'], 'carer@example.com');
    expect(server.profile['age'], 71);
    expect(server.profile['profile_image'], 'images/avatar-2.png');
    expect(singleton.email, 'carer@example.com');
    expect(singleton.age, 71);
  });

  testWidgets('a cleared contact address leaves the account', (tester) async {
    await tester.runAsync(() async {
      expect(await signIn(), isTrue);
      await singleton.updateUser(userEmail: 'carer@example.com');
    });
    expect(server.profile['email'], 'carer@example.com');
    await pumpOnPhone(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showEditProfileSheet(context),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'carer@example.com'),
      '',
    );
    await tester.runAsync(() => tester.tap(find.text('Save changes')));
    await waitUntil(tester, () => singleton.email == '[Email]');
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsNothing);
    expect(server.profile, containsPair('email', null));

    await tester.runAsync(singleton.loadUser);
    expect(singleton.email, '[Email]');
  });

  test('a photo on this device stays after a sign-in', () async {
    server.profile['profile_image'] = 'images/avatar-2.png';
    await singleton.createLocalOnlyUser();
    await singleton.updateUser(profileImage: '/documents/avatars/me.jpg');
    expect(await signIn(), isTrue);
    expect(singleton.image, '/documents/avatars/me.jpg');
    await singleton.loadUser();
    expect(singleton.image, '/documents/avatars/me.jpg');
    // The photo is only on the device, and the account keeps its own picture.
    expect(server.profile['profile_image'], 'images/avatar-2.png');
  });

  test('a sign-in fills what the account does not have', () async {
    server.profile.addAll({'email': null, 'age': 0});
    await singleton.createLocalOnlyUser();
    await singleton.updateUser(age: 68);
    expect(await signIn(), isTrue);
    expect(server.profile['email'], 'ada@example.com');
    expect(server.profile['age'], 68);
  });

  test('an edit under a second account survives the return to the '
      'first', () async {
    Future<void> leave() async {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      expect(await singleton.continueWithoutAccount(), isTrue);
      expect(singleton.hasLeftAccount, isTrue);
    }

    Map<String, List<Map<String, Object?>>> rows() => {
      for (final entry in server.rows.entries) entry.key: [...entry.value],
    };

    final slot = DateTime(2026, 7, 1, 8);
    expect(await signIn(), isTrue);
    await singleton.saveLog('09:00, 1 July 2026', 'Tremor', 'Mild');
    await singleton.saveSchedule('Levodopa', '', 'Everyday');
    await singleton.recordDose(
      singleton.scheduleIDs.single,
      mark: DoseMark.taken,
      now: slot,
      slot: slot,
    );
    await sendEverything();
    final ofAda = rows();
    await leave();

    server.rows.clear();
    expect(await signIn('ben'), isTrue);
    await singleton.saveLogs({
      singleton.logIDs.single: SymptomRow.of(
        time: '09:00, 1 July 2026',
        symptom: 'Tremor',
        severity: 'Severe',
      ),
    });
    await singleton.updateScheduleEntryById(
      singleton.scheduleIDs.single,
      'Levodopa',
      '2 tablets',
      'Everyday',
    );
    await singleton.changeDose(
      singleton.medicationEvents.single['id'] as String,
      mark: DoseMark.skipped,
      now: slot,
    );
    await sendEverything();
    await leave();

    server.rows
      ..clear()
      ..addAll(ofAda);
    expect(await signIn(), isTrue);
    await sendEverything();
    expect(await singleton.loadUser(), isTrue);
    expect(singleton.log.single[2], 'Severe');
    expect(singleton.schedule.single[1], '2 tablets');
    expect(singleton.medicationEvents.single['status'], 'skipped');
  });

  test('a change in the account that is newer than the one here '
      'stays', () async {
    expect(await signIn(), isTrue);
    await singleton.saveLog('09:00, 1 July 2026', 'Tremor', 'Mild');
    await sendEverything();
    await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    expect(await singleton.continueWithoutAccount(), isTrue);
    server.rows['logs']!.single
      ..['severity'] = 'Severe'
      ..['client_updated_at'] = DateTime.now().toUtc().toIso8601String();
    expect(await signIn(), isTrue);
    await sendEverything();
    expect(singleton.log.single[2], 'Severe');
  });
}
