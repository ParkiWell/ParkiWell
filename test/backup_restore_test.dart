import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/restore_guard.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// A restore reaches every store on the device or none, for a guest.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final store = _Store();
  SharedPreferencesStorePlatform.instance = store;
  final singleton = Singleton();
  final motion = MotionSessionHistory.shared;
  final symptoms = CustomSymptomStore.shared;

  const keys = [
    'parkiwell_local_cache_v1',
    'parkiwell_pending_mutations_v1',
    'parkiwell_custom_symptoms_v2',
    'parkiwell_motion_session_history_v1',
  ];
  Map<String, Object?> stored(Map<String, Object> values) => {
    for (final key in keys) key: values['flutter.$key'],
  };

  Future<void> prepare() async {
    SharedPreferencesStorePlatform.instance = store;
    store
      ..failAt = null
      ..failFrom = null;
    await singleton.signOut();
    await singleton.createLocalOnlyUser(displayName: 'Janet');
    await singleton.saveLog('08:00, 1 March 2026', 'Tremor', 'Mild');
    await singleton.saveSchedule(
      'Levodopa',
      '',
      'Everyday',
      doseTimes: '08:00',
    );
    await symptoms.add('Hand cramps');
    await motion.mergeFromCloud([_result('m-here', 1)]);
  }

  setUp(prepare);

  /// A file with one new record of each kind.
  BackupContents file() => parseBackup(
    jsonEncode({
      'backup_version': 1,
      'exported_at': '2026-12-01T10:00:00.000',
      'snapshot': {
        'version': 1,
        'cached_at': '2026-12-01T10:00:00.000',
        'profile': {'name': 'Someone', 'age': 71},
        'recovery_progress': {
          'weekly_speech_goal': 2,
          'weekly_physical_goal': 6,
          'sessions': [
            {
              'id': 's-new',
              'type': 'physical',
              'video_id': 'AZV3_NfcpVs',
              'title': '',
              'completed_at': '2026-06-20T09:00:00.000',
            },
          ],
        },
        'logs': [
          {
            'id': 'l-new',
            'time': '09:00, 2 March 2026',
            'symptom': 'Dizziness: on the stairs',
            'severity': 'Severe',
          },
        ],
        'schedules': [
          {
            'id': 'p-new',
            'name': 'Amantadine',
            'details': '',
            'days': 'Everyday',
          },
        ],
        'medication_events': [
          {
            'id': 'd-new',
            'schedule_id': 'p-new',
            'medication_name': 'Amantadine',
            'scheduled_at': '2026-07-20T12:00:00.000Z',
            'taken_at': null,
            'status': 'skipped',
          },
        ],
      },
      'motion_sessions': [_result('m-new', 2).toJson()],
      'custom_symptoms': ['Dizziness'],
    }),
  );

  String memory() => jsonEncode([
    singleton.name,
    singleton.age,
    singleton.weeklyPhysicalExerciseGoal,
    singleton.log,
    singleton.logIDs,
    singleton.schedule,
    singleton.scheduleIDs,
    singleton.medicationEvents,
    singleton.recoverySessions,
    [for (final entry in motion.entries) entry.id],
    symptoms.names,
  ]);

  test('adds one of each kind and keeps the rest', () async {
    final before = memory();
    final preview = await singleton.previewRestore(file());
    expect(memory(), before, reason: 'A preview changes nothing.');
    final plan = await singleton.restoreBackup(preview);

    expect(plan!.addedRecords, 5);
    expect(singleton.name, 'Janet');
    expect(singleton.age, 71);
    expect(singleton.weeklyPhysicalExerciseGoal, 6);
    expect(singleton.logIDs, contains('l-new'));
    expect(singleton.log.map((entry) => entry[1]), [
      'Dizziness: on the stairs',
      'Tremor',
    ]);
    expect(singleton.schedule.map((entry) => entry[0]), [
      'Levodopa',
      'Amantadine',
    ]);
    expect(singleton.medicationEvents.single['schedule_id'], 'p-new');
    // An early record without a title gets the one of its video.
    expect(singleton.recoverySessions.single['title'], "Sit 'n' Fit Workout");
    expect(motion.entries.map((entry) => entry.id), ['m-new', 'm-here']);
    expect(symptoms.names, ['Hand cramps', 'Dizziness']);
    // An account created later receives the records through the queue.
    expect(singleton.pendingMutationCount, 6);
    expect(store.values.keys.where((key) => key.contains('undo')), isEmpty);

    // A second restore of the same file finds nothing new.
    final again = await singleton.previewRestore(file());
    expect(again.plan.changesAnything, isFalse);
  });

  test('the dates of a medication survive a backup and a restore', () async {
    final id = singleton.scheduleIDs.single;
    final now = DateTime.now().add(const Duration(days: 3));
    await singleton.updateScheduleEntryById(
      id,
      'Levodopa',
      '',
      'Everyday',
      doseTimes: '09:00',
      now: now,
    );
    await singleton.stopMedication(id, now: now);
    final row = MedicationRow(singleton.schedule.single);
    expect(row.earlier, hasLength(1));
    expect(row.endsAt, now);

    final file = parseBackup(await singleton.exportBackupJson());
    await singleton.deleteScheduleEntryById(id);
    final preview = await singleton.previewRestore(file);
    expect(await singleton.restoreBackup(preview), isNotNull);
    expect(singleton.schedule.single, row);

    // The next launch reads the same from the device.
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    await singleton.initialize();
    expect(singleton.schedule.single, row);
  });

  test('a write that fails at any step changes nothing', () async {
    var refusals = 0;
    for (var step = 0; ; step += 1) {
      await prepare();
      final preview = await singleton.previewRestore(file());
      final before = memory();
      final pending = singleton.pendingMutationCount;
      final values = stored(store.values);
      store
        ..writes = 0
        ..failAt = step;
      final plan = await singleton.restoreBackup(preview);
      final failed = store.writes > step;
      store.failAt = null;
      if (plan != null) {
        // Some steps only remove what is not needed anymore, and may fail.
        expect(singleton.log, hasLength(2), reason: 'step $step');
        if (failed) continue;
        break;
      }
      refusals += 1;
      expect(memory(), before, reason: 'step $step');
      expect(singleton.pendingMutationCount, pending, reason: 'step $step');
      expect(stored(store.values), values, reason: 'step $step');
      expect(
        store.values.containsKey('flutter.${RestoreGuard.markerKey}'),
        isFalse,
        reason: 'step $step',
      );
    }
    // Four copies, the marker, four stores, and the removal of the marker.
    expect(refusals, 10);
  });

  for (final isRestarted in [true, false]) {
    test(
      'a device that stays full keeps the old records'
      '${isRestarted ? ' for the next launch' : ' and later entries'}',
      () async {
        final prefs = await SharedPreferences.getInstance();
        for (var step = 0; step < 10; step += 1) {
          await prepare();
          final preview = await singleton.previewRestore(file());
          final before = memory();
          final values = stored(store.values);
          store
            ..writes = 0
            ..failFrom = step;
          expect(await singleton.restoreBackup(preview), isNull);
          expect(memory(), before, reason: 'step $step');
          store.failFrom = null;

          if (isRestarted) {
            await prefs.reload();
            await RestoreGuard(prefs).rollBack();
            expect(stored(store.values), values, reason: 'step $step');
            continue;
          }
          // An older copy must not replace this entry at a later launch.
          await singleton.saveLog('09:00, 1 March 2026', 'Sleep', 'Mild');
          expect(
            store.values.containsKey('flutter.${RestoreGuard.markerKey}'),
            isFalse,
            reason: 'step $step',
          );
          final cache = await EncryptedCacheStore().open(
            store.values['flutter.${keys.first}']! as String,
          );
          expect(cache, contains('Sleep'));
          expect(cache, isNot(contains('l-new')), reason: 'step $step');
        }
      },
    );
  }

  test('an app that stops at any step has the old or the new '
      'records', () async {
    final preview = await singleton.previewRestore(file());
    final old = stored(store.values);
    store.history.clear();
    expect(await singleton.restoreBackup(preview), isNotNull);
    final states = [...store.history];
    const markerKey = 'flutter.${RestoreGuard.markerKey}';
    final complete = stored(
      states.lastWhere((state) => state.containsKey(markerKey)),
    );

    var rolledBack = 0;
    for (final state in states) {
      SharedPreferences.setMockInitialValues({
        for (final MapEntry(:key, :value) in state.entries)
          key.replaceFirst('flutter.', ''): value,
      });
      final prefs = await SharedPreferences.getInstance();
      final wasUnfinished = await RestoreGuard(prefs).rollBack();
      final result = {for (final key in keys) key: prefs.getString(key)};
      if (wasUnfinished) rolledBack += 1;
      if (wasUnfinished) {
        expect(result, old);
      } else {
        expect([old, complete], contains(equals(result)));
      }
      expect(prefs.getKeys().where((key) => key.contains('undo')), isEmpty);
    }
    expect(rolledBack, greaterThanOrEqualTo(4));
  });

  test('a record deleted before comes back, also in the queue', () async {
    final backup = await singleton.exportBackupJson();
    final id = singleton.logIDs.single;
    await singleton.deleteLogById(id);
    await singleton.deleteMotionSession('m-here');
    expect(singleton.log, isEmpty);

    expect(await singleton.importBackupJson(backup), isTrue);
    expect(singleton.logIDs, [id]);
    expect(motion.byId('m-here'), isNotNull);
    expect(singleton.pendingMutationCount, 2);
  });

  test('an export restores everything on a new device', () async {
    await singleton.recordPhysicalExerciseSession('AZV3_NfcpVs');
    await symptoms.add('Old name');
    await symptoms.remove('Old name');
    unawaited(singleton.setTherapyGoals(weeklySpeech: 1, weeklyPhysical: 7));
    final backup = await singleton.exportBackupJson();
    final before = memory();

    await singleton.signOut();
    await singleton.createLocalOnlyUser();
    expect(await singleton.importBackupJson(backup), isTrue);
    expect(jsonDecode(memory()), jsonDecode(before));
    expect(symptoms.known, contains('Old name'));
  });

  test('an export says what it covers and leaves the photo path '
      'out', () async {
    singleton.image = '/private/avatars/photo.jpg';
    final backup =
        jsonDecode(await singleton.exportBackupJson()) as Map<String, dynamic>;
    singleton.image = 'images/711128.png';
    expect(backup['backup_version'], 2);
    expect(backup['history_complete'], isTrue);
    expect(backup['record_counts'], {
      'symptoms': 1,
      'medications': 1,
      'doses': 0,
      'practice': 0,
      'motion': 1,
    });
    expect(jsonEncode(backup), isNot(contains('avatars')));
  });

  test('a record saved during a restore is kept', () async {
    final preview = await singleton.previewRestore(file());
    final results = await Future.wait<Object?>([
      singleton.restoreBackup(preview),
      singleton.saveLog('10:00, 3 March 2026', 'Sleep', 'Mild'),
    ]);
    expect(results.first, isNotNull);
    expect(singleton.log, hasLength(3));
    final opened = await EncryptedCacheStore().open(
      store.values['flutter.parkiwell_local_cache_v1']! as String,
    );
    expect((jsonDecode(opened!) as Map)['logs'], hasLength(3));
  });

  test('a motion result that cannot be decoded is counted', () async {
    final contents = parseBackup(
      jsonEncode({
        'backup_version': 1,
        'exported_at': '2026-12-01T10:00:00.000',
        'snapshot': {
          'version': 1,
          'profile': <String, Object?>{},
          'logs': <Object?>[],
          'schedules': <Object?>[],
        },
        'motion_sessions': [
          {
            ..._result('bad', 1).toJson(),
            'steps': [
              {
                'exercise_id': 'x',
                'assessed': true,
                'completed_repetitions': 1,
                'target_repetitions': 1,
                'repetitions': 'text',
              },
            ],
          },
        ],
      }),
    );
    final preview = await singleton.previewRestore(contents);
    expect(preview.plan.counts[RecordKind.motion]!.unreadable, 1);
    expect(preview.plan.changesAnything, isFalse);
  });
}

MotionSessionRecord _result(String id, int day) => MotionSessionRecord(
  id: id,
  completedAt: DateTime(2026, 8, day),
  routineId: 'arm-raise',
  routineName: 'Arm raise',
  engineVersion: '1',
  overallScore: 80,
  assessedSteps: 1,
  totalSteps: 1,
  strengths: const [],
  focusAreas: const [],
  steps: const [],
);

/// The storage of the device. It can refuse one write, and it remembers each
/// state it was in.
class _Store extends SharedPreferencesStorePlatform {
  final Map<String, Object> values = {};
  final List<Map<String, Object>> history = [];
  int writes = 0;
  int? failAt;

  /// The device is full from this write on.
  int? failFrom;

  bool _write(void Function() change) {
    final step = writes++;
    if (step == failAt || (failFrom != null && step >= failFrom!)) return false;
    change();
    history.add({...values});
    return true;
  }

  @override
  Future<bool> setValue(String type, String key, Object value) async =>
      _write(() => values[key] = value);
  @override
  Future<bool> remove(String key) async => _write(() => values.remove(key));
  @override
  Future<bool> clear() async => _write(values.clear);
  @override
  Future<Map<String, Object>> getAll() async => {...values};
}
