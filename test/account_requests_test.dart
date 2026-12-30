import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:parkiwell/services/cloud_backend_service.dart';

import 'fake_supabase.dart';

/// Which account a request to the server is made for.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const other = '00000000-0000-0000-0000-000000000009';

  String accountOf(http.Request request) {
    final token = request.headers['Authorization']!.split('.')[1];
    final claims = utf8.decode(base64Url.decode(base64Url.normalize(token)));
    return (jsonDecode(claims) as Map)['sub'] as String;
  }

  test('nothing is asked once another account has the session', () async {
    final requests = <http.Request>[];
    final (cloud, client) = await fakeCloud((request) async {
      requests.add(request);
      return jsonReply(request, <Object>[]);
    });
    await cloud.getLogs(fakeUserId);
    expect(accountOf(requests.single), fakeUserId);

    await signIn(client, other);
    requests.clear();
    expect(cloud.isEnabled, isFalse);
    expect(cloud.hasFullAccount, isFalse);
    expect(
      await cloud.deleteAccountViaFunction(fakeUserId),
      AccountDeletionResult.failed,
    );
    expect(await cloud.deleteUser(fakeUserId), isFalse);
    expect(
      await cloud.upsertUser(id: fakeUserId, name: 'Ada', age: 70),
      isFalse,
    );
    await expectLater(cloud.getUser(fakeUserId), throwsStateError);
    // An empty list would look like an account without records.
    await expectLater(cloud.getLogs(fakeUserId), throwsStateError);
    expect(await cloud.getCommunityPosts(), isEmpty);
    expect(requests, isEmpty);
  });

  test('a lost answer and a refusal of a deletion differ', () async {
    Future<AccountDeletionResult> answered(
      http.Response Function(http.Request request) answer,
    ) async {
      final (cloud, _) = await fakeCloud((request) async => answer(request));
      return cloud.deleteAccountViaFunction(fakeUserId);
    }

    http.Response reply(http.Request request, int status, String body) =>
        http.Response(
          body,
          status,
          headers: {'content-type': 'application/json'},
          request: request,
        );
    expect(
      await answered(
        (request) => reply(request, 500, '{"error":"auth_deletion_failed"}'),
      ),
      AccountDeletionResult.failed,
    );
    for (final answer in <http.Response Function(http.Request)>[
      (request) => reply(request, 504, '{"message":"timeout"}'),
      (_) => throw http.ClientException('Connection closed'),
    ]) {
      expect(await answered(answer), AccountDeletionResult.unknown);
    }
  });
}
