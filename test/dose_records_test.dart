import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/earlier_dose_sheet.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/home/dose_recorder.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The interface has the in-memory store that a failing one can extend.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// A device whose storage refuses to write keys that contain [refused].
class _FullStore extends InMemorySharedPreferencesStore {
  _FullStore(this.refused) : super.empty();

  String refused;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      key.contains(refused)
      ? throw StateError('The storage is full')
      : super.setValue(valueType, key, value);
}

/// The rules for recording, correcting, clearing, and undoing a dose.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton store;
  late DoseRecorder recorder;

  // A Wednesday.
  DateTime at(int hour, [int minute = 0, int day = 23]) =>
      DateTime(2026, 12, day, hour, minute);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = Singleton();
    store.schedule.clear();
    store.scheduleIDs.clear();
    store.medicationEvents.clear();
    recorder = DoseRecorder(settle: Duration.zero);
  });
  tearDown(() => recorder.dispose());

  void addMedication(String id, [String times = '', String name = '']) {
    store.schedule.add([
      name.isEmpty ? id : name,
      '',
      'Everyday',
      if (times.isNotEmpty) times,
    ]);
    store.scheduleIDs.add(id);
  }

  List<PlannedDose> dosesAt(DateTime now) => MedicationDay.of(store, now).doses;

  DateTime? time(Map<String, dynamic> event, String field) =>
      DateTime.tryParse('${event[field]}')?.toLocal();

  /// Status, scheduled time, and time taken of each event.
  List<(Object?, DateTime?, DateTime?)> stored() => [
    for (final event in store.medicationEvents)
      (event['status'], time(event, 'scheduled_at'), time(event, 'taken_at')),
  ];

  group('recording', () {
    test('a scheduled dose keeps its time and gets the time taken', () async {
      addMedication('Levodopa', '08:00');
      final report = await recorder.save(
        dosesAt(at(9)),
        DoseMark.taken,
        now: at(9, 15),
      );
      expect(report!.isComplete, isTrue);
      expect(stored(), [('taken', at(8), at(9, 15))]);
      expect(
        store.medicationEvents.single.keys.toSet(),
        {
          'id',
          'schedule_id',
          'medication_name',
          'scheduled_at',
          'taken_at',
          'status',
          'scheduled_local',
          'client_updated_at',
        },
        reason: 'The account stores these fields and ignores others.',
      );
    });

    test('a second answer to the same open dose adds nothing', () async {
      addMedication('Levodopa', '08:00');
      final open = dosesAt(at(9));
      await recorder.save(open, DoseMark.taken, now: at(9));
      final again = await recorder.save(open, DoseMark.skipped, now: at(9, 30));
      expect(again!.refused.keys, [DoseResult.alreadyRecorded]);
      expect(again.receipt, isNull);
      expect(stored(), [('taken', at(8), at(9))]);
    });

    test('two taps at once make one record, from any screen', () async {
      addMedication('Vitamin D');
      final open = dosesAt(at(9));
      final other = DoseRecorder();
      addTearDown(other.dispose);
      final reports = await Future.wait([
        recorder.save(open, DoseMark.taken, now: at(9)),
        recorder.save(open, DoseMark.taken, now: at(9)),
        other.save(open, DoseMark.taken, now: at(9)),
      ]);
      expect(store.medicationEvents, hasLength(1));
      expect(reports[1], isNull);
      expect(reports[2]!.refused, isNotEmpty);
    });

    test('an answer keeps the recorder closed until it has settled', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '09:00');
      final slow = DoseRecorder(settle: const Duration(milliseconds: 60));
      addTearDown(slow.dispose);
      final [first, second] = dosesAt(at(9));

      await slow.save([first], DoseMark.taken, now: at(9));
      expect(slow.isSettling, isTrue);
      expect(await slow.save([second], DoseMark.taken, now: at(9)), isNull);
      expect(store.medicationEvents, hasLength(1));

      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(slow.isSettling, isFalse);
      expect(await slow.save([second], DoseMark.taken, now: at(9)), isNotNull);
      expect(store.medicationEvents, hasLength(2));
    });

    test('Undo and a refused answer open the recorder at once', () async {
      addMedication('Levodopa', '08:00');
      final slow = DoseRecorder();
      addTearDown(slow.dispose);
      await slow.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      expect((await slow.undoLast())!.isComplete, isTrue);
      expect(slow.isSettling, isFalse);

      final refused = await slow.save(
        dosesAt(at(9)),
        DoseMark.taken,
        now: at(9),
        takenAt: at(10),
      );
      expect(refused!.refused.keys, [DoseResult.futureTime]);
      expect(slow.isSettling, isFalse);
    });

    test('one more dose outside the schedule is a separate record', () async {
      addMedication('Vitamin D');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      const another = PlannedDose(scheduleId: 'Vitamin D', name: 'Vitamin D');

      final tooSoon = await recorder.save(
        [another],
        DoseMark.taken,
        now: at(9, 5),
      );
      expect(tooSoon!.refused.keys, [DoseResult.recordedNearby]);
      expect(tooSoon.refusal, contains('within 10 minutes'));

      final later = await recorder.save(
        [another],
        DoseMark.taken,
        now: at(14),
        takenAt: at(13),
      );
      expect(later!.isComplete, isTrue);
      expect([for (final item in stored()) item.$3], [at(9), at(13)]);
      expect(dosesAt(at(14)), hasLength(2));
    });

    test('an unscheduled dose does not answer a scheduled one', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(
        const [PlannedDose(scheduleId: 'Levodopa', name: 'Levodopa')],
        DoseMark.taken,
        now: at(9),
        takenAt: at(8),
      );
      final doses = dosesAt(at(9));
      expect(doses, hasLength(2));
      expect(doses.where((dose) => dose.isOpen).single.slot, at(8));
      expect(doses.singleWhere((dose) => !dose.isOpen).slot, isNull);
    });

    test('a time in the future is refused', () async {
      addMedication('Levodopa', '08:00');
      final report = await recorder.save(
        dosesAt(at(7)),
        DoseMark.taken,
        now: at(7),
        takenAt: at(7, 1),
      );
      expect(report!.refused.keys, [DoseResult.futureTime]);
      expect(store.medicationEvents, isEmpty);
    });

    test('a group names what was and what was not saved', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '08:00');
      final both = dosesAt(at(9));
      store.schedule.removeLast();
      store.scheduleIDs.removeLast();

      final report = await recorder.save(both, DoseMark.taken, now: at(9));
      expect(report!.isComplete, isFalse);
      expect(report.receipt!.names, 'Levodopa');
      expect(
        report.refusal,
        "Rasagiline wasn't changed because the record is no longer available.",
      );
      expect(store.medicationEvents, hasLength(1));
    });
  });

  group('storage that fails', () {
    test('keeps every record and schedule as it was', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '08:00');
      final open = dosesAt(at(9));
      await recorder.save([open.first], DoseMark.taken, now: at(9));
      final before = stored();
      final receipt = recorder.receipt!;
      final pending = store.pendingMutationCount;

      SharedPreferencesStorePlatform.instance = _FullStore('mutations');
      final changed = await recorder.save(
        [dosesAt(at(10)).first],
        DoseMark.skipped,
        now: at(10),
      );
      final added = await recorder.save(
        [open.last],
        DoseMark.taken,
        now: at(10),
      );
      final (undone, retry) = await undoDoses(receipt);
      for (final report in [changed!, added!, undone]) {
        expect(report.refused.keys, [DoseResult.notSaved]);
      }
      expect(added.refusal, contains('Rasagiline'));
      expect(retry, isNotNull);
      expect(stored(), before);
      expect(dosesAt(at(10)).last.isOpen, isTrue);

      expect(await store.deleteScheduleEntryById('Levodopa'), isFalse);
      expect(
        await store.updateScheduleEntryById(
          'Rasagiline',
          'New',
          '',
          'Everyday',
        ),
        isFalse,
      );
      expect(await store.saveSchedule('Another', '', 'Everyday'), isFalse);
      expect(
        [for (final row in store.schedule) row.first],
        ['Levodopa', 'Rasagiline'],
      );
      expect(store.pendingMutationCount, pending);

      // The same answer is accepted once there is room again.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect((await undoDoses(retry!)).$1.isComplete, isTrue);
      expect(dosesAt(at(10)).first.isOpen, isTrue);
    });

    test('a failed cache leaves the change in the queue and says so', () async {
      addMedication('Levodopa', '08:00');
      final pending = store.pendingMutationCount;
      SharedPreferencesStorePlatform.instance = _FullStore('local_cache');
      final report = await recorder.save(
        dosesAt(at(9)),
        DoseMark.taken,
        now: at(9),
      );
      expect(report!.isComplete, isTrue);
      expect(stored(), [('taken', at(8), at(9))]);
      expect(store.pendingMutationCount, pending + 1);
      expect(store.localPersistenceFailed, isTrue);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      await recorder.undoLast();
      expect(store.localPersistenceFailed, isFalse);
    });
  });

  group('after a trip', () {
    /// A dose of 8:00 AM that was recorded [hours] to the west of here.
    void addFromAfar(int hours) {
      addMedication('Levodopa', '08:00');
      final moment = at(8).add(Duration(hours: hours)).toUtc();
      store.medicationEvents.add({
        'id': 'x',
        'schedule_id': 'Levodopa',
        'medication_name': 'Levodopa',
        'scheduled_at': moment.toIso8601String(),
        'scheduled_local': '2026-12-23T08:00:00.000',
        'taken_at': moment.add(const Duration(minutes: 4)).toIso8601String(),
        'status': 'taken',
        'client_updated_at': '2026-12-23T00:00:00.000Z',
      });
    }

    for (final hours in [3, -3]) {
      test('$hours hours, a recorded dose is not asked for again', () async {
        addFromAfar(hours);
        final dose = dosesAt(at(12)).single;
        expect(dose.isTaken, isTrue);
        expect(dose.record!.takenAt, at(8, 4));
        final again = await store.recordDose(
          'Levodopa',
          mark: DoseMark.taken,
          now: at(12),
          slot: at(8),
        );
        expect(again.result, DoseResult.alreadyRecorded);
        expect(store.medicationEvents, hasLength(1));
      });

      test('$hours hours, a corrected time reads as it was given', () async {
        addFromAfar(hours);
        await recorder.save(
          dosesAt(at(12)),
          DoseMark.taken,
          now: at(12),
          takenAt: at(8, 20),
        );
        final dose = dosesAt(at(12)).single;
        expect(dose.slot, at(8));
        expect(dose.record!.takenAt, at(8, 20));
        await recorder.undoLast();
        expect(dosesAt(at(12)).single.record!.takenAt, at(8, 4));
      });
    }

    test('a row without the local time gets the one of this device', () {
      addFromAfar(3);
      final held = store.medicationEvents.single;
      final row = {...held}..remove('scheduled_local');
      row['scheduled_at'] = '${held['scheduled_at']}'.replaceAll('Z', '+00:00');
      expect(
        keepLocalDoseTimes([row], [held]).single['scheduled_local'],
        held['scheduled_local'],
      );
      // The dose was changed on another device.
      row['scheduled_at'] = at(5).toUtc().toIso8601String();
      expect(
        keepLocalDoseTimes([row], [held]).single['scheduled_local'],
        isNull,
      );
      expect(keepLocalDoseTimes([row], const []).single, row);
    });
  });

  group('changing', () {
    test('the time of a taken dose can be corrected', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      await recorder.save(
        dosesAt(at(10)),
        DoseMark.taken,
        now: at(10),
        takenAt: at(8, 20),
      );
      expect(stored(), [('taken', at(8), at(8, 20))]);
    });

    test(
      'a corrected dose outside the schedule moves to its new day',
      () async {
        addMedication('Vitamin D');
        await recorder.save(dosesAt(at(0, 30)), DoseMark.taken, now: at(0, 30));
        await recorder.save(
          dosesAt(at(1)),
          DoseMark.taken,
          now: at(1),
          takenAt: at(23, 0, 22),
        );
        expect(dosesAt(at(1)).single.isOpen, isTrue);
        final record = doseHistory(store, 'Vitamin D').single;
        expect(record.takenAt, at(23, 0, 22));
        expect(record.scheduledAt.day, 22);
        expect(record.slot, isNull);
      },
    );

    test('a record keeps its scheduled time after the plan changes', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      store.schedule.single[3] = '10:00';

      final doses = dosesAt(at(9, 30));
      expect([for (final dose in doses) dose.slot], [at(8), at(10)]);
      await recorder.save(
        [doses.first],
        DoseMark.taken,
        now: at(9, 30),
        takenAt: at(8, 5),
      );
      expect(stored(), [('taken', at(8), at(8, 5))]);

      store.schedule.single.removeLast();
      expect(dosesAt(at(9, 30)).single.slot, at(8));
    });

    test('a record that was cleared elsewhere cannot be changed', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      final recorded = dosesAt(at(9));
      await recorder.save(recorded, DoseMark.open, now: at(9));
      final late = await recorder.save(recorded, DoseMark.skipped, now: at(9));
      expect(late!.refused.keys, [DoseResult.gone]);
      expect(stored().single.$1, 'scheduled');
    });

    test('the newest of two records for one dose is the one to edit', () async {
      addMedication('Levodopa', '08:00');
      for (final (id, stamp) in [('old', '01'), ('new', '02')]) {
        store.medicationEvents.add({
          'id': id,
          'schedule_id': 'Levodopa',
          'medication_name': 'Levodopa',
          'scheduled_at': at(8).toUtc().toIso8601String(),
          'taken_at': at(8).toUtc().toIso8601String(),
          'status': 'taken',
          'client_updated_at': '2026-12-23T00:00:$stamp.000Z',
        });
      }
      await recorder.save(dosesAt(at(9)), DoseMark.skipped, now: at(9));
      expect(dosesAt(at(9)).single.isSkipped, isTrue);
    });
  });

  group('undo', () {
    /// Saves [first], then [second], undoes it, and expects the state after
    /// [first] again.
    Future<void> check(
      (DoseMark, DateTime?) first,
      (DoseMark, DateTime?) second,
    ) async {
      addMedication('Levodopa', '08:00');
      await recorder.save(
        dosesAt(at(9)),
        first.$1,
        now: at(9),
        takenAt: first.$2,
      );
      final before = stored();
      await recorder.save(
        dosesAt(at(10)),
        second.$1,
        now: at(10),
        takenAt: second.$2,
      );
      expect(stored(), isNot(before));
      expect((await recorder.undoLast())!.isComplete, isTrue);
      expect(stored(), before);
      expect(recorder.receipt, isNull);
    }

    test('restores a skip that was changed to taken', () async {
      await check((DoseMark.skipped, null), (DoseMark.taken, null));
    });
    test('restores a taken dose with its time after a skip', () async {
      await check((DoseMark.taken, at(8, 7)), (DoseMark.skipped, null));
    });
    test('restores the earlier time after a correction', () async {
      await check((DoseMark.taken, at(8, 7)), (DoseMark.taken, at(8, 40)));
    });
    test('restores a cleared record', () async {
      await check((DoseMark.taken, at(8, 7)), (DoseMark.open, null));
    });

    test('a new record is cleared, and the dose can be recorded', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      await recorder.undoLast();
      expect(dosesAt(at(9)).single.isOpen, isTrue);
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      expect(stored(), [('taken', at(8), at(9))]);
    });

    test('a newer change is kept, also inside a group', () async {
      addMedication('Levodopa', '08:00');
      addMedication('Rasagiline', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      final receipt = recorder.receipt!;

      final elsewhere = DoseRecorder();
      addTearDown(elsewhere.dispose);
      await elsewhere.save(
        [dosesAt(at(9)).first],
        DoseMark.skipped,
        now: at(9, 1),
      );
      final (report, retry) = await undoDoses(receipt);
      expect(report.refused.keys, [DoseResult.changedSince]);
      expect(report.refusal, contains('Levodopa'));
      expect(retry, isNull);
      final doses = dosesAt(at(9));
      expect(doses.first.isSkipped, isTrue);
      expect(doses.last.isOpen, isTrue);
    });

    test('an answer changed elsewhere no longer offers Undo', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      expect(recorder.receipt, isNotNull);
      await store.changeDose(
        store.medicationEvents.single['id'] as String,
        mark: DoseMark.skipped,
        now: at(9, 1),
      );
      // The store tells its listeners after the next frame.
      store.notifyListeners();
      expect(recorder.receipt, isNull);
    });

    test('works on records that came back from the account', () async {
      addMedication('Levodopa', '08:00');
      await recorder.save(dosesAt(at(9)), DoseMark.taken, now: at(9));
      final receipt = recorder.receipt!;
      final event = store.medicationEvents.single;
      store.medicationEvents
        ..clear()
        ..add({
          ...event,
          for (final field in ['scheduled_at', 'taken_at', 'client_updated_at'])
            field: '${event[field]}'.replaceAll('Z', '+00:00'),
        });
      final (report, _) = await undoDoses(receipt);
      expect(report.isComplete, isTrue);
      expect(dosesAt(at(9)).single.isOpen, isTrue);
    });
  });

  group('an earlier dose', () {
    List<DateTime?> choices(DateTime taken, {DateTime? now}) => [
      for (final dose in openDosesAround(
        store,
        'Levodopa',
        taken,
        now: now ?? at(12),
      ))
        dose.slot,
    ];

    test('can be any unrecorded dose of its day that has come up', () async {
      addMedication('Levodopa', '08:00,11:00,20:00');
      expect(choices(at(9, 15)), [at(8), at(11)]);
      await recorder.save(
        [dosesAt(at(12)).first],
        DoseMark.taken,
        now: at(12),
        takenAt: at(9, 15),
      );
      expect(choices(at(9, 15)), [at(11)]);
      expect(choices(at(9, 0, 20)), [
        at(8, 0, 20),
        at(11, 0, 20),
        at(20, 0, 20),
      ]);
    });

    test('after midnight can be the dose of the evening before', () {
      addMedication('Levodopa', '08:00,23:00');
      expect(choices(at(0, 30)), [at(23, 0, 22), at(8)]);
      expect(choices(at(4)), [at(8)]);
    });
  });
}
