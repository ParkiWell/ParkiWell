import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String fakeUserId = '00000000-0000-0000-0000-000000000001';

/// A cloud service that is signed in as [fakeUserId] and sends every request
/// to [answer]. Nothing reaches a network.
Future<(CloudBackendService, SupabaseClient)> fakeCloud(
  Future<http.Response> Function(http.Request request) answer,
) async {
  final client = SupabaseClient(
    'http://localhost',
    'key',
    httpClient: MockClient(answer),
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  await signIn(client, fakeUserId);
  return (CloudBackendService.withClient(client, fakeUserId), client);
}

/// Gives [client] an unexpired session of the account [userId].
Future<void> signIn(SupabaseClient client, String userId) {
  String part(Map<String, Object?> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final expires =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return client.auth.recoverSession(
    jsonEncode({
      'access_token':
          '${part({'alg': 'HS256'})}.'
          '${part({'sub': userId, 'exp': expires})}.signature',
      'token_type': 'bearer',
      'refresh_token': 'refresh',
      'expires_in': 3600,
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'app_metadata': <String, Object?>{},
        'user_metadata': <String, Object?>{},
        'created_at': '2026-01-01T00:00:00Z',
        'is_anonymous': false,
      },
    }),
  );
}

http.Response jsonReply(http.Request request, Object? body, [int code = 200]) =>
    http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
      request: request,
    );
