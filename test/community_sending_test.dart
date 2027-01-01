import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parkiwell/community/community_feed_controller.dart';
import 'package:parkiwell/config/backend_config.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_supabase.dart';

/// What [Singleton] sends to the community, and what it keeps on the device.
///
/// Run with the backend settings, because a build without them has no
/// community:
///   flutter test test/community_sending_test.dart
///     --dart-define=BACKEND_PROVIDER=supabase
///     --dart-define=SUPABASE_URL=https://example.supabase.co
///     --dart-define=SUPABASE_ANON_KEY=placeholder
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!BackendConfig.isCloudBackendEnabled) {
    test('community sending', () {}, skip: 'Needs the backend settings.');
    return;
  }

  late final Singleton singleton;
  final sent = <http.Request>[];
  bool losesAnswers = false;
  bool failsToRead = false;
  final scheduled = <String>[];
  String? nameOnServer;

  /// The members that the server lists as blocked, and the writes it got.
  final blocks = <String>{'stale'};
  final blockWrites = <String>[];
  bool refusesBlocks = false;

  http.Response answerBlocks(http.Request request) {
    final query = request.url.queryParameters;
    if (request.method == 'GET') {
      return jsonReply(request, [
        if (!'${query['blocked_id']}'.startsWith('gt.'))
          for (final member in blocks) {'blocked_id': member},
      ]);
    }
    final isBlock = request.method == 'POST';
    final member = isBlock
        ? (jsonDecode(request.body) as Map)['blocked_id'] as String
        : query['blocked_id']!.substring(3);
    blockWrites.add('${request.method} $member');
    final ignores = '${request.headers['Prefer']}'.contains(
      'ignore-duplicates',
    );
    // The table has no policy for updates.
    if (refusesBlocks || (isBlock && blocks.contains(member) && !ignores)) {
      return jsonReply(request, {'message': 'denied', 'code': '42501'}, 403);
    }
    isBlock ? blocks.add(member) : blocks.remove(member);
    return http.Response('', 201, request: request);
  }

  Future<http.Response> answer(http.Request request) async {
    if (request.url.path.endsWith('community_user_blocks')) {
      return answerBlocks(request);
    }
    if (request.url.path.endsWith('delete_account')) {
      return jsonReply(request, {'ok': true});
    }
    final isCommunity = request.url.path.startsWith('/rest/v1/community_');
    if (request.method == 'POST' && isCommunity) {
      sent.add(request);
      if (losesAnswers) throw const FormatException('The answer was cut off');
      final name = (jsonDecode(request.body) as Map)['user_name'];
      return jsonReply(request, [
        {'user_name': nameOnServer ?? name},
      ], 201);
    }
    if (isCommunity && failsToRead) {
      return jsonReply(request, {'message': 'denied', 'code': '42501'}, 403);
    }
    if (request.url.path == '/rest/v1/users') {
      return jsonReply(request, {'id': fakeUserId, 'name': 'Ada'});
    }
    return jsonReply(request, <Object?>[]);
  }

  const cacheKey = 'parkiwell_community_cache_v1';
  const pendingKey = 'community_pending_block_ops_v1';

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    // What an earlier run of the app left behind.
    Map<String, String> sentAt(Duration age) => {
      'id': 'id-${age.inHours}',
      'sent_at': DateTime.now().subtract(age).toIso8601String(),
    };
    final saved = await EncryptedCacheStore().seal(
      jsonEncode({
        'unconfirmed': {
          'post:Sent before the restart': sentAt(const Duration(hours: 1)),
          'post:Sent last week': sentAt(const Duration(hours: 168)),
        },
      }),
    );
    SharedPreferences.setMockInitialValues({
      MedicationReminderService.enabledKey: true,
      'parkiwell_account_mode_v1': 'account',
      cacheKey: saved,
      // The community content is read after the records.
      'parkiwell_local_cache_v1': await EncryptedCacheStore().seal('{}'),
      'community_blocked_users_v1': ['stale'],
      pendingKey: ['unblock|stale'],
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (_) async => 'America/New_York',
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async {
        if (call.method == 'zonedSchedule') {
          scheduled.add((call.arguments as Map)['body'] as String);
          return null;
        }
        return switch (call.method) {
          'pendingNotificationRequests' => <Object?>[],
          'cancel' => null,
          _ => true,
        };
      },
    );
    await Supabase.initialize(
      url: BackendConfig.supabaseUrl,
      publishableKey: BackendConfig.supabaseAnonKey,
      httpClient: MockClient(answer),
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
    await signIn(Supabase.instance.client, fakeUserId);
    singleton = Singleton();
    await singleton.initialize();
    expect(singleton.hasFullAccount, isTrue);
  });

  setUp(() {
    sent.clear();
    losesAnswers = false;
    failsToRead = false;
    nameOnServer = null;
    refusesBlocks = false;
    blockWrites.clear();
  });

  String idOf(http.Request request) {
    final body = jsonDecode(request.body);
    return ((body is List ? body.single : body) as Map)['id'] as String;
  }

  test('a post that is sent again keeps its id', () async {
    losesAnswers = true;
    expect(await singleton.createCommunityPost(content: 'Hello all'), isFalse);
    losesAnswers = false;
    expect(await singleton.createCommunityPost(content: 'Hello all'), isTrue);
    expect(sent.map(idOf).toSet(), hasLength(1));
    expect(singleton.communityPosts, hasLength(1));

    // The same words on purpose, after the first post went through.
    expect(await singleton.createCommunityPost(content: 'Hello all'), isTrue);
    expect(sent.map(idOf).toSet(), hasLength(2));
  });

  test('a post that was sent before a restart keeps its id', () async {
    await singleton.createCommunityPost(content: 'Sent before the restart');
    await singleton.createCommunityPost(content: 'Sent last week');
    expect(idOf(sent.first), 'id-1');
    expect(idOf(sent.last), isNot('id-168'), reason: 'This is a new post.');

    losesAnswers = true;
    sent.clear();
    await singleton.createCommunityPost(content: 'Is it there?');
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(cacheKey)!;
    expect(stored, isNot(contains('Is it there?')));
    final opened = jsonDecode((await EncryptedCacheStore().open(stored))!);
    final unconfirmed = (opened as Map)['unconfirmed'] as Map;
    expect(unconfirmed.keys, ['post:Is it there?']);
    expect((unconfirmed['post:Is it there?'] as Map)['id'], idOf(sent.first));
  });

  test('shows the public name that the server stored', () async {
    nameOnServer = 'Member';
    await singleton.createCommunityPost(content: 'With another name');
    expect(singleton.communityPosts.first['user_name'], 'Member');
    await singleton.createCommunityComment(postId: 'n', content: 'Hello');
    expect(singleton.communityComments['n']!.single['user_name'], 'Member');
  });

  group('blocks', () {
    Future<List<String>?> pending() async =>
        (await SharedPreferences.getInstance()).getStringList(pendingKey);

    /// Waits for the write, which the person does not wait for.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 300));

    test('an old entry cannot undo a newer block', () async {
      // The entry says "unblock", and the list on this device says "blocked".
      expect(await singleton.blockedUserIds(), {'stale'});
      expect(blocks, {'stale'});
      expect(await pending(), isEmpty);
    });

    test('only the last choice about a member is kept and sent', () async {
      refusesBlocks = true;
      await singleton.unblockCommunityUser('stale');
      await settle();
      expect(await pending(), ['unblock|stale']);
      await singleton.blockCommunityUser('stale');
      await settle();
      expect(await pending(), ['block|stale']);

      refusesBlocks = false;
      await singleton.unblockCommunityUser('stale');
      await settle();
      expect(await pending(), isEmpty);
      expect(blocks, isEmpty);

      // One after the other, without waiting for the server.
      await singleton.blockCommunityUser('stale');
      await singleton.unblockCommunityUser('stale');
      await singleton.blockCommunityUser('stale');
      await settle();
      expect(await pending(), isEmpty);
      expect(blocks, {'stale'});
    });

    test('blocked members keep their names after a restart', () async {
      Future<Map<String, String>> listed() async {
        final feed = CommunityFeedController(singleton: singleton);
        await feed.refresh();
        final names = {...feed.blockedMembers};
        feed.dispose();
        return names;
      }

      final feed = CommunityFeedController(singleton: singleton);
      await feed.block('user-1', 'Member-100001');
      await feed.block('user-2', 'Member-100002');
      feed.dispose();
      await settle();
      expect(await listed(), {
        'stale': 'Blocked member 1',
        'user-1': 'Member-100001',
        'user-2': 'Member-100002',
      });

      final prefs = await SharedPreferences.getInstance();
      Future<Object?> stored() async {
        final text = await EncryptedCacheStore().open(
          prefs.getString(cacheKey)!,
        );
        return (jsonDecode(text!) as Map)['blocked_names'];
      }

      expect(await stored(), {
        'user-1': 'Member-100001',
        'user-2': 'Member-100002',
      });
      await singleton.unblockCommunityUser('user-1');
      await singleton.unblockCommunityUser('user-2');
      await settle();
      expect(await stored(), isEmpty);
    });

    test('a member who is already blocked can be blocked again', () async {
      blocks.add('elsewhere');
      await singleton.blockCommunityUser('elsewhere');
      await settle();
      expect(blockWrites, ['POST elsewhere']);
      expect(await pending(), isEmpty);
    });
  });

  test('a comment that is sent again keeps its id', () async {
    Future<bool> send(String post) =>
        singleton.createCommunityComment(postId: post, content: 'Thank you');
    losesAnswers = true;
    expect(await send('a'), isFalse);
    losesAnswers = false;
    expect(await send('b'), isTrue);
    expect(await send('a'), isTrue);
    expect(sent.map(idOf).toSet(), hasLength(2));
    expect(singleton.communityComments['a'], hasLength(1));
  });

  test(
    'comments that fail to load report it and keep the saved ones',
    () async {
      singleton.communityComments['c'] = [
        {'id': 'c1', 'content': 'Saved'},
      ];
      failsToRead = true;
      singleton.consumeLastCommunityError();
      expect(await singleton.loadCommunityComments('c'), hasLength(1));
      expect(singleton.consumeLastCommunityError(), isNotNull);

      expect(await singleton.findCommunityPosts(limit: 10), isNull);
    },
  );

  test('drafts are encrypted on the device', () async {
    await singleton.saveCommunityDraft('post', 'My hands shake at night');
    expect(singleton.communityDraft('post'), 'My hands shake at night');
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('parkiwell_community_cache_v1')!;
    expect(stored, isNot(contains('hands')));
    for (var i = 0; i < 25; i++) {
      await singleton.saveCommunityDraft('comment:$i', 'Text');
    }
    expect(singleton.communityDraft('comment:4'), isEmpty);
    expect(singleton.communityDraft('comment:24'), 'Text');
  });

  test('a schedule that changes anywhere sets its reminders', () async {
    scheduled.clear();
    singleton.schedule = [
      ['Levodopa', '', 'Everyday', '08:00'],
    ];
    singleton.notifyListeners();
    // Reading the time zone database takes a moment the first time.
    for (var i = 0; i < 50 && scheduled.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(scheduled, [
      'Levodopa is on your schedule. Open ParkiWell to record your dose or '
          "check whether it's already recorded.",
    ]);
    singleton.notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(scheduled, hasLength(1));
  });

  /// Signs in again after the account of the last test ended.
  Future<void> signInAgain() async {
    await signIn(Supabase.instance.client, fakeUserId);
    CloudBackendService().useVerifiedAccount(
      const CloudAuthProfile(userId: fakeUserId),
    );
    expect(singleton.hasFullAccount, isTrue);
  }

  Future<void> leaveTraces() async {
    losesAnswers = true;
    await singleton.createCommunityPost(content: 'Private and unconfirmed');
    expect(sent, hasLength(1));
    losesAnswers = false;
    await singleton.saveCommunityDraft('post', 'Private');
    final reminders = MedicationReminderService();
    await reminders.setRemindersEnabled(true);
    await reminders.setHidesNames(false);
    await reminders.setReminderTime(const TimeOfDay(hour: 7, minute: 5));
  }

  Future<void> expectNoTraces() async {
    expect(singleton.communityDraft('post'), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(cacheKey), isNull);
    expect(
      prefs.getKeys().where((key) => key.startsWith('medication_reminder')),
      isEmpty,
    );
    // The next person stores something, and nothing of the last one is in it.
    await singleton.saveCommunityDraft('comment:x', 'Mine');
    final opened = await EncryptedCacheStore().open(prefs.getString(cacheKey)!);
    expect(opened, isNot(contains('Private')));
  }

  test('signing out leaves nothing for the next person', () async {
    await leaveTraces();
    await singleton.signOut();
    await expectNoTraces();
  });

  test('deleting the account leaves nothing for the next person', () async {
    await signInAgain();
    await leaveTraces();
    expect(await singleton.deleteAccount(), isTrue);
    await expectNoTraces();
  });

  test('erasing the data of a guest leaves nothing either', () async {
    expect(singleton.hasFullAccount, isFalse);
    await singleton.saveCommunityDraft('post', 'Private');
    await MedicationReminderService().setHidesNames(false);
    expect(await singleton.eraseDevice(), isTrue);
    await expectNoTraces();
  });

  test('a refused entry does not hold back the list of the server', () async {
    await signInAgain();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('community_blocked_users_v1', ['refused']);
    await prefs.setStringList(pendingKey, ['block|refused']);
    blocks
      ..clear()
      ..add('from another device');
    refusesBlocks = true;
    expect(await singleton.blockedUserIds(), {
      'from another device',
      'refused',
    });
    expect(prefs.getStringList(pendingKey), ['block|refused']);
  });
}
