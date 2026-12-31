import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/services/saved_symptom.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stores.dart';

/// Several symptoms of one moment are saved and deleted with one write.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final singleton = Singleton();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await singleton.signOut();
    await singleton.createLocalOnlyUser(displayName: 'Janet');
  });

  const time = '09:15, 30 December 2026';
  final three = {
    'a': SymptomRow.of(time: time, symptom: 'Tremor: walk', severity: 'Mild'),
    'b': SymptomRow.of(time: time, symptom: 'Stiffness: walk', severity: ''),
    'c': SymptomRow.of(
      time: time,
      symptom: 'Tiredness: walk',
      severity: 'Worse than usual',
    ),
  };

  /// The titles and severities of each moment, the newest first.
  List<List<(String, String)>> moments() => [
    for (final moment in groupByTime(singleton.readSymptoms()))
      [for (final entry in moment.entries) (entry.title, entry.severity.label)],
  ];
  final together = [
    [
      ('Tremor', 'Mild'),
      ('Stiffness', 'Not rated'),
      ('Tiredness', '“Worse than usual”'),
    ],
  ].toString();

  test('are one moment, and a retry adds none', () async {
    expect(await singleton.saveLogs(three), isTrue);
    expect(await singleton.saveLogs(three), isTrue);
    expect(singleton.log, hasLength(3));
    expect(singleton.pendingMutationCount, 3);
    expect(moments().toString(), together);
  });

  test('are saved all or not at all, and a retry then saves them', () async {
    final usual = FullStore.current;
    FullStore.install(refused: 'pending_mutations');
    expect(await singleton.saveLogs(three), isFalse);
    expect(singleton.log, isEmpty);
    expect(singleton.pendingMutationCount, 0);

    FullStore.current = usual;
    expect(await singleton.saveLogs(three), isTrue);
    expect(moments().toString(), together);
  });

  test('can be changed and deleted one by one', () async {
    await singleton.saveLogs(three);
    expect(
      await singleton.saveLogs({
        'a': SymptomRow.of(
          time: time,
          symptom: 'Tremor: walk',
          severity: 'Severe',
        ),
      }),
      isTrue,
    );
    expect(await singleton.deleteLogById('b'), isTrue);
    expect(
      moments().toString(),
      [
        [('Tremor', 'Severe'), ('Tiredness', '“Worse than usual”')],
      ].toString(),
    );
    expect(singleton.findSymptom('b'), isNull);
    expect(singleton.findSymptom('a')!.note, 'walk');
  });

  test('are deleted together, all or none', () async {
    await singleton.saveLogs(three);
    final usual = FullStore.current;
    FullStore.install(refused: 'pending_mutations');
    expect(await singleton.deleteLogs(three.keys.toSet()), isFalse);
    expect(moments().toString(), together);

    FullStore.current = usual;
    await singleton.deleteLogById('c');
    expect(await singleton.deleteLogs(three.keys.toSet()), isTrue);
    expect(singleton.log, isEmpty);
    expect(singleton.logIDs, isEmpty);
    expect(await singleton.deleteLogs(three.keys.toSet()), isFalse);
  });

  test('stay together in a backup', () async {
    await singleton.saveLogs(three);
    final file = await singleton.exportBackupJson();
    await singleton.signOut();
    await singleton.createLocalOnlyUser(displayName: 'Janet');
    expect(singleton.log, isEmpty);
    expect(await singleton.importBackupJson(file), isTrue);
    expect(moments().toString(), together);
  });
}
