import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'account_fixture.dart' show FullStore;

/// What every save of a record has in common.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final singleton = Singleton();

  setUpAll(singleton.createLocalOnlyUser);

  setUp(() {
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule = [
      ['Levodopa', '', 'Everyday', '08:00'],
    ];
    singleton.scheduleIDs = ['levodopa'];
    singleton.medicationEvents.clear();
    singleton.recoverySessions.clear();
  });

  const video = 'AZV3_NfcpVs';
  final slot = DateTime(2026, 12, 29, 8);
  final saves = <String, Future<Object?> Function()>{
    'a symptom entry': () =>
        singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild'),
    'a medication': () => singleton.saveSchedule('Amantadine', '', 'Everyday'),
    'a dose': () => singleton.recordDose(
      'levodopa',
      mark: DoseMark.taken,
      now: slot,
      slot: slot,
    ),
    'a practice video': () => singleton.recordPhysicalExerciseSession(video),
    'a Motion Coach exercise': () => singleton.recordMotionCoachSession(
      routineId: 'arm_raise',
      title: 'Arm raises',
    ),
    'weekly goals': () =>
        singleton.setTherapyGoals(weeklySpeech: 2, weeklyPhysical: 3),
  };

  for (final MapEntry(key: what, value: save) in saves.entries) {
    testWidgets('saving $what draws the screens once', (tester) async {
      var draws = 0;
      void count() => draws += 1;
      await tester.pumpWidget(const SizedBox());
      singleton.addListener(count);
      addTearDown(() => singleton.removeListener(count));
      await tester.runAsync(save);
      await tester.pump();
      expect(draws, 1);
    });
  }

  test('a new record comes back with its id', () async {
    final log = await singleton.saveLog('10:00, 2 July 2026', 'Sleep', 'Mild');
    expect(singleton.logIDs, [log]);
    final medication = await singleton.saveSchedule(
      'Amantadine',
      '',
      'Everyday',
    );
    expect(singleton.scheduleIDs, ['levodopa', medication]);
    final first = await singleton.recordPhysicalExerciseSession(video);
    final second = await singleton.recordPhysicalExerciseSession(video);
    expect((first!.count, second!.count), (1, 2));
    expect(singleton.recoverySessions.map((session) => session['id']), [
      first.id,
      second.id,
    ]);
    expect(await singleton.recordPhysicalExerciseSession('no video'), isNull);
  });

  test('goals that the device does not store go back', () async {
    await singleton.setTherapyGoals(weeklySpeech: 2, weeklyPhysical: 3);
    final store = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = FullStore(store);
    expect(
      await singleton.setTherapyGoals(weeklySpeech: 5, weeklyPhysical: 6),
      isFalse,
    );
    expect(singleton.weeklySpeechExerciseGoal, 2);
    expect(singleton.weeklyPhysicalExerciseGoal, 3);

    SharedPreferencesStorePlatform.instance = store;
    expect(
      await singleton.setTherapyGoals(weeklySpeech: 5, weeklyPhysical: 6),
      isTrue,
    );
    expect(singleton.weeklySpeechExerciseGoal, 5);
  });
}
