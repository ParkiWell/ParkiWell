import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_supabase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<http.Request> requestOf(
    Future<Object?> Function(CloudBackendService cloud) call,
  ) async {
    late http.Request sent;
    final (cloud, _) = await fakeCloud((request) async {
      sent = request;
      return jsonReply(request, <Object?>[]);
    });
    await call(cloud);
    return sent;
  }

  test('search, topic, and author filter on the server', () async {
    final request = await requestOf(
      (cloud) => cloud.getCommunityPosts(
        limit: 100,
        search: ' tai chi ',
        topic: 'Exercise Tips',
        authorId: fakeUserId,
        before: DateTime.utc(2026, 12, 1),
      ),
    );
    final query = request.url.queryParametersAll;
    expect(query['or'], [
      '(content.ilike."%tai chi%",user_name.ilike."%tai chi%",'
          'category.ilike."%tai chi%")',
    ]);
    expect(query['category'], ['eq.Exercise Tips']);
    expect(query['user_id'], ['eq.$fakeUserId']);
    expect(query['created_at'], ['lt.2026-12-01T00:00:00.000Z']);
    expect(query['order'], ['created_at.desc.nullslast']);
    expect(query['limit'], ['100']);
  });

  test('a general post can have no topic', () async {
    final request = await requestOf(
      (cloud) => cloud.getCommunityPosts(topic: 'General', search: 'walk'),
    );
    expect(request.url.queryParametersAll['or'], hasLength(2));
    expect(
      request.url.queryParametersAll['or'],
      contains('(category.eq.General,category.is.null)'),
    );
  });

  test('the oldest posts page forward in time', () async {
    final request = await requestOf(
      (cloud) => cloud.getCommunityPosts(
        oldestFirst: true,
        before: DateTime.utc(2026),
      ),
    );
    final query = request.url.queryParameters;
    expect(query['created_at'], startsWith('gt.'));
    expect(query['order'], startsWith('created_at.asc'));
  });

  test('a search text cannot add a filter or a wildcard', () {
    expect(CloudBackendService.searchPattern('100%'), r'"%100\\%%"');
    expect(CloudBackendService.searchPattern('a_b'), r'"%a\\_b%"');
    expect(CloudBackendService.searchPattern('a*b'), '"%a_b%"');
    expect(
      CloudBackendService.searchPattern('x",user_id.eq.1,content.ilike."'),
      r'"%x\",user\\_id.eq.1,content.ilike.\"%"',
    );
    expect(CloudBackendService.searchPattern(r'\'), r'"%\\\\%"');
  });

  test('a long thread keeps its newest comments, oldest first', () async {
    late http.Request sent;
    final (cloud, _) = await fakeCloud((request) async {
      sent = request;
      return jsonReply(request, [
        {'id': 'newer'},
        {'id': 'older'},
      ]);
    });
    final comments = await cloud.getCommunityComments('post');
    expect(sent.url.queryParameters['order'], startsWith('created_at.desc'));
    expect(comments.map((row) => row['id']), ['older', 'newer']);
  });

  test('comments that fail to load are not an empty thread', () async {
    final (cloud, _) = await fakeCloud(
      (request) async =>
          jsonReply(request, {'message': 'denied', 'code': '42501'}, 403),
    );
    await expectLater(
      cloud.getCommunityComments('post'),
      throwsA(isA<PostgrestException>()),
    );
  });
}
