import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/services/dose_log.dart';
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
}
