import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/home.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/motion_coach/motion_analysis.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/open_work.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/state/record_sync.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'account_fixture.dart';
import 'stores.dart';

/// What one account means on two devices: times that the server returns, and
/// records that another device changed.
///
/// Run with the backend settings, as described in account_load_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('two devices', () {}, skip: 'Needs the backend settings.');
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

  Future<void> signIn() async {
    await LegalAcceptance.shared.acceptTerms();
    await LegalAcceptance.shared.consentToHealthData();
    await singleton.signInWithEmailPassword(
      email: 'ada@example.com',
      password: 'long enough',
    );
    expect(
      await singleton.createOrSyncAuthenticatedUser(
        displayName: 'Ada',
        userEmail: 'ada@example.com',
        preferExistingName: true,
      ),
      isTrue,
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
    server.requests.clear();
  });

  group('the time of a practice session', () {
    final at = DateTime(2026, 12, 28, 20, 30);

    void expectSameTime() {
      final sent = server.rows['recovery_sessions']!.single['completed_at'];
      expect(sent, at.toUtc().toIso8601String());
      expect(
        DateTime.parse(
          singleton.recoverySessions.single['completed_at'] as String,
        ).toLocal(),
        at,
      );
    }

    test('comes back from the account unchanged', () async {
      await signIn();
      await singleton.recordPhysicalExerciseSession(
        singleton.exercises.keys.first,
        completedAt: at,
      );
      await sendEverything();
      expect(await singleton.loadUser(), isTrue);
      expectSameTime();
    });

    test('is kept for a Motion Coach exercise', () async {
      await signIn();
      await singleton.recordMotionCoachSession(
        routineId: 'arm_raise',
        title: 'Arm raises',
        completedAt: at,
      );
      await sendEverything();
      expect(await singleton.loadUser(), isTrue);
      expectSameTime();
    });

    test('is kept when a guest creates an account', () async {
      await singleton.createLocalOnlyUser();
      await singleton.recordPhysicalExerciseSession(
        singleton.exercises.keys.first,
        completedAt: at,
      );
      await signIn();
      await sendEverything();
      expect(await singleton.loadUser(), isTrue);
      expectSameTime();
    });
  });

  group('a form that is open while another device changes the record', () {
    /// Lets another device change the only row of [table], and loads it.
    Future<void> changeElsewhere(
      String table,
      Map<String, Object?> data,
    ) async {
      server.rows[table]!.single
        ..addAll({
          'data': jsonEncode(data),
          for (final field in ['details', 'days', 'symptom', 'severity'])
            if (data.containsKey(field)) field: data[field],
        })
        ..['client_updated_at'] = DateTime.now().toUtc().toIso8601String();
      expect(await singleton.loadUser(), isTrue);
    }

    test('keeps the new dose time of a medication', () async {
      await signIn();
      final id = (await singleton.saveSchedule(
        'Levodopa',
        '1 tablet',
        'Everyday',
        doseTimes: '08:00',
      ))!;
      await sendEverything();
      await changeElsewhere('schedules', {
        'name': 'Levodopa',
        'details': '1 tablet',
        'days': 'Everyday',
        'times': '08:00,12:00',
      });
      // The person only changed the instructions.
      expect(
        await singleton.updateScheduleEntryById(
          id,
          'Levodopa',
          '2 tablets',
          'Everyday',
          doseTimes: '08:00',
          opened: ['Levodopa', '1 tablet', 'Everyday', '08:00'],
        ),
        isTrue,
      );
      expect(singleton.schedule.single, [
        'Levodopa',
        '2 tablets',
        'Everyday',
        '08:00,12:00',
      ]);
    });

    testWidgets('keeps the new severity of a symptom entry', (tester) async {
      late String id;
      await tester.runAsync(() async {
        await signIn();
        id = (await singleton.saveLog('09:00, 1 July 2026', 'Tremor', 'Mild'))!;
        await sendEverything();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: EditLogScreen(entryId: id),
        ),
      );
      await tester.runAsync(
        () => changeElsewhere('logs', {
          'time': '09:00, 1 July 2026',
          'symptom': 'Tremor',
          'severity': 'Severe',
        }),
      );
      await tester.enterText(find.byType(TextField), 'left hand');
      await tester.runAsync(() async {
        await tester.tap(find.text('Save changes'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      expect(singleton.log.single, [
        '09:00, 1 July 2026',
        'Tremor: left hand',
        'Severe',
      ]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 12));
    });
  });

  group('what another device recorded', () {
    final binding = WidgetsBinding.instance;

    void comeBack() {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
      }
    }

    int loads() => server.requests
        .where((request) => request.url.path == '/rest/v1/medication_events')
        .length;

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 400));

    /// Signs in with one medication, and lets another device record its dose
    /// of this morning.
    Future<void> takeADoseElsewhere() async {
      await signIn();
      await singleton.saveSchedule(
        'Levodopa',
        '',
        'Everyday',
        doseTimes: '08:00',
      );
      await sendEverything();
      final now = DateTime.now();
      final slot = DateTime(now.year, now.month, now.day, 8);
      server.rows['medication_events'] = [
        {
          'id': 'other-device',
          'schedule_id': singleton.scheduleIDs.single,
          'medication_name': 'Levodopa',
          'scheduled_at': slot.toUtc().toIso8601String(),
          'scheduled_local': slot.toIso8601String(),
          'taken_at': slot.toUtc().toIso8601String(),
          'status': 'taken',
          'client_updated_at': now.toUtc().toIso8601String(),
        },
      ];
      server.requests.clear();
    }

    void later(Duration duration) =>
        RecordSync.clock = () => DateTime.now().add(duration);

    // A touch of an earlier test still counts for a moment.
    setUp(() async {
      while (OpenWork.shared.isTouched) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    tearDown(() => RecordSync.clock = DateTime.now);

    test('appears when the person comes back to the app', () async {
      await takeADoseElsewhere();
      later(const Duration(minutes: 6));
      comeBack();
      await settle();
      expect(singleton.medicationEvents, hasLength(1));
    });

    test('is not asked for again within five minutes', () async {
      await takeADoseElsewhere();
      later(const Duration(minutes: 4));
      comeBack();
      await settle();
      expect(loads(), 0);
    });

    test('appears on a device that stays open, every 15 minutes', () async {
      Future<int> readsAfter(int minutes) async {
        server.requests.clear();
        later(Duration(minutes: minutes));
        singleton.refreshWhileOpen();
        await settle();
        return loads();
      }

      await takeADoseElsewhere();
      comeBack();
      await settle();
      expect(await readsAfter(14), 0);
      expect(await readsAfter(16), greaterThan(0));
      expect(singleton.medicationEvents, hasLength(1));
      expect(await readsAfter(30), 0);

      // An attempt that fails counts too.
      server.failing.add('medication_events');
      expect(await readsAfter(32), greaterThan(0));
      expect(await readsAfter(46), 0);
      server.failing.clear();

      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(await readsAfter(50), 0);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('is asked for by the clock on Home', (tester) async {
      await tester.runAsync(takeADoseElsewhere);
      later(const Duration(minutes: 16));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(body: HomeScreen()),
        ),
      );
      await tester.pump(const Duration(minutes: 1));
      // The timer of the clock is one of the test, and so is all that follows.
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(singleton.medicationEvents, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });

    test('is a report in place of a count that was read before it', () async {
      await signIn();
      MotionSessionRecord result({required bool isMeasured}) =>
          MotionSessionRecord.fromMotionCheck(
            id: 'exercise',
            exerciseId: 'seated_bilateral_lateral_arm_raise',
            exerciseTitle: 'Arm raise',
            completedAt: DateTime.utc(2026, 12, 30, 9),
            assessed: isMeasured,
            coverage: isMeasured ? 1 : 0,
            targetRepetitions: 5,
            completedRepetitions: 3,
            engineVersion: motionCoachEngineVersion,
            repetitions: <MotionSessionRep>[
              if (isMeasured)
                for (int index = 1; index <= 3; index += 1)
                  MotionSessionRep(
                    index: index,
                    side: 'both',
                    romDeg: 80,
                    romPctOfReference: 90,
                    tempoSeconds: 3,
                    overallScore: 84,
                  ),
            ],
          );
      Future<MotionSessionRecord> read({required bool isMeasured}) async {
        final record = result(isMeasured: isMeasured);
        server.rows['motion_sessions'] = [
          {
            'id': record.id,
            'record': record.toJson(),
            'completed_at': record.completedAt.toIso8601String(),
            'client_updated_at': DateTime.now().toUtc().toIso8601String(),
          },
        ];
        expect(await singleton.loadUser(), isTrue);
        return MotionSessionHistory.shared.entries.single;
      }

      expect((await read(isMeasured: false)).overallScore, isNull);
      expect((await read(isMeasured: true)).overallScore, 84);
      // The phone can have deleted the result meanwhile.
      server.rows.remove('motion_sessions');
      server.deletedResults.add('exercise');
      expect(await singleton.loadUser(), isTrue);
      expect(MotionSessionHistory.shared.entries, isEmpty);
    });

    test('is not downloaded again by a start shortly after', () async {
      await signIn();
      await sendEverything();
      expect(await singleton.loadUser(), isTrue);
      expect(singleton.isAccountFresh, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(RecordSync.loadedKey)!.first, adaId);

      later(const Duration(minutes: 6));
      expect(singleton.isAccountFresh, isFalse);
      RecordSync.clock = DateTime.now;
      await singleton.signOut();
      expect(singleton.isAccountFresh, isFalse);
      expect(prefs.containsKey(RecordSync.loadedKey), isFalse);
    });

    test('is not written a second time by "Back up now"', () async {
      await signIn();
      await sendEverything();
      final platform = SharedPreferencesStorePlatform.instance;
      final counter = _CountedWrites(platform);
      SharedPreferencesStorePlatform.instance = counter;
      addTearDown(() => SharedPreferencesStorePlatform.instance = platform);
      expect(await singleton.syncNow(), isTrue);
      expect(counter.of(RecordSync.localCacheKey), 1);
    });

    testWidgets('waits while a sheet is open', (tester) async {
      await tester.runAsync(takeADoseElsewhere);
      later(const Duration(minutes: 6));
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [OpenWork.shared.observer()],
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => const Text('When did you take it?'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        comeBack();
        await settle();
      });
      expect(loads(), 0);

      await tester.runAsync(() async {
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await Future<void>.delayed(OpenWork.settleTime * 2);
      });
      await tester.pumpAndSettle();
      expect(singleton.medicationEvents, hasLength(1));
    });

    testWidgets('does not change the lists under a finger', (tester) async {
      OpenWork.shared.watchTouch();
      await tester.runAsync(takeADoseElsewhere);
      later(const Duration(minutes: 6));
      final finger = await tester.startGesture(const Offset(10, 10));
      await tester.runAsync(() async {
        comeBack();
        await settle();
      });
      expect(loads(), greaterThan(0));
      expect(singleton.medicationEvents, isEmpty);

      await finger.up();
      await tester.runAsync(
        () => Future<void>.delayed(OpenWork.settleTime * 2),
      );
      expect(singleton.medicationEvents, hasLength(1));
    });

    testWidgets('waits for the end of a form that opened while it was on its '
        'way', (tester) async {
      await tester.runAsync(takeADoseElsewhere);
      later(const Duration(minutes: 6));
      server.hold('medication_events');
      await tester.runAsync(() async {
        comeBack();
        await settle();
      });
      expect(server.isHolding, isTrue);
      await tester.pumpWidget(const MaterialApp(home: EditLogScreen()));
      await tester.runAsync(() async {
        server.release();
        await settle();
      });
      expect(singleton.medicationEvents, isEmpty);

      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox());
        await settle();
      });
      expect(singleton.medicationEvents, hasLength(1));
    });
  });
}

class _CountedWrites extends FullStore {
  _CountedWrites(super.inner);

  final List<String> _keys = [];

  int of(String key) => _keys.where((other) => other.endsWith(key)).length;

  @override
  Future<bool> setValue(String type, String key, Object value) {
    _keys.add(key);
    return inner.setValue(type, key, value);
  }
}
