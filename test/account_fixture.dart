import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parkiwell/config/backend_config.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The way Postgres reads a time in a session that uses UTC. A time without a
/// zone becomes another moment there, unless this device is in UTC too.
Object? _asTimestamp(Object? value) =>
    value is String && !RegExp(r'(Z|[+-]\d\d(:?\d\d)?)$').hasMatch(value)
    ? '$value+00:00'
    : value;

/// An account server that keeps rows, pages them by id, and can fail.
class AccountServer {
  final Map<String, List<Map<String, Object?>>> rows = {};
  final Set<String> failing = {};
  final List<http.Request> requests = [];
  final Set<String> refused = {};

  /// Ids that belong to another account.
  final Set<String> foreignIds = {};
  bool repeatsPages = false;
  int? rowLimit;

  /// The account that signed in last. Each address has its own id.
  String user = adaId;

  /// The id of the account with the address of Ada. It changes when she signs
  /// up again after a deletion.
  String adaAccount = adaId;

  /// Records that another device deleted. A later change of one is accepted
  /// and not kept.
  final Set<String> tombstones = {};

  /// Until when the account deleted its Motion Coach history.
  DateTime? resultsDeletedThrough;

  /// Runs before a request is answered.
  void Function(http.Request request)? onRequest;

  /// False once the account has no profile row.
  bool hasProfile = true;

  /// What the app wrote to the profile row. The name is always the same.
  final Map<String, Object?> profile = {};

  /// Deletes the account and then breaks the connection.
  bool losesDeletionAnswer = false;

  /// Tables that fail from the request for a deletion on.
  final Set<String> failingAfterDeletion = {};

  /// Answers as a project without the function for deletions.
  bool hasDeletionFunction = true;

  /// Motion Coach results that the account deleted.
  final Set<String> deletedResults = {};
  String? _held;
  Completer<void>? _gate;
  bool isHolding = false;

  /// Answers the next request for [table] with the rows of that moment, but
  /// only after [release].
  void hold(String table) {
    _held = table;
    _gate = Completer<void>();
  }

  void release() {
    _gate?.complete();
    _gate = null;
    isHolding = false;
  }

  int get deletions => requests
      .where((r) => r.url.path == '/functions/v1/delete_account')
      .length;

  void reset() {
    rows.clear();
    failing.clear();
    requests.clear();
    refused.clear();
    foreignIds.clear();
    repeatsPages = false;
    rowLimit = null;
    user = adaId;
    adaAccount = adaId;
    tombstones.clear();
    resultsDeletedThrough = null;
    onRequest = null;
    hasProfile = true;
    profile.clear();
    losesDeletionAnswer = false;
    hasDeletionFunction = true;
    failingAfterDeletion.clear();
    deletedResults.clear();
  }

  Future<http.Response> answer(http.Request request) async {
    requests.add(request);
    onRequest?.call(request);
    final table = request.url.pathSegments.last;
    if (failing.contains(table)) {
      // The function for deletions names its error when it refuses.
      final key = table == 'delete_account' ? 'error' : 'message';
      return http.Response(
        '{"$key":"down"}',
        500,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }
    if (table == 'delete_account') failing.addAll(failingAfterDeletion);
    if (table == 'delete_account' && !hasDeletionFunction) {
      return http.Response('{}', 404, request: request);
    }
    final body = _body(request, table);
    if (_held == table) {
      _held = null;
      isHolding = true;
      await _gate!.future;
    }
    return http.Response(
      body,
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }

  bool _apply(Map<String, Object?> mutation) {
    final type = mutation['entity_type'];
    final id = mutation['entity_id'];
    // Each row refers to the profile of its account.
    if (!hasProfile) return false;
    if (refused.contains(type) || foreignIds.contains(id)) return false;
    final payload = mutation['payload']! as Map<String, Object?>;
    if (mutation['operation'] == 'upsert' && tombstones.contains(id)) {
      return true;
    }
    if (type == 'motionSession' &&
        mutation['operation'] == 'upsert' &&
        resultsDeletedThrough != null &&
        !DateTime.parse(
          payload['completed_at']! as String,
        ).isAfter(resultsDeletedThrough!)) {
      return true;
    }
    final table = rows.putIfAbsent(switch (type) {
      'log' => 'logs',
      'schedule' => 'schedules',
      'recoverySession' => 'recovery_sessions',
      'medicationEvent' => 'medication_events',
      _ => 'motion_sessions',
    }, () => []);
    final at = mutation['client_updated_at']! as String;
    final known = table.where((row) => row['id'] == id).firstOrNull;
    final version = known?['client_updated_at'] as String?;
    if (version != null && version.compareTo(at) > 0) return true;
    // The rows of an answer that is on its way do not change.
    table.removeWhere((row) => row['id'] == id);
    if (mutation['operation'] == 'delete') return true;
    table.add({
      'id': id,
      if (type == 'log' || type == 'schedule') ...{
        'title': payload['symptom'] ?? payload['name'],
        'data': jsonEncode(payload),
        'event_time': payload['time'],
        'symptom': payload['symptom'],
        'severity': payload['severity'],
        'details': payload['details'],
        'days': payload['days'],
      } else ...{
        ...payload,
        for (final column in const ['completed_at', 'scheduled_at', 'taken_at'])
          if (payload.containsKey(column))
            column: _asTimestamp(payload[column]),
      },
      'client_updated_at': at,
    });
    return true;
  }

  String _body(http.Request request, String table) {
    final query = request.url.queryParameters;
    switch (request.url.path) {
      case '/auth/v1/token':
        final email = (jsonDecode(request.body) as Map)['email'];
        user = email == 'ada@example.com' ? adaAccount : benId;
        return accountSession(user);
      case '/auth/v1/verify':
        return accountSession(user);
      case '/auth/v1/user':
        return jsonEncode(_userOf(user));
      case '/functions/v1/delete_account':
        rows.clear();
        hasProfile = false;
        if (losesDeletionAnswer) {
          throw http.ClientException('Connection closed');
        }
        return '{"ok":true}';
      case '/rest/v1/users' when request.method == 'POST':
        hasProfile = true;
        final sent = jsonDecode(request.body);
        profile.addAll(
          (sent is List ? sent.single : sent) as Map<String, Object?>,
        );
        return '';
      case '/rest/v1/users' when request.method == 'PATCH':
        profile.addAll(jsonDecode(request.body) as Map<String, Object?>);
        return jsonEncode([
          if (hasProfile) {'id': user},
        ]);
      case '/rest/v1/users' when request.method == 'GET':
        return jsonEncode([
          if (hasProfile)
            {'email': 'ada@example.com', ...profile, 'name': 'Ada', 'id': user},
        ]);
      case '/rest/v1/users' when request.method == 'DELETE':
        // Every other table refers to this one with "on delete cascade".
        rows.clear();
        hasProfile = false;
        return jsonEncode([
          {'id': user},
        ]);
      case _ when request.method == 'DELETE':
        rows.remove(table);
        return '[]';
      case '/rest/v1/rpc/delete_my_motion_sessions':
        rows.remove('motion_sessions');
        return '';
      case '/rest/v1/rpc/apply_health_mutations':
        final sent = (jsonDecode(request.body) as Map).values.first as List;
        return jsonEncode([
          for (final mutation in sent)
            if (_apply(mutation as Map<String, Object?>))
              mutation['mutation_id'],
        ]);
      case '/rest/v1/rpc/get_my_motion_session_deletions':
        return jsonEncode({
          'cutoff': resultsDeletedThrough?.toIso8601String(),
          'deleted_ids': [...deletedResults],
        });
    }
    var result = [...?rows[table]];
    if (query['order']?.startsWith('id') ?? false) {
      result.sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));
    }
    if (query['id'] case final String after
        when after.startsWith('gt.') && !repeatsPages) {
      final last = after.substring(3).replaceAll('"', '');
      result = [
        for (final row in result)
          if ('${row['id']}'.compareTo(last) > 0) row,
      ];
    }
    final limit = int.tryParse(query['limit'] ?? '') ?? result.length;
    return jsonEncode(
      result
          .take(limit)
          .take(rowLimit ?? result.length)
          .toList(growable: false),
    );
  }
}

/// A device that has no room left.
class FullStore extends SharedPreferencesStorePlatform {
  FullStore(this.inner);

  final SharedPreferencesStorePlatform inner;

  @override
  Future<bool> setValue(String type, String key, Object value) async => false;
  @override
  Future<bool> clear() => inner.clear();
  @override
  Future<Map<String, Object>> getAll() => inner.getAll();
  @override
  Future<bool> remove(String key) => inner.remove(key);
}

const adaId = '00000000-0000-0000-0000-000000000001';
const benId = '00000000-0000-0000-0000-000000000002';
const _user = {
  'id': adaId,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': 'ada@example.com',
  'is_anonymous': false,
  'app_metadata': {'provider': 'email'},
  'user_metadata': <String, Object?>{},
  'created_at': '2026-12-01T00:00:00Z',
};

Map<String, Object?> _userOf(String id) => {
  ..._user,
  'id': id,
  'email': id == benId ? 'ben@example.com' : 'ada@example.com',
};

/// The stored form of a session of [user].
String accountSession([String user = adaId]) {
  final expiry =
      DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/
      1000;
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return jsonEncode({
    'access_token':
        '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${part({'sub': user, 'exp': expiry})}.c2lnbmF0dXJl',
    'refresh_token': 'refresh',
    'token_type': 'bearer',
    'expires_in': 86400,
    'expires_at': expiry,
    'user': _userOf(user),
  });
}

/// A device that writes the queue of changes only once it is [open].
class SlowQueueStore extends FullStore {
  SlowQueueStore(super.inner);

  final Completer<void> open = Completer<void>();

  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (key.contains('pending_mutations')) await open.future;
    return inner.setValue(type, key, value);
  }
}

class NoSession extends LocalStorage {
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => false;
  @override
  Future<String?> accessToken() async => null;
  @override
  Future<void> persistSession(String value) async {}
  @override
  Future<void> removePersistedSession() async {}
}

class NoStorage extends GotrueAsyncStorage {
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> removeItem({required String key}) async {}
  @override
  Future<void> setItem({required String key, required String value}) async {}
}

/// Connects the app to [server]. A stored [session] is resumed at launch.
Future<void> connectTo(AccountServer server, {String? session}) =>
    Supabase.initialize(
      url: BackendConfig.supabaseUrl,
      publishableKey: BackendConfig.supabaseAnonKey,
      httpClient: MockClient(server.answer),
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: session == null ? NoSession() : KeptSession(session),
        pkceAsyncStorage: NoStorage(),
      ),
    );

class KeptSession extends NoSession {
  KeptSession(this.session);

  final String session;

  @override
  Future<bool> hasAccessToken() async => true;
  @override
  Future<String?> accessToken() async => session;
}
