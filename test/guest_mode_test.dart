import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The singleton opens preferences when it is created, so the mock store
  // has to exist first.
  late final Singleton singleton;

  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await singleton.signOut();
  });

  test('a guest profile needs no name and no session', () async {
    expect(await singleton.createLocalOnlyUser(), isTrue);

    expect(singleton.hasProfile, isTrue);
    expect(singleton.isGuest, isTrue);
    expect(singleton.hasPersonalName, isFalse);
    expect(singleton.firstName, isNull);
    expect(singleton.firstTime, isFalse);
  });

  test('a guest can edit their profile', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');

    expect(await singleton.updateUser(userName: 'Ada Lovelace'), isTrue);
    expect(singleton.name, 'Ada Lovelace');
    expect(singleton.firstName, 'Ada');
  });

  test('guest records wait in the journal and never reach a server', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    await singleton.saveSchedule('Levodopa', '1 tablet', 'Everyday');

    expect(singleton.pendingMutationCount, 1);
    expect(await singleton.syncPendingMutations(), isFalse);
    expect(singleton.pendingMutationCount, 1);
    expect(singleton.schedule, hasLength(1));
  });

  test('changing a medication refreshes everything derived from it', () async {
    await singleton.createLocalOnlyUser();
    final before = singleton.healthDataVersion;
    await singleton.saveSchedule('Levodopa', '1 tablet', 'Everyday');
    expect(singleton.healthDataVersion, greaterThan(before));

    final afterSave = singleton.healthDataVersion;
    await singleton.deleteScheduleEntryById(singleton.scheduleIDs.single);
    expect(singleton.healthDataVersion, greaterThan(afterSave));
  });

  test('a guest never loses old doses, because no copy exists', () async {
    await singleton.createLocalOnlyUser();
    await singleton.saveSchedule('Levodopa', '1 tablet', 'Everyday');
    final id = singleton.scheduleIDs.single;
    singleton.medicationEvents.addAll([
      for (var day = 1; day <= 2100; day++)
        {
          'id': 'dose-$day',
          'schedule_id': id,
          'medication_name': 'Levodopa',
          'scheduled_at': DateTime.now()
              .subtract(Duration(days: day))
              .toUtc()
              .toIso8601String(),
          'status': 'taken',
        },
    ]);
    final saved = await singleton.recordDose(
      id,
      mark: DoseMark.taken,
      now: DateTime.now(),
    );
    expect(saved.result, DoseResult.saved);
    expect(singleton.medicationEvents, hasLength(2101));
  });

  test('a guest can erase everything on the device', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    await singleton.saveSchedule('Levodopa', '1 tablet', 'Everyday');
    await CareFocusStore.shared.save({
      CareFocus.medications,
      CareFocus.speech,
    }, first: CareFocus.speech);

    expect(await singleton.deleteAccount(), isTrue);

    expect(singleton.hasProfile, isFalse);
    expect(singleton.schedule, isEmpty);
    expect(singleton.pendingMutationCount, 0);
    expect(singleton.firstTime, isTrue);
    expect(CareFocusStore.shared.selected, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get(CareFocusStore.storageKey), isNull);
    expect(prefs.get(CareFocusStore.firstKey), isNull);
    expect(singleton.accountDeletionWasPartial, isFalse);
  });

  test('signing out forgets the health priorities', () async {
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    await CareFocusStore.shared.save({
      CareFocus.symptoms,
      CareFocus.speech,
    }, first: CareFocus.speech);

    await singleton.signOut();

    expect(CareFocusStore.shared.first, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get(CareFocusStore.storageKey), isNull);
    expect(prefs.get(CareFocusStore.firstKey), isNull);
  });
}
