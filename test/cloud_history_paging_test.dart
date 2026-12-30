import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_supabase.dart';

/// Answers one table request as PostgREST does, with at most [cap] rows.
http.Response _page(
  http.Request request,
  List<Map<String, Object?>> rows, {
  required int cap,
}) {
  final query = request.url.queryParameters;
  final key = query['order']!.split('.').first;
  final after = query[key]?.replaceFirst('gt.', '');
  final sorted =
      rows
          .where(
            (row) =>
                after == null || (row[key]! as String).compareTo(after) > 0,
          )
          .toList()
        ..sort((a, b) => (a[key]! as String).compareTo(b[key]! as String));
  return jsonReply(
    request,
    sorted.take(min(cap, int.parse(query['limit']!))).toList(),
  );
}

List<Map<String, Object?>> _rows(int count, {String key = 'id'}) => [
  for (var i = 0; i < count; i++) {key: 'row-${i.toString().padLeft(6, '0')}'},
]..shuffle(Random(1));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final loads =
      <
        String,
        Future<List<Map<String, dynamic>>> Function(CloudBackendService)
      >{
        'logs': (cloud) => cloud.getLogs(fakeUserId),
        'schedules': (cloud) => cloud.getSchedules(fakeUserId),
        'recovery_sessions': (cloud) => cloud.getRecoverySessions(fakeUserId),
        'medication_events': (cloud) => cloud.getMedicationEvents(fakeUserId),
        'motion_sessions': (cloud) => cloud.getMotionSessions(fakeUserId),
      };

  loads.forEach((table, load) {
    test('$table: reads past a server limit below the page size', () async {
      final rows = _rows(6203);
      final requests = <http.Request>[];
      final (cloud, _) = await fakeCloud((request) async {
        requests.add(request);
        return _page(request, rows, cap: 700);
      });

      final result = await load(cloud);

      expect(result.map((row) => row['id']).toSet(), hasLength(6203));
      expect(result, hasLength(6203));
      expect(requests, hasLength(10), reason: 'nine pages and the empty one');
      for (final request in requests) {
        expect(request.url.path, '/rest/v1/$table');
        expect(request.url.queryParameters['user_id'], 'eq.$fakeUserId');
      }
    });

    test('$table: a failed second page fails the whole load', () async {
      var requests = 0;
      final (cloud, _) = await fakeCloud((request) async {
        requests++;
        return requests == 1
            ? _page(request, _rows(50), cap: 20)
            : jsonReply(request, {'message': 'denied', 'code': '42501'}, 403);
      });
      await expectLater(load(cloud), throwsA(isA<PostgrestException>()));
    });

    test('$table: another account between two pages fails the load', () async {
      late SupabaseClient client;
      var requests = 0;
      final (cloud, created) = await fakeCloud((request) async {
        requests++;
        if (requests == 2) {
          await signIn(client, '00000000-0000-0000-0000-000000000002');
          // Row level security hides the rows of the first account.
          return jsonReply(request, <Object?>[]);
        }
        return _page(request, _rows(50), cap: 20);
      });
      client = created;
      await expectLater(load(cloud), throwsStateError);
    });
  });

  test('a server that ignores the page filter ends the load', () async {
    var requests = 0;
    final (cloud, _) = await fakeCloud((request) async {
      requests++;
      return jsonReply(request, [
        {'id': 'same'},
      ]);
    });
    await expectLater(cloud.getLogs(fakeUserId), throwsStateError);
    expect(requests, 2);
  });

  test('ids that the database sorts in its own way are all read', () async {
    final pages = [
      ['a-b', 'aB'],
      ['ab', 'B'],
      <String>[],
    ];
    final (cloud, _) = await fakeCloud(
      (request) async => jsonReply(request, [
        for (final id in pages.removeAt(0)) {'id': id},
      ]),
    );
    expect(await cloud.getLogs(fakeUserId), hasLength(4));
  });

  test('a temporary failure repeats only its own page', () async {
    var requests = 0;
    final (cloud, _) = await fakeCloud((request) async {
      requests++;
      if (requests == 2) throw http.ClientException('Connection reset');
      return _page(request, _rows(50), cap: 20);
    });
    expect(await cloud.getLogs(fakeUserId), hasLength(50));
    expect(requests, 5);
  });

  test('an account without records has an empty history', () async {
    final (cloud, _) = await fakeCloud(
      (request) async => jsonReply(request, <Object?>[]),
    );
    expect(await cloud.getLogs(fakeUserId), isEmpty);
  });

  test('reads every blocked member', () async {
    final (cloud, _) = await fakeCloud(
      (request) async =>
          _page(request, _rows(1500, key: 'blocked_id'), cap: 1000),
    );
    expect(await cloud.getBlockedUserIds(fakeUserId), hasLength(1500));
  });

  group('motion session deletions', () {
    test('asks about every local session in groups of 60', () async {
      final asked = <String>[];
      final (cloud, _) = await fakeCloud((request) async {
        final ids =
            (jsonDecode(request.body) as Map)['p_local_ids'] as List<Object?>;
        expect(ids.length, lessThanOrEqualTo(60));
        asked.addAll(ids.cast<String>());
        return jsonReply(request, {
          'cutoff': '2026-12-0${asked.length ~/ 60 + 1}T00:00:00Z',
          'deleted_ids': [ids.last],
        });
      });
      final ids = [for (var i = 0; i < 130; i++) 'session-$i'];
      final result = await cloud.getMotionSessionDeletions(ids);
      expect(asked, ids);
      expect(result.deletedIds, {'session-59', 'session-119', 'session-129'});
      expect(result.cutoff, DateTime.utc(2026, 12, 3));
    });

    test('reads the cutoff without local sessions', () async {
      final (cloud, _) = await fakeCloud(
        (request) async => jsonReply(request, {
          'cutoff': '2026-12-01T00:00:00Z',
          'deleted_ids': <String>[],
        }),
      );
      final result = await cloud.getMotionSessionDeletions([]);
      expect(result.cutoff, DateTime.utc(2026, 12));
      expect(result.deletedIds, isEmpty);
    });
  });
}
