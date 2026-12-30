import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_fixture.dart';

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
}
