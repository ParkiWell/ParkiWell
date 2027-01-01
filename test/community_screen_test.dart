import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/community.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/community/community_feed_controller.dart';
import 'package:parkiwell/community/community_feed_view.dart';
import 'package:parkiwell/community/community_models.dart';
import 'package:parkiwell/community/community_widgets.dart';
import 'package:parkiwell/legal/legal_document_screen.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/services/content_filter.dart';
import 'package:parkiwell/settings/community_privacy_page.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_feedback.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'real_font.dart';
import 'semantics_roles.dart';
import 'whole_words.dart';
import 'phone.dart';

/// The community members of [Singleton] without a backend.
class _FakeSingleton extends Fake with ChangeNotifier implements Singleton {
  @override
  bool hasFullAccount = true;
  @override
  bool isCloudConfigured = true;
  @override
  bool isGuest = false;
  @override
  bool isOnline = true;
  @override
  String? cloudSessionUserId = 'me';
  @override
  String image = '';
  @override
  bool hasMoreCommunityPosts = false;
  @override
  Future<int> loadOlderCommunityPosts({int limit = 50}) async {
    calls.add('older');
    if (!succeeds) error = "Couldn't load older posts.";
    return 0;
  }

  @override
  final List<Map<String, dynamic>> communityPosts = [];

  final List<Map<String, dynamic>> comments = [];
  String? commentsError;
  final Set<String> blocked = {};
  final List<String> calls = [];
  String? error;
  String? support;

  bool succeeds = true;

  final Map<String, String> drafts = {};

  /// Posts that only the server has.
  final List<Map<String, dynamic>> onServer = [];
  bool searchWorks = true;

  @override
  String communityDraft(String key) => drafts[key] ?? '';

  @override
  Future<void> saveCommunityDraft(String key, String text) async {
    text.trim().isEmpty ? drafts.remove(key) : drafts[key] = text;
  }

  @override
  Future<List<Map<String, dynamic>>?> findCommunityPosts({
    required int limit,
    String search = '',
    String? topic,
    bool onlyMine = false,
    bool oldestFirst = false,
    DateTime? after,
  }) async {
    calls.add('find $search ${topic ?? 'any'}${after == null ? '' : ' more'}');
    if (!searchWorks) return null;
    DateTime time(Map<String, dynamic> post) =>
        DateTime.parse(post['created_at'] as String);
    final posts =
        [...communityPosts, ...onServer]
            .where(
              (post) =>
                  '${post['content']}'.contains(search) &&
                  (topic == null || post['category'] == topic) &&
                  (!onlyMine || post['user_id'] == cloudSessionUserId) &&
                  (after == null ||
                      (oldestFirst
                          ? time(post).isAfter(after)
                          : time(post).isBefore(after))),
            )
            .toList()
          ..sort(
            (a, b) => oldestFirst
                ? time(a).compareTo(time(b))
                : time(b).compareTo(time(a)),
          );
    return posts.take(limit).toList();
  }

  /// Holds back the answer to a save until a test completes it.
  Completer<bool>? gate;

  /// Each post is an hour older than the one before.
  void addPost(String id, String author, {String topic = 'General'}) =>
      communityPosts.add(_row(id, author, topic, communityPosts.length));

  void addOnServer(String id, String author, {String topic = 'General'}) =>
      onServer.add(_row(id, author, topic, 100 + onServer.length));

  static Map<String, dynamic> _row(
    String id,
    String author,
    String topic,
    int hours,
  ) => {
    'id': id,
    'user_id': author,
    'user_name': 'Member $author',
    'content': 'Words of $id',
    'category': topic,
    'likes': 2,
    'created_at': DateTime.now()
        .subtract(Duration(hours: hours))
        .toIso8601String(),
  };

  Future<bool> _save(String call) async {
    calls.add(call);
    return gate == null ? succeeds : gate!.future;
  }

  @override
  Future<List<Map<String, dynamic>>> loadCommunityPosts({
    int limit = 50,
  }) async {
    calls.add('load');
    return communityPosts;
  }

  @override
  Future<Set<String>> blockedUserIds() async => blocked;

  @override
  Set<String> get knownBlockedIds => blocked;

  @override
  String name = 'Rosa';

  @override
  Future<bool> getCommunityUseRealName() async => false;

  @override
  final Map<String, String> blockedMemberNames = {};

  @override
  Future<void> blockCommunityUser(String userId, {String? name}) async {
    blocked.add(userId);
    if (name != null) blockedMemberNames[userId] = name;
  }

  @override
  Future<void> unblockCommunityUser(String userId) async {
    blocked.remove(userId);
    notifyListeners();
  }

  @override
  Future<bool> likeCommunityPost(String postId) => _save('like');

  @override
  Future<bool> unlikeCommunityPost(String postId) => _save('unlike');

  @override
  Future<bool> reportCommunityPost(String postId, {String? reason}) =>
      _save('report $postId');

  @override
  Future<bool> deleteCommunityPost(String postId) => _save('delete $postId');

  @override
  Future<bool> deleteCommunityComment({
    required String postId,
    required String commentId,
  }) async {
    comments.removeWhere((comment) => comment['id'] == commentId);
    return _save('delete comment $commentId');
  }

  @override
  Future<bool> createCommunityPost({
    required String content,
    String? category,
  }) => _save('post $category: $content');

  @override
  Future<bool> createCommunityComment({
    required String postId,
    required String content,
  }) => _save('comment $content');

  @override
  Future<List<Map<String, dynamic>>> loadCommunityComments(
    String postId,
  ) async {
    error = commentsError;
    return [...comments];
  }

  @override
  Future<String> communityDisplayName() async => 'Member-123456';

  @override
  String? consumeLastCommunityError() {
    final taken = error;
    error = null;
    return taken;
  }

  @override
  String? consumeLastCommunitySupportMessage() {
    final taken = support;
    support = null;
    return taken;
  }
}

/// Stands for the phone app, and records what it was asked to call.
class _FakePhone {
  _FakePhone(WidgetTester tester) {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'canLaunch') return canCall;
      calls.add((call.arguments as Map<Object?, Object?>)['url']! as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  bool canCall = true;
  final List<String> calls = [];
}

void main() {
  late _FakeSingleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = _FakeSingleton()
      ..addPost('mine', 'me')
      ..addPost('theirs', 'other', topic: 'Questions');
  });

  Future<void> pumpCommunity(
    WidgetTester tester, {
    bool showing = true,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: TickerMode(
                enabled: showing,
                child: CommunityScreen(singleton: singleton),
              ),
            ),
          ),
        ),
      ),
    );
    // The first frame starts the entrance, and the second one ends it.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('without an account', () {
    setUp(() {
      singleton
        ..hasFullAccount = false
        ..isGuest = true;
    });

    testWidgets('a guest can create an account or sign in', (tester) async {
      await pumpCommunity(tester);
      await tapVisible(tester, find.text('Posts'));
      await tapVisible(tester, find.text('Create an account'));
      expect(
        tester.widget<AccountScreen>(find.byType(AccountScreen)).startInSignIn,
        isFalse,
      );

      Navigator.of(tester.element(find.byType(AccountScreen))).pop();
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Sign in'));
      expect(
        tester.widget<AccountScreen>(find.byType(AccountScreen)).startInSignIn,
        isTrue,
      );
    });

    testWidgets('a guest reads what an account gives and stores', (
      tester,
    ) async {
      await pumpCommunity(tester);
      await tapVisible(tester, find.text('Posts'));
      expect(find.text('Join the community'), findsOneWidget);
      // An account cannot be had without this, so it is said before the sign-up.
      expect(
        find.textContaining('also stores your health records online'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      singleton.isGuest = false;
      await pumpCommunity(tester);
      // Someone whose session ended finds the way back where the feed was.
      expect(find.text('Join the community'), findsOneWidget);
      expect(find.textContaining('health records'), findsNothing);
    });

    testWidgets('a guest sees every resource and loads no posts', (
      tester,
    ) async {
      await pumpCommunity(tester);

      for (final title in [
        '988 crisis line',
        "Parkinson's Foundation Helpline",
        '1-800-473-4636',
        'In an emergency, call your local emergency number.',
        'Find a specialist',
        'Events calendar',
        'Daily living guides',
        'Exercise videos',
        "Parkinson's research",
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      expect(find.textContaining('24/7'), findsNothing);
      expect(singleton.calls, isEmpty);
    });

    testWidgets('the helpline says when it answers and what a call costs', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpCommunity(tester);
      for (final fact in [
        'Monday to Friday',
        '9:00 AM to 7:00 PM Eastern Time',
        'English and Spanish',
        'Toll-free',
      ]) {
        expect(find.text(fact), findsOneWidget);
      }
      expect(
        find.semantics.byLabel(
          "Call the Parkinson's Foundation Helpline, 1-800-473-4636",
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a build with no accounts says so and offers none', (
      tester,
    ) async {
      singleton.isCloudConfigured = false;
      await pumpCommunity(tester);

      expect(find.text("Parkinson's Foundation Helpline"), findsOneWidget);
      await tapVisible(tester, find.text('Posts'));
      expect(find.text("Community posts aren't available"), findsOneWidget);
      expect(find.text('Create an account'), findsNothing);
    });

    testWidgets('signing in opens the feed', (tester) async {
      await pumpCommunity(tester);
      singleton
        ..hasFullAccount = true
        ..isGuest = false
        ..notifyListeners();
      await tester.pumpAndSettle();

      expect(find.text('Words of mine'), findsOneWidget);
      expect(singleton.calls, ['load']);
    });
  });

  testWidgets('the feed loads when shown and not on every return', (
    tester,
  ) async {
    await pumpCommunity(tester, showing: false);
    expect(singleton.calls, isEmpty);

    await pumpCommunity(tester);
    await pumpCommunity(tester, showing: false);
    await pumpCommunity(tester);
    expect(singleton.calls, ['load']);
  });

  testWidgets('reporting asks first and reaches the backend', (tester) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.byTooltip('Post options').last);
    expect(find.text('Delete post'), findsNothing);
    await tapVisible(tester, find.text('Report post'));
    expect(singleton.calls, ['load']);

    await tapVisible(tester, find.text('Send report'));
    expect(singleton.calls.last, 'report theirs');
  });

  testWidgets('blocking hides the member and can be undone', (tester) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.byTooltip('Post options').last);
    await tapVisible(tester, find.text('Block member'));
    await tapVisible(tester, find.text('Block member'));
    expect(find.text('Words of theirs'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Words of theirs'), findsOneWidget);
  });

  testWidgets('a blocked member can be unblocked in community privacy', (
    tester,
  ) async {
    singleton.blocked.add('other');
    await pumpCommunity(tester);
    expect(find.text('Words of theirs'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Search and filter'));
    await tester.pumpAndSettle();
    expect(find.text('1 member'), findsOneWidget);
    await tapVisible(tester, find.text('Blocked members'));
    expect(find.byType(CommunityPrivacyPage), findsOneWidget);
    expect(find.text('Member other'), findsOneWidget);
    await tapVisible(tester, find.text('Unblock'));
    expect(singleton.blocked, isEmpty);
    expect(find.text('Member other unblocked'), findsOneWidget);
    expect(find.text('No blocked members'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Blocked members'), findsNothing);
    await tapVisible(tester, find.text('Show 2 posts'));
    expect(find.text('Words of theirs'), findsOneWidget);
  });

  testWidgets('the dialogs say where to block and where to unblock', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.byTooltip('Post options').last);
    await tapVisible(tester, find.text('Report post'));
    expect(
      find.textContaining('You can also block this member'),
      findsOneWidget,
    );
    await tapVisible(tester, find.text('Cancel'));

    await tapVisible(tester, find.byTooltip('Post options').last);
    await tapVisible(tester, find.text('Block member'));
    expect(
      find.textContaining('in Profile, under Community privacy'),
      findsOneWidget,
    );
  });

  testWidgets('each filter that is set can be taken away', (tester) async {
    await pumpCommunity(tester);
    await tester.tap(find.bySemanticsLabel('Search and filter'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Questions').last);
    await tapVisible(tester, find.text('Show 1 post'));
    expect(find.text('Words of mine'), findsNothing);
    // One filter needs no second way to take it away.
    expect(find.text('Clear filters'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Remove filter: Questions'));
    await tester.pumpAndSettle();
    expect(find.text('Words of mine'), findsOneWidget);
    expect(find.byType(FilterPill), findsNothing);
  });

  testWidgets('two filters go together', (tester) async {
    await pumpCommunity(tester);
    await tester.tap(find.bySemanticsLabel('Search and filter'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Questions').last);
    await tapVisible(tester, find.text(FeedSort.mostLiked.label));
    await tapVisible(tester, find.text('Show 1 post'));
    expect(find.byType(FilterPill), findsNWidgets(2));

    await tapVisible(tester, find.text('Clear filters'));
    expect(find.byType(FilterPill), findsNothing);
    expect(find.text('Words of mine'), findsOneWidget);
  });

  testWidgets('the refresh indicator stays clear of the actions', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tester.pumpAndSettle();
    double edge() => tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .edgeOffset;
    final button = find.widgetWithText(ModernButton, 'Write a post');
    expect(edge(), greaterThanOrEqualTo(tester.getBottomLeft(button).dy));

    final before = edge();
    await tester.tap(find.bySemanticsLabel('Search and filter'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Questions').last);
    await tapVisible(tester, find.text('Show 1 post'));
    expect(edge(), greaterThan(before));
  });

  testWidgets('a draft shows in the feed until it is published', (
    tester,
  ) async {
    singleton
      ..drafts['post'] = 'Has anyone tried'
      ..drafts['comment:theirs'] = 'I have'
      ..drafts['edit:mine'] = 'Better words';
    await pumpCommunity(tester);

    expect(find.text('Write a post'), findsNothing);
    expect(find.text('Draft: Has anyone tried'), findsOneWidget);
    expect(find.text('Comment, Draft'), findsOneWidget);
    await tapVisible(tester, find.text('Continue editing'));
    expect(find.text('Better words'), findsOneWidget);
    await tapVisible(tester, find.text('Go back to the published version'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Continue editing'), findsNothing);

    await tapVisible(tester, find.text('Continue your draft'));
    await tapVisible(tester, find.text('Publish post'));
    expect(find.text('Write a post'), findsOneWidget);
    expect(find.textContaining('Draft:'), findsNothing);

    await tapVisible(tester, find.text('Comment, Draft'));
    await tester.enterText(find.byType(TextField), '');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Comment, Draft'), findsNothing);
  });

  testWidgets('the composer opens the rules and not the start of the Terms', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Write a post'));
    await tapVisible(tester, find.text('Community rules'));
    final document = tester.widget<LegalDocumentScreen>(
      find.byType(LegalDocumentScreen),
    );
    expect(document.type, LegalDocumentType.termsOfService);
    expect(document.section, 'Community rules');
  });

  testWidgets('deleting an own post asks first', (tester) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.byTooltip('Post options').first);
    expect(find.text('Report post'), findsNothing);
    await tapVisible(tester, find.text('Delete post'));
    expect(singleton.calls, ['load']);

    await tapVisible(tester, find.widgetWithText(TextButton, 'Delete post'));
    expect(singleton.calls.last, 'delete mine');
    expect(find.text('Words of mine'), findsNothing);
  });

  testWidgets('a member deletes their own comment and reports others', (
    tester,
  ) async {
    singleton.comments.addAll([
      {'id': 'c1', 'user_id': 'me', 'content': 'My comment'},
      {'id': 'c2', 'user_id': 'other', 'content': 'Their comment'},
    ]);
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);

    await tester.tap(find.byTooltip('Comment options').last);
    await tester.pumpAndSettle();
    expect(find.text('Report comment'), findsOneWidget);
    expect(find.text('Delete comment'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Comment options').first);
    await tester.pumpAndSettle();
    expect(find.text('Report comment'), findsNothing);
    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    expect(singleton.calls, isNot(contains('delete comment c1')));

    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    expect(singleton.calls, contains('delete comment c1'));
    expect(find.text('My comment'), findsNothing);
    expect(find.text('Their comment'), findsOneWidget);
  });

  testWidgets('comments that did not load are not called missing', (
    tester,
  ) async {
    singleton
      ..communityPosts[1]['comment_count'] = 2
      ..commentsError = 'failed';
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('2 comments'));
    expect(find.text("Couldn't load comments"), findsOneWidget);
    expect(find.text('No comments yet'), findsNothing);

    singleton
      ..commentsError = null
      ..comments.add({'id': 'c1', 'user_id': 'other', 'content': 'Hello'});
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
  });

  testWidgets('saved comments are named as saved', (tester) async {
    singleton
      ..isOnline = false
      ..comments.add({'id': 'c1', 'user_id': 'other', 'content': 'Hello'});
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);
    expect(find.text('Hello'), findsOneWidget);
    expect(
      find.text("You're offline. Showing saved comments."),
      findsOneWidget,
    );
  });

  testWidgets('an unsent comment is there again, a sent one is not', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);
    expect(find.text('Commenting as Member-123456'), findsOneWidget);
    expect(find.text('Write a comment'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Half a thought');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await tapVisible(tester, find.text('Comment, Draft'));
    expect(find.text('Half a thought'), findsOneWidget);
    await tester.tap(find.text('Post comment'));
    await tester.pumpAndSettle();
    expect(singleton.drafts, isEmpty);
    expect(find.text('Half a thought'), findsNothing);
  });

  testWidgets('large text names the identity above the comments', (
    tester,
  ) async {
    // The sheet takes the text size of the device.
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);
    expect(
      find.bySemanticsLabel('Commenting as Member-123456'),
      findsOneWidget,
    );
  });

  testWidgets('a comment over the limit stays whole and cannot be sent', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);
    await tester.enterText(find.byType(TextField), 'a' * 2001);
    await tester.pump();
    expect(find.text('Shorten the comment by 1 character.'), findsOneWidget);
    await tester.tap(find.text('Post comment'));
    await tester.pump();
    expect(singleton.calls, ['load']);
  });

  testWidgets('a member can be blocked from a comment', (tester) async {
    singleton.comments.add({
      'id': 'c1',
      'user_id': 'other',
      'user_name': 'Member other',
      'content': 'Their comment',
    });
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);
    await tester.tap(find.byTooltip('Comment options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block member'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block member'));
    await tester.pumpAndSettle();
    expect(singleton.blocked, {'other'});
    expect(find.text('Their comment'), findsNothing);
  });

  testWidgets('a draft post is kept with its topic, or deleted', (
    tester,
  ) async {
    Future<void> leave(String answer) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }

    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Write a post'));
    await tester.enterText(find.byType(TextField), 'Almost done');
    await tapVisible(tester, find.text('Questions'));
    await leave('Save draft');

    await tapVisible(tester, find.text('Continue your draft'));
    expect(find.text('Almost done'), findsOneWidget);
    await tester.tap(find.text('Publish post'));
    await tester.pumpAndSettle();
    expect(singleton.calls.last, 'post Questions: Almost done');
    expect(singleton.drafts, isEmpty);

    await tapVisible(tester, find.text('Write a post'));
    await tester.enterText(find.byType(TextField), 'Never mind');
    await tester.pump();
    await leave('Delete draft');
    expect(singleton.drafts, isEmpty);
  });

  testWidgets('an edit that the system interrupted is offered again', (
    tester,
  ) async {
    Future<void> openEdit() async {
      await tapVisible(tester, find.byTooltip('Post options').first);
      await tapVisible(tester, find.text('Edit post'));
    }

    String text() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;

    await pumpCommunity(tester);
    await openEdit();
    expect(find.text('Go back to the published version'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Better words');
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // The system ends the app here, so nothing asks about the draft.
    await tester.pumpWidget(const SizedBox());

    await pumpCommunity(tester);
    await openEdit();
    expect(text(), 'Better words');
    expect(find.textContaining('your unpublished changes'), findsOneWidget);
    await tapVisible(tester, find.text('Go back to the published version'));
    expect(text(), 'Words of mine');
    expect(find.text('Go back to the published version'), findsNothing);
    expect(singleton.drafts, isEmpty);
  });

  testWidgets('pasted text over the limit says how much to remove', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Write a post'));
    await tester.enterText(find.byType(TextField), 'a' * 430);
    await tester.pump();
    expect(find.text('Shorten the post by 10 characters.'), findsOneWidget);
    await tester.tap(find.text('Publish post'));
    await tester.pump();
    expect(singleton.calls, ['load']);
  });

  testWidgets('no match, failed search, and offline read differently', (
    tester,
  ) async {
    await pumpCommunity(tester);
    final feed = tester
        .widget<CommunityFeedView>(find.byType(CommunityFeedView))
        .feed;
    Future<void> filter() async {
      feed
        ..clearFilters()
        ..filterByTopic('Speech Therapy');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
    }

    await filter();
    expect(find.text('No matching posts'), findsOneWidget);
    singleton.searchWorks = false;
    await filter();
    expect(find.text("Couldn't search posts"), findsOneWidget);
    singleton.isOnline = false;
    await filter();
    expect(find.text("You're offline"), findsOneWidget);
  });

  testWidgets('a rejected post stays in the composer with the reason', (
    tester,
  ) async {
    await pumpCommunity(tester);
    await tester.tap(find.text('Write a post'));
    await tester.pumpAndSettle();
    expect(find.text('Posting as Member-123456'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    singleton
      ..succeeds = false
      ..error = 'You are posting quite often.';
    await tester.tap(find.text('Publish post'));
    await tester.pumpAndSettle();

    expect(singleton.calls.last, 'post General: Hello');
    expect(find.text('You are posting quite often.'), findsOneWidget);
    expect(find.text('Hello'), findsOneWidget);
  });

  testWidgets('crisis support shows inside the comment sheet', (tester) async {
    await pumpCommunity(tester);
    await tapVisible(tester, find.text('Comment').first);
    await tester.enterText(find.byType(TextField), 'I am struggling');
    await tester.pump();
    singleton.support = 'You are not alone.';
    await tester.tap(find.text('Post comment'));
    await tester.pumpAndSettle();

    expect(singleton.calls.last, 'comment I am struggling');
    expect(find.text('You are not alone.').hitTestable(), findsOneWidget);

    final phone = _FakePhone(tester)..canCall = false;
    await tapVisible(tester, find.text('Call the 988 crisis line'));
    expect(phone.calls, isEmpty);
    expect(
      find.text("This device can't make calls. Dial 988 from a phone."),
      findsOneWidget,
    );
    phone.canCall = true;
    await tapVisible(tester, find.text('Call the 988 crisis line'));
    expect(phone.calls, ['tel:988']);
    expect(find.textContaining("can't make calls"), findsNothing);

    // The next comment leaves the way to help where it is.
    await tester.enterText(find.byType(TextField), 'Thank you');
    await tester.pump();
    await tapVisible(tester, find.text('Post comment'));
    expect(singleton.calls.last, 'comment Thank you');
    expect(find.text('You are not alone.'), findsOneWidget);
  });

  group('crisis support after a post', () {
    Future<void> post(WidgetTester tester) async {
      await tester.tap(find.text('Write a post'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'I am struggling');
      await tester.pump();
      singleton.support = ContentModerationService.crisisMessage;
      await tester.ensureVisible(find.text('Publish post'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publish post'));
      await tester.pumpAndSettle();
      expect(singleton.calls.last, 'post General: I am struggling');
    }

    Finder support() => find.textContaining("You're not alone.");

    testWidgets('stays until it is closed and calls 988', (tester) async {
      final phone = _FakePhone(tester);
      await pumpCommunity(tester);
      await post(tester);
      await tester.pump(const Duration(minutes: 5));
      await tester.pumpAndSettle();
      expect(support().hitTestable(), findsOneWidget);

      await tester.tap(find.text('Call the 988 crisis line').hitTestable());
      await tester.pumpAndSettle();
      expect(phone.calls, ['tel:988']);
      expect(support(), findsOneWidget);

      phone.canCall = false;
      await tester.tap(find.text('Call the 988 crisis line').hitTestable());
      await tester.pumpAndSettle();
      expect(find.textContaining('Dial 988 from a phone.'), findsOneWidget);
      expect(support(), findsOneWidget);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(support(), findsNothing);
      expect(find.text('Post published'), findsOneWidget);
    });

    testWidgets('outlasts other messages, and the newest one follows', (
      tester,
    ) async {
      await pumpCommunity(tester);
      await post(tester);
      final messenger = tester.state<ScaffoldMessengerState>(
        find.byType(ScaffoldMessenger).first,
      );
      showAppMessageOn(messenger, 'Report sent');
      showAppMessageOn(messenger, 'Levodopa marked as taken', onUndo: () {});
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(support().hitTestable(), findsOneWidget);
      expect(find.text('Levodopa marked as taken'), findsNothing);

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(support(), findsNothing);
      expect(find.text('Report sent'), findsNothing);
      expect(find.text('Levodopa marked as taken'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 13));

      // An ordinary message still makes room for the next one.
      showAppMessageOn(messenger, 'Report sent');
      await tester.pumpAndSettle();
      showAppMessageOn(messenger, 'Comment deleted');
      await tester.pumpAndSettle();
      expect(find.text('Report sent'), findsNothing);
      expect(find.text('Comment deleted'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 13));
    });

    testWidgets('stays when the symptom form opens', (tester) async {
      await pumpCommunity(tester);
      await post(tester);
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .push(
              MaterialPageRoute<void>(builder: (_) => const EditLogScreen()),
            ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EditLogScreen), findsOneWidget);
      expect(support().hitTestable(), findsOneWidget);
    });

    testWidgets('is there once when a post is sent again', (tester) async {
      await pumpCommunity(tester);
      singleton
        ..succeeds = false
        ..error = 'Try again.';
      await post(tester);
      singleton.support = ContentModerationService.crisisMessage;
      await tester.tap(find.text('Publish post'));
      await tester.pumpAndSettle();
      expect(support(), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(support(), findsNothing);
    });

    testWidgets('fits a small phone with the largest text', (tester) async {
      await loadAppFont();
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (final textScale in [1.0, 3.12]) {
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        await tester.pumpWidget(const SizedBox());
        await pumpCommunity(tester);
        await post(tester);
        final screen = Offset.zero & const Size(320, 568);
        for (final label in ['Call the 988 crisis line', 'Close']) {
          final button = find.text(label).hitTestable();
          expect(button, findsOneWidget, reason: '$label at $textScale');
          final box = tester.getRect(button);
          expect(screen.intersect(box), box, reason: '$label at $textScale');
        }
        // The first words are in view, and the others scroll.
        expect(tester.getTopLeft(support()).dy, greaterThan(0));
        await tester.dragFrom(
          tester.getTopLeft(support()) + const Offset(20, 20),
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getBottomLeft(support()).dy,
          lessThanOrEqualTo(
            tester
                .getTopLeft(find.text('Call the 988 crisis line').hitTestable())
                .dy,
          ),
        );
        expect(tester.takeException(), isNull);
      }
    });
  });

  testWidgets('a failed load tells offline from other failures', (
    tester,
  ) async {
    final failing = _FailingLoad(singleton..communityPosts.clear());
    singleton = failing;
    await pumpCommunity(tester);
    expect(find.text("Couldn't load posts"), findsOneWidget);

    failing.isOnline = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text("You're offline"), findsOneWidget);
  });

  testWidgets('a post shows its topic and counts in words', (tester) async {
    singleton
      ..communityPosts.clear()
      ..addPost('tips', 'other', topic: 'Exercise Tips')
      ..addPost('new', 'other')
      ..communityPosts[0]['likes'] = 1
      ..communityPosts[1]['likes'] = 0;
    await pumpCommunity(tester);
    expect(findFacts(['Just now', 'Exercise tips']), findsOneWidget);
    expect(find.text('1 like'), findsOneWidget);
    expect(find.text('Like'), findsOneWidget);
  });

  testWidgets('the feed fits a small phone with large text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpCommunity(tester, textScale: 2);
    expect(tester.takeException(), isNull);
  });

  group('CommunityFeedController', () {
    late CommunityFeedController feed;
    var now = DateTime(2026, 5, 1, 9);

    setUp(() async {
      now = DateTime(2026, 5, 1, 9);
      feed = CommunityFeedController(singleton: singleton, now: () => now);
      await feed.refreshIfStale();
    });

    tearDown(() => feed.dispose());

    CommunityPost post(String id) =>
        feed.visiblePosts.firstWhere((post) => post.id == id);

    test('fetches again only after five minutes', () async {
      now = now.add(const Duration(minutes: 4));
      await feed.refreshIfStale();
      expect(singleton.calls, ['load']);

      now = now.add(const Duration(minutes: 1));
      await feed.refreshIfStale();
      expect(singleton.calls, ['load', 'load']);
    });

    test('a failed fetch keeps the posts and tries again next time', () async {
      now = now.add(const Duration(minutes: 6));
      final failing = _FailingLoad(singleton);
      final other = CommunityFeedController(singleton: failing, now: () => now);
      addTearDown(other.dispose);
      await other.refreshIfStale();
      expect(other.loadError, isNotNull);
      expect(other.visiblePosts, hasLength(2));

      await other.refreshIfStale();
      expect(failing.loads, 2);
    });

    test('a double tap on like counts once', () async {
      final gate = Completer<bool>();
      singleton.gate = gate;
      final first = feed.toggleLike(post('theirs'));
      final second = feed.toggleLike(post('theirs'));
      expect(post('theirs').isLiked, isTrue);
      expect(post('theirs').likes, 3);

      gate.complete(true);
      expect(await first, isNull);
      expect(await second, isNull);
      expect(singleton.calls.where((call) => call == 'like'), hasLength(1));
      expect(post('theirs').isLiked, isTrue);
    });

    test('a like that fails is taken back', () async {
      singleton.succeeds = false;
      expect(await feed.toggleLike(post('theirs')), isNotNull);
      expect(post('theirs').isLiked, isFalse);
      expect(post('theirs').likes, 2);
    });

    test('filters combine and clear together', () {
      feed.filterByTopic('Questions');
      expect(feed.visiblePosts.single.id, 'theirs');
      feed.showOnlyMine(true);
      expect(feed.visiblePosts, isEmpty);
      feed.clearFilters();
      expect(feed.visiblePosts, hasLength(2));
    });

    Future<void> answer() =>
        Future<void>.delayed(const Duration(milliseconds: 10));

    test('a filter finds posts that are not loaded', () async {
      singleton.addOnServer('old question', 'other', topic: 'Questions');
      feed.filterByTopic('Questions');
      expect(feed.isSearching, isTrue);
      expect(feed.visiblePosts.map((post) => post.id), ['theirs']);
      await answer();
      expect(feed.isSearching, isFalse);
      expect(feed.searchedLoadedOnly, isFalse);
      expect(feed.visiblePosts.map((post) => post.id), [
        'theirs',
        'old question',
      ]);
    });

    test('typing asks the server once, after a pause', () async {
      singleton.addOnServer('garden', 'other');
      feed
        ..search('gar')
        ..search('gard')
        ..search('garden');
      await Future<void>.delayed(
        CommunityFeedController.searchDelay + const Duration(milliseconds: 50),
      );
      expect(singleton.calls.where((call) => call.startsWith('find')), [
        'find garden any',
      ]);
      expect(feed.visiblePosts.single.id, 'garden');
    });

    test('a failed search says that only loaded posts were searched', () async {
      singleton.searchWorks = false;
      feed.filterByTopic('Questions');
      await answer();
      expect(feed.searchedLoadedOnly, isTrue);
      expect(feed.visiblePosts.single.id, 'theirs');
      expect(feed.hasMore, isFalse);
    });

    test('found posts load page by page', () async {
      for (var i = 0; i < 130; i++) {
        singleton.addOnServer('server $i', 'other');
      }
      feed.sortBy(FeedSort.oldest);
      await answer();
      expect(feed.visiblePosts, hasLength(100));
      expect(feed.visiblePosts.first.id, 'server 129');
      expect(feed.hasMore, isTrue);
      await feed.loadOlder();
      expect(feed.visiblePosts, hasLength(132));
      expect(feed.visiblePosts.last.id, 'mine');
      expect(feed.hasMore, isFalse);
    });

    test('blocked members stay out of the found posts', () async {
      singleton.addOnServer('server', 'third');
      feed.filterByTopic('General');
      await answer();
      expect(feed.visiblePosts.map((post) => post.id), ['mine', 'server']);
      await feed.block('third', 'Member third');
      expect(feed.visiblePosts.map((post) => post.id), ['mine']);
      expect(feed.blockedMembers['third'], 'Member third');
    });

    test('a failed older page is reported', () async {
      singleton.succeeds = false;
      await feed.loadOlder();
      expect(feed.olderError, isNotNull);
      singleton.succeeds = true;
      await feed.loadOlder();
      expect(feed.olderError, isNull);
    });

    test('another account never sees the posts of the last one', () {
      singleton
        ..hasFullAccount = false
        ..cloudSessionUserId = null
        ..notifyListeners();
      expect(feed.visiblePosts, isEmpty);
      expect(feed.isMember, isFalse);
    });
  });

  testWidgets('a screen reader meets the two views before the posts', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpCommunity(tester);
    for (final (view, first) in [
      ('Resources', 'Phone support'),
      ('Posts', 'Write a post'),
    ]) {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
      final order = readingOrder(tester);
      expect(order.indexOf(first), greaterThan(order.indexOf('Resources')));
      expect(order.indexOf('Posts'), inInclusiveRange(0, 2));
    }
    handle.dispose();
  });

  testWidgets('the feed, its sheets, and the composer read well', (
    tester,
  ) async {
    singleton.comments.addAll([
      {'id': 'c1', 'user_id': 'me', 'content': 'My comment'},
      {'id': 'c2', 'user_id': 'other', 'content': 'Their comment'},
    ]);
    // Tall enough for the posts to be built at the largest text.
    await tester.binding.setSurfaceSize(const Size(402, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final scale in [1.0, 3.12]) {
      final handle = tester.ensureSemantics();
      await pumpCommunity(tester, textScale: scale);
      expect(badlyRead(tester), isEmpty, reason: 'the feed');
      for (final (opener, leave) in [
        (find.bySemanticsLabel('Search and filter'), find.byTooltip('Close')),
        (find.text('Comment').first, find.byTooltip('Close')),
        (find.text('Write a post'), find.byTooltip('Back')),
      ]) {
        await tapVisible(tester, opener);
        expect(leave.hitTestable(), findsOneWidget);
        expect(badlyRead(tester), isEmpty, reason: '$opener at $scale');
        await tapVisible(tester, leave);
      }
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('with the real font', () {
    setUpAll(loadAppFont);

    testWidgets('no word of the feed breaks at the largest text', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 3000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpCommunity(tester, textScale: 3.12);
      expect(find.text('Comment'), findsWidgets);
      expect(splitWords(tester), isEmpty);
    });
  });

  test('post times read as words', () {
    final now = DateTime(2026, 5, 10, 12);
    String at(Duration age) => formatPostTime(now.subtract(age), now: now);
    expect(at(const Duration(seconds: 5)), 'Just now');
    expect(at(const Duration(minutes: 1)), '1 minute ago');
    expect(at(const Duration(hours: 3)), '3 hours ago');
    expect(at(const Duration(days: 9)), 'May 1, 2026');
  });
}

/// A feed whose fetch fails and leaves the saved posts in place.
class _FailingLoad extends _FakeSingleton {
  _FailingLoad(_FakeSingleton source) {
    communityPosts.addAll(source.communityPosts);
  }

  int loads = 0;

  @override
  Future<List<Map<String, dynamic>>> loadCommunityPosts({
    int limit = 50,
  }) async {
    loads += 1;
    error = 'Showing saved posts; could not refresh.';
    return communityPosts;
  }
}
