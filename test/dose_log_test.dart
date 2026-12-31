import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/medication_day.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One reading of the stored doses for all screens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> event(int hour, {String status = 'taken'}) {
    final at = DateTime(2026, 12, 23, hour).toUtc().toIso8601String();
    return {
      'id': '$hour',
      'schedule_id': 'm1',
      'medication_name': 'Levodopa',
      'scheduled_at': at,
      'taken_at': status == 'taken' ? at : null,
      'status': status,
    };
  }

  test('a second reading keeps what the unchanged events said', () {
    final events = [event(8), event(12)];
    final first = DoseLog.read(events);
    expect(first.isFrom(events), isTrue);

    final changed = [events.first, event(12, status: 'skipped'), event(18)];
    expect(first.isFrom(changed), isFalse);
    final second = DoseLog.read(changed, earlier: first);
    expect(
      [for (final dose in second.all) dose.record.taken],
      [true, false, true],
    );
    expect(
      identical(second.all.first.record, first.all.first.record),
      isTrue,
      reason: 'The dates of an unchanged dose are not read again.',
    );
  });

  test('a removed event leaves nothing behind', () {
    final events = [event(8), event(12)];
    final first = DoseLog.read(events);
    final second = DoseLog.read(events.skip(1), earlier: first);
    expect(second.of('m1').single.scheduledAt.hour, 12);
    expect(DoseLog.read(const [], earlier: second).all, isEmpty);
  });

  test('two events are one dose up to 12 hours apart', () {
    /// The 12:00 PM dose of one day, recorded [hours] to the west.
    Map<String, dynamic> noon(String id, int hours, {String status = 'taken'}) {
      final moment = DateTime(2026, 12, 23, 12).add(Duration(hours: hours));
      return {
        ...event(12, status: status),
        'id': id,
        'scheduled_at': moment.toUtc().toIso8601String(),
        'scheduled_local': '2026-12-23T12:00:00.000',
        'client_updated_at': '2026-12-23T00:00:0${id.length}.000Z',
      };
    }

    List<String?> ids(List<Map<String, dynamic>> events) => [
      for (final dose in DoseLog.read(events).all) dose.record.id,
    ];
    // Two devices in time zones that are some hours apart.
    expect(ids([noon('a', 0), noon('bb', 3)]), ['bb']);
    expect(ids([noon('bb', -12), noon('a', 0)]), ['bb']);
    // Noon in Tokyo and noon in Los Angeles.
    expect(ids([noon('a', 0), noon('bb', -17)]), ['a', 'bb']);
    // A cleared answer clears only its own dose.
    expect(
      ids([noon('a', 0), noon('bb', -17), noon('ccc', -15, status: 'open')]),
      ['a'],
    );
  });

  test('the store shares one reading and follows each change', () async {
    SharedPreferences.setMockInitialValues({});
    final store = Singleton();
    store.schedule
      ..clear()
      ..add(['Levodopa', '', 'Everyday', '08:00']);
    store.scheduleIDs
      ..clear()
      ..add('m1');
    store.medicationEvents.clear();
    expect(store.doses.all, isEmpty);

    final saved = await store.recordDose(
      'm1',
      mark: DoseMark.taken,
      now: DateTime(2026, 12, 23, 9),
      slot: DateTime(2026, 12, 23, 8),
    );
    final reading = store.doses;
    expect(reading.all, hasLength(1));
    expect(identical(store.doses, reading), isTrue);

    await store.saveLog('08:00, 23 December 2026', 'Tremor', 'Mild');
    expect(
      identical(store.doses, reading),
      isTrue,
      reason: 'A symptom does not change the doses.',
    );

    await store.undoDose(saved.change!);
    expect(store.doses.all, isEmpty);
  });

  test('a cleared dose does not reach the comparison on Home', () async {
    SharedPreferences.setMockInitialValues({});
    final store = Singleton();
    store.log.clear();
    store.logIDs.clear();
    store.recoverySessions.clear();
    store.medicationEvents.clear();
    for (var day = 20; day < 24; day++) {
      await store.saveLog('08:00, $day December 2026', 'Tremor', 'Mild');
    }
    final taken = {...event(8), 'client_updated_at': '2026-12-23T08:01:00Z'};
    store.medicationEvents.add(taken);
    await store.setTherapyGoals(weeklySpeech: 4, weeklyPhysical: 4);
    expect(store.longitudinalInsights.summary, isNotNull);

    // Another device cleared the same dose later.
    store.medicationEvents.add({
      ...event(8, status: 'scheduled'),
      'id': 'other',
      'client_updated_at': '2026-12-23T09:00:00Z',
    });
    await store.setTherapyGoals(weeklySpeech: 4, weeklyPhysical: 4);
    expect(store.doses.all, isEmpty);
    expect(
      store.longitudinalInsights.summary,
      isNull,
      reason: 'Without a recorded dose there is nothing to compare.',
    );
  });

  test('Home and Health ask about the same dose', () {
    final store = Singleton();
    store.log.clear();
    store.medicationEvents.clear();
    store.schedule
      ..clear()
      ..addAll([
        ['Vitamin D', '', 'Everyday'],
        ['Magnesium', '', 'Everyday'],
        ['Levodopa', '', 'Everyday', '08:00,13:00'],
        ['Rasagiline', '', 'Everyday', '13:00'],
      ]);
    store.scheduleIDs
      ..clear()
      ..addAll(['a', 'b', 'c', 'd']);
    List<String> keys(DoseMoment? moment) => [
      moment?.phase.name ?? 'none',
      for (final dose in moment?.doses ?? const <PlannedDose>[]) dose.key,
    ];
    for (var minute = 0; minute < 24 * 60; minute += 15) {
      final now = DateTime(2026, 12, 23, 0, minute);
      final home = TodayPlan.build(
        schedule: store.schedule,
        scheduleIds: store.scheduleIDs,
        doses: store.doses,
        symptoms: const [],
        recoverySessions: const [],
        movementGoal: 0,
        speechGoal: 0,
        now: now,
      );
      expect(
        keys(doseMomentOf(MedicationDay.of(store, now).doses, now)),
        keys(home.doseMomentAt(now)),
        reason: '$now',
      );
    }
  });
}
