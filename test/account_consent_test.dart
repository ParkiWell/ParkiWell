import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Health records reach the server only under an account whose owner agreed to
/// that. The backend here is a recorder that accepts everything.
///
/// Run with the backend settings, because a build without them has no accounts:
///   flutter test test/account_consent_test.dart
///     --dart-define=BACKEND_PROVIDER=supabase
///     --dart-define=SUPABASE_URL=https://example.supabase.co
///     --dart-define=SUPABASE_ANON_KEY=placeholder
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('account consent', () {}, skip: 'Needs the backend settings.');
    return;
  }

  final acceptance = LegalAcceptance.shared;
  final requests = <http.Request>[];
  late final Singleton singleton;

  Iterable<http.Request> uploads() => requests.where(
    (request) =>
        request.method != 'GET' && request.url.path.startsWith('/rest/'),
  );

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    // The keychain of the device, with the session of an earlier account.
    final keychain = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            final arguments = call.arguments as Map;
            final key = arguments['key'] as String?;
            switch (call.method) {
              case 'write':
                keychain[key!] = arguments['value'] as String;
              case 'delete':
                keychain.remove(key);
              case 'read':
                return keychain[key];
              case 'containsKey':
                return keychain.containsKey(key);
            }
            return null;
          },
        );
    await Supabase.initialize(
      url: BackendConfig.supabaseUrl,
      publishableKey: BackendConfig.supabaseAnonKey,
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
          _answer(request),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: _StoredSession(),
        pkceAsyncStorage: _NoStorage(),
      ),
    );
    singleton = Singleton();
  });

  setUp(requests.clear);

  test('the first launch after a reinstall drops the old session', () async {
    final auth = Supabase.instance.client.auth;
    expect(auth.currentSession, isNotNull);
    await singleton.initialize();
    expect(auth.currentSession, isNull);
    expect(singleton.hasFullAccount, isFalse);
  });

  test('records wait on the device until the person agrees', () async {
    await acceptance.acceptTerms();
    await singleton.createLocalOnlyUser(displayName: 'Ada');
    await singleton.saveLog('09:00', 'Tremor', '3');
    await singleton.signInWithEmailPassword(
      email: 'ada@example.com',
      password: 'long enough',
    );
    expect(singleton.hasFullAccount, isTrue);

    requests.clear();
    expect(await singleton.syncNow(), isFalse);
    await singleton.syncPendingMutations();
    expect(uploads(), isEmpty);
    expect(singleton.pendingMutationCount, greaterThan(0));

    await acceptance.consentToHealthData();
    await singleton.syncPendingMutations();
    expect(
      uploads().map((request) => request.url.path),
      contains('/rest/v1/rpc/apply_health_mutations'),
    );
  });

  test('the consent record is saved once, and again after a change', () async {
    Future<int> saves() async {
      requests.clear();
      singleton.saveConsentRecord();
      await pumpEventQueue();
      return requests
          .where((r) => r.url.path == '/auth/v1/user' && r.method == 'PUT')
          .length;
    }

    expect(await saves(), 1);
    expect(await saves(), 0);
    await acceptance.give(LegalConsent.motionCoach);
    expect(await saves(), 1);
  });

  test('a consent withdrawn on another device ends here too', () async {
    await acceptance.give(LegalConsent.aiSummary);
    singleton.saveConsentRecord();
    await pumpEventQueue();
    final later = DateTime.now().add(const Duration(minutes: 1));
    _metadata = {
      'consent': {
        ...acceptance.toRecord()
          ..remove('ai_summary_consent_version')
          ..remove('ai_summary_consent_at'),
        'ai_summary_consent_withdrawn_at': later.toUtc().toIso8601String(),
      },
    };
    singleton.saveConsentRecord();
    await pumpEventQueue();
    expect(acceptance.has(LegalConsent.aiSummary), isFalse);
  });

  test('stopping online storage deletes the account and keeps the '
      'records', () async {
    expect(
      await singleton.createOrSyncAuthenticatedUser(
        displayName: 'Ada',
        userEmail: 'ada@example.com',
      ),
      isTrue,
    );
    // This server accepts entries and always returns the same one.
    expect(await singleton.loadUser(), isTrue);
    final entries = singleton.log.length;
    expect(entries, greaterThan(0));

    _deletionWorks = false;
    expect(await singleton.stopOnlineStorage(), isFalse);
    expect(singleton.hasFullAccount, isTrue);

    _deletionWorks = true;
    requests.clear();
    expect(await singleton.stopOnlineStorage(), isTrue);
    expect(
      requests.map((request) => request.url.path),
      contains('/functions/v1/delete_account'),
    );
    expect(singleton.isGuest, isTrue);
    expect(singleton.hasFullAccount, isFalse);
    expect(acceptance.hasHealthConsent, isFalse);
    expect(singleton.log, hasLength(entries));
    // An account created later receives them.
    expect(singleton.pendingMutationCount, greaterThanOrEqualTo(entries));
  });

  test('continuing without an account leaves no session behind', () async {
    await acceptance.consentToHealthData();
    await singleton.signInWithEmailPassword(
      email: 'ada@example.com',
      password: 'long enough',
    );
    expect(singleton.hasFullAccount, isTrue);
    await singleton.createLocalOnlyUser(displayName: 'Grace');
    expect(singleton.hasFullAccount, isFalse);
    expect(acceptance.hasHealthConsent, isFalse);

    requests.clear();
    await singleton.saveLog('10:00', 'Stiffness', '2');
    await singleton.syncPendingMutations();
    expect(uploads(), isEmpty);
  });
}

bool _deletionWorks = true;
const _userId = '00000000-0000-0000-0000-000000000001';
Map<String, Object?> _metadata = {};

Map<String, Object?> _user() => {
  'id': _userId,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': 'ada@example.com',
  'is_anonymous': false,
  'app_metadata': {'provider': 'email'},
  'user_metadata': _metadata,
  'created_at': '2026-12-01T00:00:00Z',
};

String _session() {
  final expiry =
      DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/
      1000;
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return jsonEncode({
    'access_token':
        '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${part({'sub': _userId, 'exp': expiry})}.c2lnbmF0dXJl',
    'refresh_token': 'refresh',
    'token_type': 'bearer',
    'expires_in': 86400,
    'expires_at': expiry,
    'user': _user(),
  });
}

String _answer(http.Request request) {
  switch (request.url.path) {
    case '/auth/v1/token':
      return _session();
    case '/functions/v1/delete_account':
      return jsonEncode({'ok': _deletionWorks});
    case '/rest/v1/users' when request.method == 'GET':
      return jsonEncode([
        {'id': _userId, 'name': 'Ada', 'email': 'ada@example.com'},
      ]);
    // The app reads page after page until one is empty.
    case '/rest/v1/logs'
        when request.method == 'GET' &&
            (request.url.queryParameters['id'] ?? '').startsWith('gt.'):
      return '[]';
    case '/rest/v1/rpc/get_my_motion_session_deletions':
      return '{"cutoff":null,"deleted_ids":[]}';
    case '/rest/v1/logs' when request.method == 'GET':
      return jsonEncode([
        {
          'id': 'log-1',
          'data': '{}',
          'event_time': '09:00',
          'symptom': 'Tremor',
          'severity': '3',
        },
      ]);
    case '/auth/v1/user' when request.method == 'GET':
      return jsonEncode(_user());
    case '/auth/v1/user':
      _metadata = {
        ..._metadata,
        ...(jsonDecode(request.body) as Map)['data'] as Map<String, Object?>,
      };
      return jsonEncode(_user());
    case '/rest/v1/rpc/apply_health_mutations':
      final sent = (jsonDecode(request.body) as Map).values.first as List;
      return jsonEncode([
        for (final mutation in sent) (mutation as Map)['mutation_id'],
      ]);
    default:
      return '[]';
  }
}

class _StoredSession extends LocalStorage {
  String? _value = _session();

  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => _value != null;
  @override
  Future<String?> accessToken() async => _value;
  @override
  Future<void> persistSession(String value) async => _value = value;
  @override
  Future<void> removePersistedSession() async => _value = null;
}

class _NoStorage extends GotrueAsyncStorage {
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> removeItem({required String key}) async {}
  @override
  Future<void> setItem({required String key, required String value}) async {}
}
