import 'dart:async';

import 'package:flutter/foundation.dart';

import '../singleton.dart';
import 'community_models.dart';

/// Holds the posts of the feed, the filters on them, and the actions a
/// member can take.
///
/// Moderation, the hourly post limit, and the server rules are enforced by
/// [Singleton] and the backend. An action here returns null when it worked
/// and the message to show when it did not.
class CommunityFeedController extends ChangeNotifier {
  CommunityFeedController({Singleton? singleton, DateTime Function()? now})
    : singleton = singleton ?? Singleton(),
      _now = now ?? DateTime.now {
    _account = _readAccount();
    this.singleton.addListener(_onSingletonUpdate);
  }

  /// Age at which a return to the tab fetches the feed again.
  static const Duration staleAfter = Duration(minutes: 5);
  static const int _pageSize = 100;

  final Singleton singleton;
  final DateTime Function() _now;

  List<CommunityPost> _posts = [];
  List<CommunityPost> _visible = const [];
  Map<String, String> _blockedMembers = const {};
  DateTime? _loadedAt;
  bool _isLoading = false;
  bool _isLoadingOlder = false;
  String? _loadError;
  final Set<String> _likesInFlight = {};
  bool _isDisposed = false;

  String _query = '';
  String? _topic;
  FeedSort _sort = FeedSort.newest;
  bool _onlyMine = false;

  /// The account the loaded posts belong to.
  late (bool, String?) _account;

  /// The length and first post of the cache the feed was built from.
  (int, String?) _cacheMark = (0, null);

  bool get isMember => singleton.hasFullAccount;
  bool get isOnline => singleton.isOnline;

  /// The posts that pass the filters, in the chosen order.
  List<CommunityPost> get visiblePosts => _visible;
  bool get hasPosts => _posts.isNotEmpty;
  bool get isLoading => _isLoading;
  bool get isLoadingOlder => _isLoadingOlder;
  bool get hasMore => singleton.hasMoreCommunityPosts;

  /// Set when the last refresh failed. Saved posts stay on screen.
  String? get loadError => _loadError;

  String get query => _query;
  String? get topic => _topic;
  FeedSort get sort => _sort;
  bool get onlyMine => _onlyMine;
  bool get hidesPosts =>
      _query.trim().isNotEmpty || _topic != null || _onlyMine;

  /// Names of blocked members by their id.
  Map<String, String> get blockedMembers => _blockedMembers;

  (bool, String?) _readAccount() =>
      (singleton.hasFullAccount, singleton.cloudSessionUserId);

  (int, String?) _readCacheMark() {
    final cached = singleton.communityPosts;
    return (cached.length, cached.firstOrNull?['id']?.toString());
  }

  void _onSingletonUpdate() {
    final account = _readAccount();
    if (account != _account) {
      // The rows of one account never show under another.
      _account = account;
      _posts = [];
      _visible = const [];
      _loadedAt = null;
      _loadError = null;
      _clearFilters();
      _notify();
      if (isMember) unawaited(refresh());
      return;
    }
    // A sync or a new post changes the cache outside this controller.
    if (isMember && !_isLoading && _readCacheMark() != _cacheMark) {
      unawaited(_readCache());
    }
  }

  /// Loads the feed on the first visit, and again once it is stale.
  Future<void> refreshIfStale() async {
    if (!isMember || _isLoading) return;
    final loadedAt = _loadedAt;
    if (loadedAt != null && _now().difference(loadedAt) < staleAfter) return;
    await refresh();
  }

  Future<void> refresh() async {
    if (!isMember || _isLoading) return;
    _isLoading = true;
    _loadError = null;
    _notify();
    // Saved posts show at once while the fetch runs.
    if (_posts.isEmpty && singleton.communityPosts.isNotEmpty) {
      await _readCache();
    }
    try {
      singleton.consumeLastCommunityError();
      await singleton.loadCommunityPosts(limit: _pageSize);
      // A failed fetch reports through this mailbox and does not throw.
      _loadError = singleton.consumeLastCommunityError();
      if (_loadError == null) _loadedAt = _now();
      await _readCache();
    } on Object {
      _loadError = "Couldn't load posts.";
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  Future<void> loadOlder() async {
    if (_isLoadingOlder) return;
    _isLoadingOlder = true;
    _notify();
    try {
      await singleton.loadOlderCommunityPosts();
      await _readCache();
    } finally {
      _isLoadingOlder = false;
      _notify();
    }
  }

  /// Builds the feed from the cache of the singleton, without the posts of
  /// blocked members.
  Future<void> _readCache() async {
    _cacheMark = _readCacheMark();
    final rows = List<Map<String, dynamic>>.of(singleton.communityPosts);
    final account = _account;
    final blocked = await singleton.blockedUserIds();
    if (_isDisposed || account != _account) return;
    final names = <String, String>{
      for (final id in blocked) id: _blockedMembers[id] ?? 'Blocked member',
    };
    final posts = <CommunityPost>[];
    for (final row in rows) {
      final post = CommunityPost.fromRow(row);
      if (blocked.contains(post.authorId)) {
        names[post.authorId] = post.authorName;
      } else {
        posts.add(post);
      }
    }
    _posts = posts;
    _blockedMembers = names;
    _applyFilters();
  }

  void _applyFilters() {
    final query = _query.trim().toLowerCase();
    _visible = _posts.where((post) {
      if (_onlyMine && !isOwn(post)) return false;
      if (_topic != null && (post.topic ?? defaultTopic) != _topic) {
        return false;
      }
      return query.isEmpty ||
          post.content.toLowerCase().contains(query) ||
          post.authorName.toLowerCase().contains(query) ||
          (post.topic ?? '').toLowerCase().contains(query);
    }).toList()..sort(_sort.compare);
    _notify();
  }

  void search(String query) {
    if (query == _query) return;
    _query = query;
    _applyFilters();
  }

  void filterByTopic(String? topic) {
    _topic = topic;
    _applyFilters();
  }

  void sortBy(FeedSort sort) {
    _sort = sort;
    _applyFilters();
  }

  void showOnlyMine(bool value) {
    _onlyMine = value;
    _applyFilters();
  }

  void _clearFilters() {
    _query = '';
    _topic = null;
    _onlyMine = false;
  }

  /// Shows every post again. The order stays, because it hides nothing.
  void clearFilters() {
    _clearFilters();
    _applyFilters();
  }

  bool isOwn(CommunityPost post) => _isMe(post.authorId);

  bool isOwnComment(PostComment comment) => _isMe(comment.authorId);

  bool _isMe(String authorId) {
    final uid = singleton.cloudSessionUserId;
    return uid != null && uid.isNotEmpty && authorId == uid;
  }

  String _takeError(String fallback) =>
      singleton.consumeLastCommunityError() ?? fallback;

  /// Likes or unlikes [post] at once, and takes it back if the save fails.
  ///
  /// Taps that arrive before the save ends are ignored, so a double tap from
  /// tremor leaves the like in place.
  Future<String?> toggleLike(CommunityPost post) async {
    if (!_likesInFlight.add(post.id)) return null;
    void flip() {
      post.isLiked = !post.isLiked;
      post.likes += post.isLiked ? 1 : (post.likes > 0 ? -1 : 0);
      _notify();
    }

    final like = !post.isLiked;
    flip();
    try {
      final saved = like
          ? await singleton.likeCommunityPost(post.id)
          : await singleton.unlikeCommunityPost(post.id);
      if (saved) return null;
      flip();
      return _takeError("Couldn't save your like. Try again.");
    } finally {
      _likesInFlight.remove(post.id);
    }
  }

  Future<List<PostComment>> loadComments(CommunityPost post) async {
    final rows = await singleton.loadCommunityComments(post.id);
    final blocked = await singleton.blockedUserIds();
    final comments = rows
        .map(PostComment.fromRow)
        .where((comment) => !blocked.contains(comment.authorId))
        .toList(growable: false);
    if (post.commentCount != comments.length) {
      post.commentCount = comments.length;
      _notify();
    }
    return comments;
  }

  Future<String?> addComment(CommunityPost post, String content) async {
    final saved = await singleton.createCommunityComment(
      postId: post.id,
      content: content,
    );
    return saved ? null : _takeError("Couldn't post your comment. Try again.");
  }

  Future<String?> publish({
    required String content,
    required String topic,
    CommunityPost? editing,
  }) async {
    if (editing == null) {
      final saved = await singleton.createCommunityPost(
        content: content,
        category: topic,
      );
      return saved
          ? null
          : _takeError("Couldn't publish your post. Try again.");
    }
    final saved = await singleton.updateCommunityPost(
      postId: editing.id,
      content: content,
      category: topic,
    );
    if (!saved) return _takeError("Couldn't update your post. Try again.");
    // Moderation can clean the text, so the saved row is the one to show.
    await _readCache();
    return null;
  }

  Future<String?> delete(CommunityPost post) async {
    final deleted = await singleton.deleteCommunityPost(post.id);
    if (!deleted) return _takeError("Couldn't delete your post. Try again.");
    _posts.removeWhere((other) => other.id == post.id);
    _applyFilters();
    return null;
  }

  Future<String?> deleteComment(CommunityPost post, PostComment comment) async {
    final deleted = await singleton.deleteCommunityComment(
      postId: post.id,
      commentId: comment.id,
    );
    return deleted
        ? null
        : _takeError("Couldn't delete your comment. Try again.");
  }

  Future<String?> reportPost(CommunityPost post) async {
    final reported = await singleton.reportCommunityPost(post.id);
    return reported ? null : _takeError("Couldn't send the report. Try again.");
  }

  Future<String?> reportComment(PostComment comment) async {
    final reported = await singleton.reportCommunityComment(comment.id);
    return reported ? null : _takeError("Couldn't send the report. Try again.");
  }

  Future<void> block(CommunityPost post) async {
    await singleton.blockCommunityUser(post.authorId);
    await _readCache();
  }

  Future<void> unblock(String memberId) async {
    await singleton.unblockCommunityUser(memberId);
    await _readCache();
  }

  void _notify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    singleton.removeListener(_onSingletonUpdate);
    super.dispose();
  }
}
