import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:parkiwell/services/app_logger.dart';
import 'package:parkiwell/services/cloud_backend_service.dart';
import 'package:parkiwell/services/content_filter.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'account_state.dart';
import 'sync_status.dart';

/// The community of a member: the feed and its cache, unfinished text, the
/// name they post under, and the members they blocked.
class CommunityStore {
  CommunityStore({
    required CloudBackendService cloud,
    required Future<SharedPreferences> prefs,
    required EncryptedCacheStore cacheStore,
    required AccountState account,
    required SyncStatus status,
    required void Function() notify,
  }) : _cloud = cloud,
       _prefs = prefs,
       _cacheStore = cacheStore,
       _account = account,
       _status = status,
       _notify = notify;

  static const String _communityCacheKey = 'parkiwell_community_cache_v1';

  final CloudBackendService _cloud;
  final Future<SharedPreferences> _prefs;
  final EncryptedCacheStore _cacheStore;
  final AccountState _account;
  final SyncStatus _status;
  final void Function() _notify;
  final ContentModerationService _moderation = ContentModerationService();
  final AppLogger _logger = AppLogger();
  final Uuid _uuid = const Uuid();

  final List<Map<String, dynamic>> communityPosts = [];
  final Map<String, List<Map<String, dynamic>>> communityComments = {};

  void clearFeed() {
    communityPosts.clear();
    communityComments.clear();
  }

  /// Unfinished posts and comments, by what they belong to.
  final Map<String, String> _communityDrafts = {};

  /// The name that each blocked member had when they were blocked. The server
  /// keeps only their ids, and nobody could tell those apart. A name goes when
  /// the member is unblocked.
  final Map<String, String> blockedMemberNames = {};
  String? _lastCommunityError;
  String? _lastCommunitySupportMessage;

  String? consumeLastCommunityError() {
    final error = _lastCommunityError;
    _lastCommunityError = null;
    return error;
  }

  String? consumeLastCommunitySupportMessage() {
    final message = _lastCommunitySupportMessage;
    _lastCommunitySupportMessage = null;
    return message;
  }

  /// Community content is cached under its own key so a symptom edit never
  /// pays to re-serialize and re-encrypt the whole feed.
  Map<String, dynamic> _buildCommunityCacheSnapshot() {
    return <String, dynamic>{
      'community_posts': List<Map<String, dynamic>>.from(
        communityPosts.map((post) => Map<String, dynamic>.from(post)),
      ),
      'community_comments': communityComments.map(
        (postId, comments) => MapEntry(
          postId,
          List<Map<String, dynamic>>.from(
            comments.map((comment) => Map<String, dynamic>.from(comment)),
          ),
        ),
      ),
      'drafts': {..._communityDrafts},
      'blocked_names': {...blockedMemberNames},
      'unconfirmed': {
        for (final MapEntry(:key, :value) in _unconfirmedIds.entries)
          key: {'id': value.id, 'sent_at': value.sentAt.toIso8601String()},
      },
    };
  }

  /// True while the stored content cannot be opened. It can hold drafts, so
  /// nothing replaces it before they were read.
  bool _isUnread = false;

  /// Reads the stored content once the device gives out its key.
  Future<void> readUnopened() async {
    if (_isUnread) await hydrateCache();
  }

  Future<void> persistCache() async {
    final epoch = _account.epoch;
    try {
      await readUnopened();
      if (_isUnread) return;
      final prefs = await _prefs;
      final sealed = await _cacheStore.seal(
        jsonEncode(_buildCommunityCacheSnapshot()),
      );
      // The person signed out meanwhile, and their content was removed.
      if (epoch != _account.epoch) return;
      await prefs.setString(_communityCacheKey, sealed);
    } catch (e, stackTrace) {
      _logger.warning('Unable to persist community cache', e, stackTrace);
    }
  }

  Future<void> hydrateCache() async {
    try {
      final prefs = await _prefs;
      final raw = prefs.getString(_communityCacheKey);
      if (raw == null || raw.isEmpty) return;
      final epoch = _account.epoch;
      final opened = await _cacheStore.open(raw);
      if (epoch != _account.epoch) return;
      _isUnread = opened == null && _cacheStore.keystoreUnavailable;
      if (opened == null) return;
      final decoded = jsonDecode(opened);
      if (decoded is! Map<String, dynamic>) return;
      // What came while the text could not be opened is newer.
      final since = _buildCommunityCacheSnapshot();
      applySnapshot(<String, dynamic>{
        ...decoded,
        if (communityPosts.isNotEmpty)
          for (final key in ['community_posts', 'community_comments'])
            key: since[key],
        for (final key in ['drafts', 'unconfirmed', 'blocked_names'])
          key: <String, dynamic>{
            ...?decoded[key] as Map?,
            ...since[key] as Map,
          },
      });
    } catch (e, stackTrace) {
      _logger.warning('Unable to hydrate community cache', e, stackTrace);
    }
  }

  void applySnapshot(Map<String, dynamic> snapshot) {
    communityPosts
      ..clear()
      ..addAll(
        (snapshot['community_posts'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map>()
            .map((post) => Map<String, dynamic>.from(post)),
      );

    communityComments.clear();
    final comments = snapshot['community_comments'];
    if (comments is Map) {
      comments.forEach((key, value) {
        final postId = key.toString();
        final rawThread = value is List ? value : const <dynamic>[];
        final thread = rawThread
            .whereType<Map>()
            .map((comment) => Map<String, dynamic>.from(comment))
            .toList();
        communityComments[postId] = thread;
      });
    }

    _communityDrafts.clear();
    if (snapshot['drafts'] case final Map drafts) {
      _communityDrafts.addAll(drafts.cast<String, String>());
    }
    blockedMemberNames.clear();
    if (snapshot['blocked_names'] case final Map names) {
      blockedMemberNames.addAll(names.cast<String, String>());
    }
    _unconfirmedIds.clear();
    if (snapshot['unconfirmed'] case final Map unconfirmed) {
      for (final MapEntry(:key, :value) in unconfirmed.entries) {
        if (value case {'id': final String id, 'sent_at': final String at}) {
          final sentAt = DateTime.tryParse(at);
          if (sentAt != null) {
            _unconfirmedIds[key as String] = (id: id, sentAt: sentAt);
          }
        }
      }
    }

    _recalculateOwnPostCount();
  }

  /// Profile "Posts" stat: counts only the signed-in user's posts in the
  /// fetched feed, never the feed size. When identity is unknown (offline
  /// cold start) the persisted value is kept rather than overwritten.
  void _recalculateOwnPostCount() {
    final uid = _cloud.cloudUserId;
    if (uid == null) return;
    _account.postNum = communityPosts
        .where((post) => post['user_id']?.toString() == uid)
        .length;
  }

  /// Removes what belongs to one member of the community. Anything left
  /// behind would leak their feed, likes, identity preference, and block list
  /// into the next sign-in on a shared device.
  Future<void> forgetIdentity() async {
    _blockedUserIds = null;
    _blockedUsersSynced = false;
    _lastCommunitySupportMessage = null;
    _communityDrafts.clear();
    blockedMemberNames.clear();
    _isUnread = false;
    _unconfirmedIds.clear();
    final prefs = await _prefs;
    for (final key in [
      'community_alias',
      _communityCacheKey,
      _blockedUsersKey,
      _pendingBlockOpsKey,
      _postTimesKey,
      _useRealNameKey,
    ]) {
      await prefs.remove(key);
    }
  }

  bool get hasDrafts => _communityDrafts.isNotEmpty;

  /// The unfinished text for [key], or an empty string.
  String communityDraft(String key) => _communityDrafts[key] ?? '';

  /// Keeps unfinished text in the encrypted community cache of this device.
  /// An empty [text] removes it.
  Future<void> saveCommunityDraft(String key, String text) async {
    if (text.trim() == communityDraft(key).trim()) return;
    // Moves the draft to the end, so that the oldest one is dropped first.
    _communityDrafts.remove(key);
    if (text.trim().isNotEmpty) _communityDrafts[key] = text;
    while (_communityDrafts.length > 20) {
      _communityDrafts.remove(_communityDrafts.keys.first);
    }
    await persistCache();
  }

  /// The ids of posts and comments that were sent without an answer.
  ///
  /// The server can have saved such a text. Sending it again under the same
  /// id then changes nothing there, instead of publishing it twice. The same
  /// words on another day are a new text.
  final Map<String, ({String id, DateTime sentAt})> _unconfirmedIds = {};

  /// The id for [text]. It is stored before the text is sent, so that it also
  /// survives a restart.
  Future<String> _idForSending(String text) async {
    final now = DateTime.now();
    _unconfirmedIds.removeWhere(
      (_, sent) => now.difference(sent.sentAt) > const Duration(days: 1),
    );
    final id = _unconfirmedIds
        .putIfAbsent(text, () => (id: _uuid.v4(), sentAt: now))
        .id;
    await persistCache();
    return id;
  }

  static const String _useRealNameKey = 'community_use_real_name';

  /// Posting in a disease-specific community discloses a diagnosis, so the
  /// display name is a persistent alias unless the user opts in to their
  /// real name.
  Future<String> communityDisplayName() async {
    final prefs = await _prefs;
    final useRealName = prefs.getBool(_useRealNameKey) ?? false;
    if (useRealName &&
        _account.name.trim().isNotEmpty &&
        _account.name != '[Name]') {
      return _account.name.trim();
    }

    final existingAlias = prefs.getString('community_alias');
    if (existingAlias != null && existingAlias.trim().isNotEmpty) {
      return existingAlias;
    }

    // Secure RNG and a 900k space keep aliases practically collision-free,
    // so two members are unlikely to appear under the same name.
    final alias = 'Member-${Random.secure().nextInt(900000) + 100000}';
    await prefs.setString('community_alias', alias);
    return alias;
  }

  Future<bool> getCommunityUseRealName() async {
    final prefs = await _prefs;
    return prefs.getBool(_useRealNameKey) ?? false;
  }

  Future<void> setCommunityUseRealName(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_useRealNameKey, value);
    _notify();
  }

  Future<List<Map<String, dynamic>>> loadCommunityPosts({
    int limit = 50,
  }) async {
    try {
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        await _status.markPending('Cloud unavailable - showing local cache');
        return communityPosts;
      }

      final cloudPosts = await _account.whileCurrent(
        _cloud.getCommunityPosts(limit: limit),
      );
      final normalizedPosts = await _account.whileCurrent(
        _withPostDetails(cloudPosts),
      );
      final uid = await _account.whileCurrent(_account.resolveUserId());

      communityPosts
        ..clear()
        ..addAll(normalizedPosts);
      hasMoreCommunityPosts = cloudPosts.length >= limit;
      _recalculateOwnPostCount();
      if (uid != null) {
        // Exact server-side count: the feed-window-derived number both
        // undercounts and fluctuates as the window moves.
        final ownCount = await _account.whileCurrent(
          _cloud.getOwnPostCount(uid),
        );
        if (ownCount != null) _account.postNum = ownCount;
      }
      await persistCache();
      _notify();
      return communityPosts;
    } catch (e, stackTrace) {
      // Still return the cache so the feed renders, but record the
      // failure: rendering stale data as fresh with no signal hides
      // being offline from the user.
      _lastCommunityError = "Couldn't refresh the feed. Showing saved posts.";
      _logger.error('Error loading community posts', e, stackTrace);
      return communityPosts;
    }
  }

  /// True when the last feed page came back full, meaning older posts
  /// likely exist beyond the loaded window.
  bool hasMoreCommunityPosts = false;

  /// Appends the next (older) page of the feed below the loaded window.
  /// Returns the number of posts added.
  Future<int> loadOlderCommunityPosts({int limit = 50}) async {
    try {
      if (!_cloud.isEnabled || communityPosts.isEmpty) return 0;
      final oldest = communityPosts
          .map(
            (post) => DateTime.tryParse(post['created_at']?.toString() ?? ''),
          )
          .whereType<DateTime>()
          .fold<DateTime?>(
            null,
            (min, value) => min == null || value.isBefore(min) ? value : min,
          );
      if (oldest == null) return 0;

      final page = await _account.whileCurrent(
        _cloud.getCommunityPosts(limit: limit, before: oldest),
      );
      hasMoreCommunityPosts = page.length >= limit;
      if (page.isEmpty) {
        _notify();
        return 0;
      }

      final existingIds = communityPosts
          .map((post) => post['id']?.toString() ?? '')
          .toSet();
      var added = 0;
      for (final post in await _account.whileCurrent(_withPostDetails(page))) {
        final postId = post['id']?.toString() ?? '';
        if (postId.isEmpty || existingIds.contains(postId)) continue;
        communityPosts.add(post);
        added += 1;
      }
      _notify();
      return added;
    } catch (e, stackTrace) {
      _logger.error('Error loading older community posts', e, stackTrace);
      _lastCommunityError = "Couldn't load older posts.";
      return 0;
    }
  }

  /// Copies of [posts] with the number of comments and whether this member
  /// likes them.
  Future<List<Map<String, dynamic>>> _withPostDetails(
    List<Map<String, dynamic>> posts,
  ) async {
    final postIds = [
      for (final post in posts)
        if (post['id']?.toString() case final id? when id.isNotEmpty) id,
    ];
    if (postIds.isEmpty) return [];
    final uid = await _account.resolveUserId();
    final (liked, commentCounts) = await (
      uid == null
          ? Future.value(<String>{})
          : _cloud.getLikedPostIds(userId: uid, postIds: postIds),
      _cloud.getCommunityCommentCounts(postIds),
    ).wait;
    return [
      for (final post in posts)
        {
          ...post,
          'liked_by_me': liked.contains(post['id']?.toString()),
          'comment_count': commentCounts[post['id']?.toString()] ?? 0,
        },
    ];
  }

  /// One page of the posts on the server that pass the filters, or null when
  /// the server could not be asked. The saved feed does not change.
  Future<List<Map<String, dynamic>>?> findCommunityPosts({
    required int limit,
    String search = '',
    String? topic,
    bool onlyMine = false,
    bool oldestFirst = false,
    DateTime? after,
  }) async {
    if (!_cloud.isEnabled) return null;
    try {
      final uid = onlyMine ? await _account.resolveUserId() : null;
      if (onlyMine && uid == null) return null;
      return await _withPostDetails(
        await _account.whileCurrent(
          _cloud.getCommunityPosts(
            limit: limit,
            before: after,
            search: search,
            topic: topic,
            authorId: uid,
            oldestFirst: oldestFirst,
          ),
        ),
      );
    } catch (e, stackTrace) {
      _logger.error('Error searching community posts', e, stackTrace);
      return null;
    }
  }

  Future<bool> createCommunityPost({
    required String content,
    String? category,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      if (!await _account.ensureCloudUserRecord(uid)) {
        _lastCommunityError =
            "Couldn't confirm your account. Sign in again, then try again.";
        return false;
      }

      if (!await _underPostRateLimit()) {
        _lastCommunityError =
            "You've reached the posting limit for now. Try again later.";
        return false;
      }

      final moderation = _moderation.moderateContent(
        content,
        allowLinks: false,
        userId: uid,
      );
      if (moderation.crisisDetected) {
        _lastCommunitySupportMessage = moderation.supportMessage;
      }
      if (!moderation.isApproved) {
        _lastCommunityError =
            moderation.rejectionReason ??
            "This post can't be published because it doesn't follow the "
                'community rules.';
        return false;
      }

      final safeContent = (moderation.sanitizedContent ?? content).trim();
      if (safeContent.isEmpty) {
        _lastCommunityError = 'Enter some text before you publish.';
        return false;
      }

      final sending = 'post:$safeContent';
      final postId = await _idForSending(sending);
      final displayName = await communityDisplayName();
      final createdAt = DateTime.now().toIso8601String();

      final publicName = await _account.whileCurrent(
        _cloud.saveCommunityPost(
          id: postId,
          userId: uid,
          userName: displayName,
          content: safeContent,
          category: category,
          profileImage: _account.cloudSafeProfileImage(_account.image),
        ),
      );
      if (publicName == null) {
        _lastCommunityError =
            "Couldn't publish your post. Check your connection and try again.";
        return false;
      }
      _unconfirmedIds.remove(sending);
      await _recordPostForRateLimit();

      // A refresh after a first attempt can have brought the post already.
      communityPosts.removeWhere((post) => post['id'] == postId);
      communityPosts.insert(0, <String, dynamic>{
        'id': postId,
        'user_id': uid,
        'user_name': publicName,
        'profile_image': _account.cloudSafeProfileImage(_account.image),
        'content': safeContent,
        'category': category,
        'likes': 0,
        'created_at': createdAt,
        'updated_at': createdAt,
      });
      _recalculateOwnPostCount();
      await persistCache();
      await _status.markPending('Community post synced');
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating community post', e, stackTrace);
      _lastCommunityError =
          CloudBackendService.communityRejectionMessage(e) ??
          "Couldn't publish your post. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> updateCommunityPost({
    required String postId,
    required String content,
    String? category,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      final moderation = _moderation.moderateContent(
        content,
        allowLinks: false,
        userId: uid,
      );
      if (moderation.crisisDetected) {
        _lastCommunitySupportMessage = moderation.supportMessage;
      }
      if (!moderation.isApproved) {
        _lastCommunityError =
            moderation.rejectionReason ??
            "These changes can't be saved because they don't follow the "
                'community rules.';
        return false;
      }

      final safeContent = (moderation.sanitizedContent ?? content).trim();
      if (safeContent.isEmpty) {
        _lastCommunityError = 'Enter some text before you publish.';
        return false;
      }

      final updated = await _account.whileCurrent(
        _cloud.updateCommunityPost(
          postId: postId,
          content: safeContent,
          category: category,
        ),
      );
      if (!updated) {
        _lastCommunityError =
            "Couldn't save your changes. Check your connection and try again.";
        return false;
      }

      final index = communityPosts.indexWhere((post) => post['id'] == postId);
      if (index != -1) {
        communityPosts[index]['content'] = safeContent;
        communityPosts[index]['category'] = category;
        communityPosts[index]['updated_at'] = DateTime.now().toIso8601String();
      }

      await persistCache();
      await _status.markPending('Community post update synced');
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error updating community post', e, stackTrace);
      _lastCommunityError =
          "Couldn't save your changes. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> deleteCommunityPost(String postId) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final deleted = await _account.whileCurrent(
        _cloud.deleteCommunityPost(postId),
      );
      if (!deleted) {
        _lastCommunityError =
            "Couldn't delete your post. Check your connection and try again.";
        return false;
      }

      communityPosts.removeWhere((post) => post['id'] == postId);
      communityComments.remove(postId);
      // Nothing opens these drafts again once the post is gone.
      _communityDrafts
        ..remove('edit:$postId')
        ..remove('edit:$postId-topic')
        ..remove('comment:$postId');
      _recalculateOwnPostCount();
      await persistCache();
      await _status.markPending('Community post deletion synced');
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting community post', e, stackTrace);
      _lastCommunityError =
          "Couldn't delete your post. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> likeCommunityPost(String postId) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      if (!await _account.ensureCloudUserRecord(uid)) {
        _lastCommunityError =
            "Couldn't confirm your account. Sign in again, then try again.";
        return false;
      }

      final likeResult = await _account.whileCurrent(
        _cloud.likeCommunityPost(postId: postId, userId: uid),
      );
      if (likeResult == null) {
        _lastCommunityError =
            "Couldn't save your like. Check your connection and try again.";
        return false;
      }
      // likeResult false means the like already existed; treat as success
      // so a tremor-induced double tap is never punished with an error.

      final idx = communityPosts.indexWhere((p) => p['id'] == postId);
      if (idx != -1) {
        final likes = (communityPosts[idx]['likes'] as num?)?.toInt() ?? 0;
        if (likeResult) communityPosts[idx]['likes'] = likes + 1;
        communityPosts[idx]['liked_by_me'] = true;
      }
      await persistCache();
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error liking post', e, stackTrace);
      _lastCommunityError =
          "Couldn't save your like. Check your connection and try again.";
      return false;
    }
  }

  static const String _postTimesKey = 'community_post_times_v1';

  /// Local posting rate limit backing [ContentModerationService.maxPostsPerHour].
  /// The server enforces the same 10/hour cap from an append-only audit
  /// (enforce_community_content); this keeps a well-behaved client from
  /// ever hitting the server error path.
  Future<List<DateTime>> _recentPostTimes() async {
    final prefs = await _prefs;
    final now = DateTime.now();
    return (prefs.getStringList(_postTimesKey) ?? const <String>[])
        .map(DateTime.tryParse)
        .whereType<DateTime>()
        .where((t) => now.difference(t) < const Duration(hours: 1))
        .toList();
  }

  Future<bool> _underPostRateLimit() async {
    final recent = await _recentPostTimes();
    return recent.length < ContentModerationService.maxPostsPerHour;
  }

  /// Recorded only after a post actually saves, so failed or moderated
  /// attempts never consume the hourly quota.
  Future<void> _recordPostForRateLimit() async {
    final prefs = await _prefs;
    final recent = await _recentPostTimes()
      ..add(DateTime.now());
    await prefs.setStringList(
      _postTimesKey,
      recent.map((t) => t.toIso8601String()).toList(),
    );
  }

  static const String _blockedUsersKey = 'community_blocked_users_v1';
  Set<String>? _blockedUserIds;

  /// The blocked members as this device knows them now, without asking the
  /// server. Empty until [blockedUserIds] was called.
  Set<String> get knownBlockedIds => _blockedUserIds ?? const {};

  bool _blockedUsersSynced = false;

  static const String _pendingBlockOpsKey = 'community_pending_block_ops_v1';

  /// The member of an entry such as "block|id".
  static String _memberOfBlockOp(String op) =>
      op.substring(op.indexOf('|') + 1);

  /// The members whose block or unblock the server has not confirmed yet.
  Set<String> _pendingBlockMembers(SharedPreferences prefs) => {
    for (final op in prefs.getStringList(_pendingBlockOpsKey) ?? const [])
      _memberOfBlockOp(op),
  };

  /// True while a block or an unblock is only on this device.
  Future<bool> hasUnsentBlocks() async =>
      _pendingBlockMembers(await SharedPreferences.getInstance()).isNotEmpty;

  /// Tries to send them before signing out removes them. A connection that
  /// hangs does not hold up the sign-out.
  Future<void> sendBlocks() async {
    if (!await hasUnsentBlocks()) return;
    try {
      await Future(() async {
        await blockedUserIds();
        await _flushPendingBlockOps();
      }).timeout(const Duration(seconds: 5));
    } catch (error, stackTrace) {
      _logger.warning('The blocks were not sent', error, stackTrace);
    }
  }

  Future<void>? _blockFlush;

  /// Sends the unconfirmed blocks and unblocks, one at a time.
  Future<void> _flushPendingBlockOps() =>
      _blockFlush ??= _sendPendingBlockOps();

  /// A member is sent the way they are listed on this device, which is what
  /// the person chose last. An older entry can therefore not undo it.
  Future<void> _sendPendingBlockOps() async {
    final prefs = await _prefs;
    final failed = <String>{};
    bool isBlocked(String member) => _blockedUserIds?.contains(member) ?? false;
    try {
      while (true) {
        final member = _pendingBlockMembers(
          prefs,
        ).difference(failed).firstOrNull;
        final uid = member == null ? null : await _account.resolveUserId();
        if (member == null || uid == null) return;
        final blocked = isBlocked(member);
        final ok = await _cloud.setUserBlock(
          blockerId: uid,
          blockedId: member,
          blocked: blocked,
        );
        // The person changed their mind while this was sent.
        if (blocked != isBlocked(member)) continue;
        if (ok) {
          await _setPendingBlockOp(prefs, member, null);
        } else {
          failed.add(member);
        }
      }
    } finally {
      _blockFlush = null;
    }
  }

  /// Replaces every entry of [member] with [op], or removes them.
  Future<void> _setPendingBlockOp(
    SharedPreferences prefs,
    String member,
    String? op,
  ) => prefs.setStringList(_pendingBlockOpsKey, [
    for (final other in prefs.getStringList(_pendingBlockOpsKey) ?? const [])
      if (_memberOfBlockOp(other) != member) other,
    ?op,
  ]);

  /// The entry is stored before it is sent, so it survives a failure and the
  /// end of the app.
  Future<void> _writeBlockOp(String userId, {required bool blocked}) async {
    await _setPendingBlockOp(
      await _prefs,
      userId,
      '${blocked ? 'block' : 'unblock'}|$userId',
    );
    await _flushPendingBlockOps();
  }

  Future<Set<String>> blockedUserIds() async {
    final prefs = await _prefs;
    _blockedUserIds ??=
        (prefs.getStringList(_blockedUsersKey) ?? const <String>[]).toSet();
    // The server list is authoritative once per session: replacing (not
    // unioning) means an unblock made on another device actually takes
    // effect here. A member whose change is unconfirmed, or changed during
    // the fetch, stays as the person chose. On fetch failure the local set is
    // kept untouched.
    if (!_blockedUsersSynced && _cloud.isEnabled) {
      final uid = await _account.resolveUserId();
      if (uid != null) {
        final epoch = _account.epoch;
        await _flushPendingBlockOps();
        final before = {...?_blockedUserIds};
        final unconfirmed = _pendingBlockMembers(prefs);
        final remote = await _cloud.getBlockedUserIds(uid);
        final local = _blockedUserIds;
        if (remote != null && local != null && epoch == _account.epoch) {
          final own = {
            ...unconfirmed,
            ..._pendingBlockMembers(prefs),
            ...before.difference(local),
            ...local.difference(before),
          };
          _blockedUsersSynced = true;
          _blockedUserIds = {
            ...remote.difference(own),
            ...local.intersection(own),
          };
          await prefs.setStringList(
            _blockedUsersKey,
            _blockedUserIds!.toList(),
          );
        }
      }
    }
    return _blockedUserIds ?? {};
  }

  /// Blocks hide the member locally and are stored server-side so they
  /// follow the account across devices. [name] is the one the person sees now.
  Future<void> blockCommunityUser(String userId, {String? name}) async {
    final blocked = await blockedUserIds();
    if (userId.trim().isNotEmpty && name != null) {
      blockedMemberNames[userId] = name;
      await persistCache();
    }
    if (userId.trim().isEmpty || !blocked.add(userId)) return;
    final prefs = await _prefs;
    await prefs.setStringList(_blockedUsersKey, blocked.toList());
    unawaited(_writeBlockOp(userId, blocked: true));
    _notify();
  }

  Future<void> unblockCommunityUser(String userId) async {
    final blocked = await blockedUserIds();
    if (!blocked.remove(userId)) return;
    if (blockedMemberNames.remove(userId) != null) await persistCache();
    final prefs = await _prefs;
    await prefs.setStringList(_blockedUsersKey, blocked.toList());
    unawaited(_writeBlockOp(userId, blocked: false));
    _notify();
  }

  Future<bool> reportCommunityPost(String postId, {String? reason}) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }
      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }
      final reported = await _cloud.reportCommunityPost(
        postId: postId,
        reason: reason,
      );
      if (!reported) {
        _lastCommunityError =
            "Couldn't send your report. Check your connection and try again.";
      }
      return reported;
    } catch (e, stackTrace) {
      _logger.error('Error reporting post', e, stackTrace);
      _lastCommunityError =
          "Couldn't send your report. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> reportCommunityComment(
    String commentId, {
    String? reason,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }
      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }
      final reported = await _cloud.reportCommunityComment(
        commentId: commentId,
        reason: reason,
      );
      if (!reported) {
        _lastCommunityError =
            "Couldn't send your report. Check your connection and try again.";
      }
      return reported;
    } catch (e, stackTrace) {
      _logger.error('Error reporting comment', e, stackTrace);
      _lastCommunityError =
          "Couldn't send your report. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> unlikeCommunityPost(String postId) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      final result = await _account.whileCurrent(
        _cloud.unlikeCommunityPost(postId: postId, userId: uid),
      );
      if (result == null) {
        _lastCommunityError =
            "Couldn't save your like. Check your connection and try again.";
        return false;
      }

      final idx = communityPosts.indexWhere((p) => p['id'] == postId);
      if (idx != -1) {
        final likes = (communityPosts[idx]['likes'] as num?)?.toInt() ?? 0;
        if (result && likes > 0) communityPosts[idx]['likes'] = likes - 1;
        communityPosts[idx]['liked_by_me'] = false;
      }
      await persistCache();
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error unliking post', e, stackTrace);
      _lastCommunityError =
          "Couldn't save your like. Check your connection and try again.";
      return false;
    }
  }

  Future<bool> deleteCommunityComment({
    required String postId,
    required String commentId,
  }) async {
    const failure =
        "Couldn't delete your comment. Check your connection and try again.";
    try {
      _lastCommunityError = null;
      if (!await _account.whileCurrent(
        _cloud.deleteCommunityComment(commentId),
      )) {
        _lastCommunityError = failure;
        return false;
      }
      communityComments[postId]?.removeWhere((c) => c['id'] == commentId);
      final index = communityPosts.indexWhere((post) => post['id'] == postId);
      if (index != -1) {
        final count =
            (communityPosts[index]['comment_count'] as num?)?.toInt() ?? 0;
        communityPosts[index]['comment_count'] = max(count - 1, 0);
      }
      await persistCache();
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error deleting comment', e, stackTrace);
      _lastCommunityError = failure;
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> loadCommunityComments(
    String postId,
  ) async {
    try {
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return communityComments[postId] ?? <Map<String, dynamic>>[];
      }

      final cloudComments = await _account.whileCurrent(
        _cloud.getCommunityComments(postId),
      );
      communityComments[postId] = cloudComments;
      await persistCache();
      _notify();
      return cloudComments;
    } catch (e, stackTrace) {
      _logger.error('Error loading comments', e, stackTrace);
      _lastCommunityError = "Couldn't load comments.";
      return communityComments[postId] ?? <Map<String, dynamic>>[];
    }
  }

  Future<bool> createCommunityComment({
    required String postId,
    required String content,
  }) async {
    try {
      _lastCommunityError = null;
      if (!_cloud.isEnabled) {
        _lastCommunityError =
            'Community is unavailable right now. Try again later.';
        return false;
      }

      final uid = await _account.resolveUserId();
      if (uid == null) {
        _lastCommunityError =
            'Create an account or sign in to participate in the community.';
        return false;
      }

      if (!await _account.ensureCloudUserRecord(uid)) {
        _lastCommunityError =
            "Couldn't confirm your account. Sign in again, then try again.";
        return false;
      }

      final moderation = _moderation.moderateContent(
        content,
        allowLinks: false,
        userId: uid,
      );
      if (moderation.crisisDetected) {
        _lastCommunitySupportMessage = moderation.supportMessage;
      }
      if (!moderation.isApproved) {
        _lastCommunityError =
            moderation.rejectionReason ??
            "This comment can't be posted because it doesn't follow the "
                'community rules.';
        return false;
      }

      final safeContent = (moderation.sanitizedContent ?? content).trim();
      if (safeContent.isEmpty) {
        _lastCommunityError = 'Enter a comment before you post it.';
        return false;
      }

      final sending = 'comment:$postId:$safeContent';
      final commentId = await _idForSending(sending);
      final displayName = await communityDisplayName();
      final createdAt = DateTime.now().toIso8601String();

      final publicName = await _account.whileCurrent(
        _cloud.saveCommunityComment(
          id: commentId,
          postId: postId,
          userId: uid,
          userName: displayName,
          content: safeContent,
          profileImage: _account.cloudSafeProfileImage(_account.image),
        ),
      );
      if (publicName == null) {
        _lastCommunityError =
            "Couldn't post your comment. Check your connection and try again.";
        return false;
      }

      _unconfirmedIds.remove(sending);

      final cache = communityComments.putIfAbsent(
        postId,
        () => <Map<String, dynamic>>[],
      )..removeWhere((comment) => comment['id'] == commentId);
      cache.add(<String, dynamic>{
        'id': commentId,
        'post_id': postId,
        'user_id': uid,
        'user_name': publicName,
        'profile_image': _account.cloudSafeProfileImage(_account.image),
        'content': safeContent,
        'created_at': createdAt,
      });

      final postIdx = communityPosts.indexWhere((post) => post['id'] == postId);
      if (postIdx != -1) {
        final current =
            (communityPosts[postIdx]['comment_count'] as num?)?.toInt() ?? 0;
        communityPosts[postIdx]['comment_count'] = current + 1;
      }

      await persistCache();
      await _status.markPending('Community comment synced');
      _notify();
      return true;
    } catch (e, stackTrace) {
      _logger.error('Error creating comment', e, stackTrace);
      _lastCommunityError =
          CloudBackendService.communityRejectionMessage(e) ??
          "Couldn't post your comment. Check your connection and try again.";
      return false;
    }
  }
}
