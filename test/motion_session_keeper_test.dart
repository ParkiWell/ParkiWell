import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_routine_save.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A history that cannot be written, as on a full device.
class _FullHistory extends MotionSessionHistory {
  @override
  Future<void> put(MotionSessionRecord entry) async =>
      throw StateError('Motion history could not be saved');

  @override
  Future<bool> removeById(String id) async =>
      throw StateError('Motion history could not be saved');
}

/// One session that is stored at its first pause and again at its end, in every
/// store of this device. The account has its own tests in
/// account_ownership_test.dart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  FlutterSecureStorage.setMockInitialValues(<String, String>{});
  final Singleton singleton = Singleton();
  final MotionSessionHistory history = MotionSessionHistory.shared;

  MotionRecordBuilder counted(int repetitions, {bool endedEarly = true}) =>
      ({required String id, required DateTime completedAt}) => countOfExercise(
        seatedArmRaiseExercise,
        repetitions: repetitions,
        endedEarly: endedEarly,
        id: id,
        completedAt: completedAt,
      );

  setUp(() async {
    await singleton.signOut();
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    if (!history.isLoaded) await history.load();
  });

  List<Object?> practiceIds() => <Object?>[
    for (final Map<String, dynamic> session in singleton.recoverySessions)
      session['id'],
  ];

  /// What the phone still has after the app was closed.
  Future<MotionSessionRecord> afterRestart() async {
    final MotionSessionHistory again = MotionSessionHistory();
    await again.load();
    return again.entries.single;
  }

  test('a session that never ends keeps what was counted', () async {
    final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
    expect(await keeper.keep(counted(0)), isFalse);
    expect(keeper.hasKept(0), isFalse);
    expect(history.entries, isEmpty);
    expect(practiceIds(), isEmpty);

    expect(await keeper.keep(counted(2)), isTrue);
    expect(keeper.hasKept(2), isTrue);
    expect(keeper.hasKept(3), isFalse);
    expect((await afterRestart()).completedRepetitions, 2);
    expect(practiceIds(), <Object?>[history.entries.single.id]);
  });

  test('the end takes the place of the pause everywhere', () async {
    final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
    await keeper.keep(counted(2));
    final MotionSessionRecord paused = history.entries.single;
    await keeper.keep(counted(3));
    final ({MotionSessionRecord record, bool saved}) end = await keeper.finish(
      counted(5, endedEarly: false),
    );
    expect(end.saved, isTrue);
    expect(end.record.id, paused.id);
    expect(end.record.completedAt, paused.completedAt);

    final MotionSessionRecord stored = await afterRestart();
    expect(stored.id, paused.id);
    expect(stored.completedRepetitions, 5);
    expect(stored.steps.single.completedRepetitions, 5);
    // One practice session, on the same day.
    expect(practiceIds(), <Object?>[paused.id]);
    expect(
      DateTime.parse(
        singleton.recoverySessions.single['completed_at'] as String,
      ),
      stored.completedAt.toUtc(),
    );
  });

  test('pauses and the end are stored in their order', () async {
    final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
    // The end does not wait for a pause that is still being written.
    await Future.wait(<Future<Object?>>[
      keeper.keep(counted(1)),
      keeper.keep(counted(2)),
      keeper.finish(counted(4)),
    ]);
    expect((await afterRestart()).completedRepetitions, 4);
    expect(practiceIds(), hasLength(1));
  });

  test('two sessions stay two', () async {
    for (int index = 0; index < 2; index += 1) {
      final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
      await keeper.keep(counted(2));
      await keeper.finish(counted(3));
    }
    expect(history.entries, hasLength(2));
    expect(practiceIds().toSet(), hasLength(2));
  });

  test('a discarded session does not count when it was half stored', () async {
    final MotionSessionKeeper keeper = MotionSessionKeeper(
      history: _FullHistory(),
    );
    expect(await keeper.keep(counted(2)), isFalse);
    expect(practiceIds(), hasLength(1));
    await keeper.discard();
    expect(practiceIds(), isEmpty);
  });

  test('a discarded session is not stored again', () async {
    final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
    await keeper.keep(counted(2));
    final Future<void> discarded = keeper.discard();
    expect(await keeper.keep(counted(3)), isFalse);
    await discarded;
    expect(history.entries, isEmpty);
    expect(practiceIds(), isEmpty);
  });

  test('a discarded session is nowhere', () async {
    final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
    await keeper.keep(counted(2));
    await keeper.discard();
    expect(history.entries, isEmpty);
    expect(practiceIds(), isEmpty);
    expect(keeper.hasKept(2), isFalse);
  });

  group('a backup file', () {
    Future<void> newPhone() async {
      await singleton.signOut();
      await singleton.createLocalOnlyUser(displayName: 'Ada');
      expect(history.entries, isEmpty);
      expect(practiceIds(), isEmpty);
    }

    test('from a pause restores the session once', () async {
      final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
      await keeper.keep(counted(2));
      final String id = history.entries.single.id;
      final String file = await singleton.exportBackupJson();
      await newPhone();
      expect(await singleton.importBackupJson(file), isTrue);
      expect(history.entries.single.id, id);
      expect(history.entries.single.completedRepetitions, 2);
      expect(practiceIds(), <Object?>[id]);
    });

    test('from the end restores the end', () async {
      final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
      await keeper.keep(counted(2));
      await keeper.finish(counted(5));
      final String file = await singleton.exportBackupJson();
      expect(
        (jsonDecode(file) as Map<String, dynamic>)['motion_sessions'],
        hasLength(1),
      );
      await newPhone();
      expect(await singleton.importBackupJson(file), isTrue);
      expect(history.entries.single.completedRepetitions, 5);
      expect(practiceIds(), hasLength(1));
    });

    test('from a pause does not undo the end', () async {
      final MotionSessionKeeper keeper = MotionSessionKeeper(history: history);
      await keeper.keep(counted(2));
      final String file = await singleton.exportBackupJson();
      await keeper.finish(counted(5));
      expect(await singleton.importBackupJson(file), isTrue);
      expect(history.entries.single.completedRepetitions, 5);
      expect(practiceIds(), hasLength(1));
    });
  });
}
