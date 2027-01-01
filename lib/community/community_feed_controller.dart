import 'dart:async';

import 'package:flutter/foundation.dart';

import '../singleton.dart';
import 'community_models.dart';

// The keys of unfinished text.
const String newPostDraft = 'post';
String editDraft(CommunityPost post) => 'edit:${post.id}';
String commentDraft(CommunityPost post) => 'comment:${post.id}';

/// The members whom the person blocked, by id, each with a name that tells them
/// apart.
Future<Map<String, String>> readBlockedMembers(Singleton singleton) async {
  final blocked = await singleton.blockedUserIds();
  final names = {
    ...singleton.blockedMemberNames,
    for (final row in singleton.communityPosts)
      if (row['user_name'] case final Object name) '${row['user_id']}': '$name',
  };
  // Only the id of a member who was blocked on another device is known. A number
  // then tells two of them apart.
  var unnamed = 0;
  return {
    for (final id in blocked.toList()..sort())
      id: names[id] ?? 'Blocked member ${unnamed += 1}',
  };
}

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

  /// How long typing pauses before a search starts.
  static const Duration searchDelay = Duration(milliseconds: 400);

  final Singleton singleton;
  final DateTime Function() _now;

  List<CommunityPost> _posts = [];
  List<CommunityPost> _visible = const [];
  Map<String, String> _blockedMembers = const {};
  DateTime? _loadedAt;
  bool _isLoading = false;
  bool _isLoadingOlder = false;
  String? _loadError;
  String? _olderError;

  /// The posts that the server found for the filters. Null while none are set,
  /// while the first answer is on its way, and after a search that failed.
  List<CommunityPost>? _found;
  bool _foundHasMore = false;
  bool _isSearching = false;
  Timer? _searchTimer;

  /// Counts the searches, so that a late answer to an earlier one is dropped.
  int _searchRun = 0;
  final Set<String> _likesInFlight = {};
  bool _isDisposed = false;

  String _query = '';
  String? _topic;
  FeedSort _sort = FeedSort.newest;
  bool _onlyMine = false;

  /// The account the loaded posts belong to.
  late (bool, String?) _account;

  /// What the feed was built from: the length and first post of the cache, and the
  /// number of blocked members.
  (int, String?, int) _cacheMark = (0, null, 0);

  bool get isMember => singleton.hasFullAccount;
  bool get isOnline => singleton.isOnline;

  /// The posts that pass the filters, in the chosen order.
  List<CommunityPost> get visiblePosts => _visible;
  bool get hasPosts => _posts.isNotEmpty;
  bool get isLoading => _isLoading;
  bool get isLoadingOlder => _isLoadingOlder;
  bool get hasMore =>
      _asksServer ? _foundHasMore : singleton.hasMoreCommunityPosts;

  /// True while the server looks for posts that pass the filters.
  bool get isSearching => _isSearching;

  /// True when the posts on screen come from the loaded ones alone, because
  /// the search on the server did not work. More can exist.
  bool get searchedLoadedOnly => _asksServer && _found == null && !_isSearching;

  /// Set when the next page could not be loaded.
  String? get olderError => _olderError;

  /// Filters and the oldest posts need every post, and only the server has
  /// them. The other orders sort what is loaded.
  bool get _asksServer => hidesPosts || _sort == FeedSort.oldest;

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

  (int, String?, int) _readCacheMark() {
    final cached = singleton.communityPosts;
    return (
      cached.length,
      cached.firstOrNull?['id']?.toString(),
      singleton.knownBlockedIds.length,
    );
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
      _dropSearch();
      _notify();
      if (isMember) unawaited(refresh());
      return;
    }
    // A sync, a new post, or the page with the blocked members changes this
    // outside the controller.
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
      if (_asksServer) await _search();
    } on Object {
      _loadError = "Couldn't load posts.";
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  /// Loads the next page of the feed, or of the posts that were found.
  Future<void> loadOlder() async {
    if (_isLoadingOlder) return;
    _isLoadingOlder = true;
    _olderError = null;
    _notify();
    try {
      if (_asksServer) {
        await _loadMoreFound();
      } else {
        singleton.consumeLastCommunityError();
        await singleton.loadOlderCommunityPosts();
        _olderError = singleton.consumeLastCommunityError();
        await _readCache();
      }
    } finally {
      _isLoadingOlder = false;
      _notify();
    }
  }

  /// Starts a search for the current filters. The loaded posts that match show
  /// until the answer arrives.
  void _startSearch({Duration delay = Duration.zero}) {
    _dropSearch();
    if (_asksServer && isMember) {
      _isSearching = true;
      _searchTimer = Timer(delay, () => unawaited(_search()));
    }
    _applyFilters();
  }

  void _dropSearch() {
    _searchTimer?.cancel();
    _searchRun++;
    _found = null;
    _foundHasMore = false;
    _isSearching = false;
    _olderError = null;
  }

  Future<List<Map<String, dynamic>>?> _ask({DateTime? after}) =>
      singleton.findCommunityPosts(
        limit: _pageSize,
        search: _query,
        topic: _topic,
        onlyMine: _onlyMine,
        oldestFirst: _sort == FeedSort.oldest,
        after: after,
      );

  Future<void> _search() async {
    _searchTimer?.cancel();
    final run = ++_searchRun;
    _isSearching = true;
    _notify();
    final rows = await _ask();
    if (_isDisposed || run != _searchRun) return;
    _isSearching = false;
    if (rows != null) {
      _found = rows.map(CommunityPost.fromRow).toList();
      _foundHasMore = rows.length >= _pageSize;
    }
    _applyFilters();
  }

  Future<void> _loadMoreFound() async {
    final found = _found;
    if (found == null || found.isEmpty) return;
    final run = _searchRun;
    final rows = await _ask(after: found.last.createdAt);
    if (_isDisposed || run != _searchRun) return;
    if (rows == null) {
      _olderError = "Couldn't load more posts.";
      return;
    }
    final known = {for (final post in found) post.id};
    found.addAll(
      rows.map(CommunityPost.fromRow).where((post) => known.add(post.id)),
    );
    _foundHasMore = rows.length >= _pageSize;
    _applyFilters();
  }

  /// Builds the feed from the cache of the singleton, without the posts of
  /// blocked members.
  Future<void> _readCache() async {
    final rows = List<Map<String, dynamic>>.of(singleton.communityPosts);
    final account = _account;
    final blocked = await readBlockedMembers(singleton);
    if (_isDisposed || account != _account) return;
    _cacheMark = _readCacheMark();
    _blockedMembers = blocked;
    _posts = [
      for (final row in rows)
        if (CommunityPost.fromRow(row) case final post
            when !blocked.containsKey(post.authorId))
          post,
    ];
    _applyFilters();
  }

  /// The text of a post that was not published, or an empty string.
  String get draft => singleton.communityDraft(newPostDraft).trim();

  bool hasCommentDraft(CommunityPost post) =>
      singleton.communityDraft(commentDraft(post)).trim().isNotEmpty;

  bool hasEditDraft(CommunityPost post) =>
      singleton.communityDraft(editDraft(post)).trim().isNotEmpty;

  /// Shows a draft that was just kept or deleted.
  void noteDrafts() => _notify();

  void _applyFilters() {
    final query = _query.trim().toLowerCase();
    final found = _asksServer ? _found : null;
    _visible = (found ?? _posts).where((post) {
      if (_blockedMembers.containsKey(post.authorId)) return false;
      // The server has applied the filters to these.
      if (found != null) return true;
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
    _startSearch(delay: searchDelay);
  }

  void filterByTopic(String? topic) {
    _topic = topic;
    _startSearch();
  }

  void sortBy(FeedSort sort) {
    _sort = sort;
    _startSearch();
  }

  void showOnlyMine(bool value) {
    _onlyMine = value;
    _startSearch();
  }

  void _clearFilters() {
    _query = '';
    _topic = null;
    _onlyMine = false;
  }

  /// Shows every post again. The order stays, because it hides nothing.
  void clearFilters() {
    _clearFilters();
    _startSearch();
    // Takes over likes and edits that were made in the search results.
    unawaited(_readCache());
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

  /// The comments of [post], or null when they could not be loaded and none
  /// were saved. [isSaved] tells that they are from an earlier load.
  Future<({List<PostComment> comments, bool isSaved})?> loadComments(
    CommunityPost post,
  ) async {
    singleton.consumeLastCommunityError();
    final rows = await singleton.loadCommunityComments(post.id);
    // A failed fetch does not throw. It returns the saved comments.
    final failed =
        singleton.consumeLastCommunityError() != null || !singleton.isOnline;
    if (failed && rows.isEmpty) return null;
    final blocked = await singleton.blockedUserIds();
    final comments = rows
        .map(PostComment.fromRow)
        .where((comment) => !blocked.contains(comment.authorId))
        .toList(growable: false);
    if (!failed && post.commentCount != comments.length) {
      post.commentCount = comments.length;
      _notify();
    }
    return (comments: comments, isSaved: failed);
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
      if (!saved) return _takeError("Couldn't publish your post. Try again.");
      if (_asksServer) unawaited(_search());
      return null;
    }
    final saved = await singleton.updateCommunityPost(
      postId: editing.id,
      content: content,
      category: topic,
    );
    if (!saved) return _takeError("Couldn't update your post. Try again.");
    // Moderation can clean the text, so the saved row is the one to show.
    await _readCache();
    if (_asksServer) unawaited(_search());
    return null;
  }

  Future<String?> delete(CommunityPost post) async {
    final deleted = await singleton.deleteCommunityPost(post.id);
    if (!deleted) return _takeError("Couldn't delete your post. Try again.");
    _posts.removeWhere((other) => other.id == post.id);
    _found?.removeWhere((other) => other.id == post.id);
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

  Future<void> block(String memberId, String name) async {
    await singleton.blockCommunityUser(memberId, name: name);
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
    _searchTimer?.cancel();
    singleton.removeListener(_onSingletonUpdate);
    super.dispose();
  }
}
