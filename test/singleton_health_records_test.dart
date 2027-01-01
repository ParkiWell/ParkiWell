import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/record_rows.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Characterization tests for the health-record CRUD paths in [Singleton].
///
/// The log/schedule model is positional string lists with parallel ID
/// arrays; these tests pin the alignment invariants so the planned typed
/// model migration has a safety net.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
  });

  group('symptom log CRUD', () {
    test(
      'saveLog keeps entries sorted newest-first with aligned ids',
      () async {
        await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');
        await singleton.saveLog('09:30, 3 July 2026', 'Stiffness', '2');
        await singleton.saveLog('07:15, 2 July 2026', 'Fatigue', '4');

        expect(singleton.log.length, 3);
        expect(singleton.logIDs.length, 3);
        expect(singleton.log[0][1], 'Stiffness');
        expect(singleton.log[1][1], 'Fatigue');
        expect(singleton.log[2][1], 'Tremor');
        expect(singleton.logIDs.toSet().length, 3);
      },
    );

    test('deleteLogById removes the entry and its id together', () async {
      await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');
      await singleton.saveLog('09:30, 3 July 2026', 'Stiffness', '2');
      final removedId = singleton.logIDs[0];
      final keptId = singleton.logIDs[1];

      final deleted = await singleton.deleteLogById(removedId);

      expect(deleted, isTrue);
      expect(singleton.log.length, 1);
      expect(singleton.logIDs, [keptId]);
      expect(singleton.logIDs, isNot(contains(removedId)));
      expect(singleton.log[0][1], 'Tremor');
    });

    test('saveLogs keeps the id of a changed entry and re-sorts', () async {
      await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');
      await singleton.saveLog('09:30, 3 July 2026', 'Stiffness', '2');
      final tremorIndex = singleton.log.indexWhere((e) => e[1] == 'Tremor');
      final tremorId = singleton.logIDs[tremorIndex];

      final updated = await singleton.saveLogs({
        tremorId: SymptomRow.of(
          time: '10:00, 4 July 2026',
          symptom: 'Tremor',
          severity: '5',
        ),
      });

      expect(updated, isTrue);
      final newIndex = singleton.log.indexWhere((e) => e[1] == 'Tremor');
      expect(newIndex, 0, reason: 'newest entry sorts first');
      expect(singleton.logIDs[newIndex], tremorId);
      expect(singleton.log[newIndex][2], '5');
    });

    test(
      'unparseable timestamps sort to the tail but are never dropped',
      () async {
        await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');
        await singleton.saveLog('not a real date', 'Mystery', '1');
        await singleton.saveLog('09:30, 3 July 2026', 'Stiffness', '2');

        expect(
          singleton.log.length,
          3,
          reason: 'bad dates must not be dropped',
        );
        expect(singleton.log.last[1], 'Mystery');
        expect(singleton.logIDs.length, 3);
      },
    );

    test('deleteLogById with an unknown id is a safe no-op', () async {
      await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');

      expect(await singleton.deleteLogById('missing-id'), isFalse);
      expect(await singleton.deleteLogById(''), isFalse);
      expect(singleton.log.length, 1);
    });

    test(
      'deleteLogById survives a re-sort between capture and commit',
      () async {
        // The exact race the ID-addressed API exists for: identity captured,
        // list order changes, and the delete must still hit the right record.
        await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');
        final tremorId = singleton.logIDs.first;
        await singleton.saveLog('09:30, 3 July 2026', 'Stiffness', '2');
        expect(singleton.logIDs.first, isNot(tremorId));

        expect(await singleton.deleteLogById(tremorId), isTrue);
        expect(singleton.log.single[1], 'Stiffness');
      },
    );
  });

  testWidgets('sorting the entries draws no screen', (tester) async {
    singleton.log.addAll([
      ['08:00, 1 July 2026', 'Tremor', 'Mild'],
      ['09:30, 3 July 2026', 'Stiffness', 'Mild'],
    ]);
    singleton.logIDs.addAll(['a', 'b']);
    var told = 0;
    void count() => told += 1;
    singleton.addListener(count);
    addTearDown(() => singleton.removeListener(count));

    singleton.sortTime();
    await tester.pump();
    expect(singleton.logIDs, ['b', 'a']);
    expect(told, 0, reason: 'The save tells the screens after it is stored.');
  });

  test(
    'entries of one minute keep their order, and unreadable ones go last',
    () {
      singleton.log.add(['some day', 'Pain', 'Mild']);
      singleton.logIDs.add('unreadable');
      for (var i = 0; i < 60; i++) {
        singleton.log.add(['09:00, 1 July 2026', 'Tremor', 'Mild']);
        singleton.logIDs.add('$i');
      }
      singleton.sortTime();
      expect(singleton.logIDs, [
        for (var i = 0; i < 60; i++) '$i',
        'unreadable',
      ]);
    },
  );

  group('two changes at the same time', () {
    setUp(() {
      for (final (index, name) in ['A', 'B', 'C'].indexed) {
        singleton.log.add(['09:00, ${3 - index} July 2026', name, '3']);
        singleton.logIDs.add(name.toLowerCase());
      }
    });

    test('two deletions remove the two entries they name', () async {
      await Future.wait([
        singleton.deleteLogById('a'),
        singleton.deleteLogById('b'),
      ]);
      expect(singleton.logIDs, ['c']);
      expect(singleton.log.single[1], 'C');
    });

    test('an edit reaches its entry while another is deleted', () async {
      await Future.wait([
        singleton.deleteLogById('a'),
        singleton.saveLogs({
          'b': SymptomRow.of(
            time: '09:00, 2 July 2026',
            symptom: 'B2',
            severity: '5',
          ),
        }),
      ]);
      expect(singleton.logIDs, ['b', 'c']);
      expect([for (final row in singleton.log) row[1]], ['B2', 'C']);
    });
  });

  group('medication schedule CRUD', () {
    test('saveSchedule appends aligned entry and id', () async {
      await singleton.saveSchedule('Levodopa', '100mg', 'Everyday');

      final row = MedicationRow(singleton.schedule.single);
      expect(
        (row.name, row.details, row.days),
        ('Levodopa', '100mg', 'Everyday'),
      );
      expect(row.startsAt, isNotNull);
      expect(singleton.scheduleIDs.single, isNotEmpty);
    });

    test('per-dose times survive save and backup round-trip', () async {
      await singleton.saveSchedule(
        'Levodopa',
        '100mg',
        'Everyday',
        doseTimes: '08:00,13:00,18:00',
      );

      final saved = [...singleton.schedule.single];
      expect(MedicationRow(saved).times, '08:00,13:00,18:00');

      final backup = await singleton.exportBackupJson();
      final id = singleton.scheduleIDs.single;
      singleton.schedule.clear();
      singleton.scheduleIDs.clear();
      expect(await singleton.importBackupJson(backup), isTrue);
      // A restore also brings back what earlier tests left in the queue.
      final row = singleton.schedule[singleton.scheduleIDs.indexOf(id)];
      expect(row, saved);
    });

    test('updateScheduleEntryById rewrites in place, stable id', () async {
      await singleton.saveSchedule('Levodopa', '100mg', 'Everyday');
      await singleton.saveSchedule('Amantadine', '50mg', 'Every Monday');
      final id = singleton.scheduleIDs[1];

      final updated = await singleton.updateScheduleEntryById(
        id,
        'Amantadine',
        '100mg',
        'Every Monday, Friday',
      );

      expect(updated, isTrue);
      expect(singleton.schedule[1].take(3), [
        'Amantadine',
        '100mg',
        'Every Monday, Friday',
      ]);
      expect(singleton.scheduleIDs[1], id);
    });

    test('deleteScheduleEntryById removes the matching id', () async {
      await singleton.saveSchedule('Levodopa', '100mg', 'Everyday');
      await singleton.saveSchedule('Amantadine', '50mg', 'Every Monday');
      final removedId = singleton.scheduleIDs[0];
      final keptId = singleton.scheduleIDs[1];

      expect(await singleton.deleteScheduleEntryById(removedId), isTrue);
      expect(singleton.schedule.single[0], 'Amantadine');
      expect(singleton.scheduleIDs.single, keptId);
    });
  });

  group('backup round-trip', () {
    test('export and import preserve logs and schedules', () async {
      await singleton.saveLog('08:00, 1 July 2026', 'Tremor', '3');
      await singleton.saveSchedule('Levodopa', '100mg', 'Everyday');

      final backup = await singleton.exportBackupJson();
      final entry = singleton.logIDs.single;
      final medication = singleton.scheduleIDs.single;

      singleton.log.clear();
      singleton.logIDs.clear();
      singleton.schedule.clear();
      singleton.scheduleIDs.clear();

      expect(await singleton.importBackupJson(backup), isTrue);
      expect(singleton.log[singleton.logIDs.indexOf(entry)][1], 'Tremor');
      expect(
        singleton.schedule[singleton.scheduleIDs.indexOf(medication)][0],
        'Levodopa',
      );
      expect(singleton.logIDs.length, singleton.log.length);
    });
  });
}
