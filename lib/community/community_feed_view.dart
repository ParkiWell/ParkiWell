import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'community_feed_controller.dart';
import 'community_filter_sheet.dart';
import 'community_models.dart';
import 'community_post_actions.dart';
import 'community_post_tile.dart';
import 'community_widgets.dart';

/// The two views of the Community tab for a member.
const List<String> communityTabs = ['Feed', 'Resources'];

/// The posts of the community, for a member.
class CommunityFeedView extends StatefulWidget {
  final CommunityFeedController feed;

  const CommunityFeedView({super.key, required this.feed});

  @override
  State<CommunityFeedView> createState() => _CommunityFeedViewState();
}

class _CommunityFeedViewState extends State<CommunityFeedView> {
  final _header = GlobalKey();

  /// Set after each layout, because the header grows with its filters and with
  /// the text size.
  double _headerHeight = 0;

  void _measureHeader(Duration _) {
    final height = _header.currentContext?.size?.height;
    if (!mounted || height == null || height == _headerHeight) return;
    setState(() => _headerHeight = height);
  }

  Future<void> _refresh() async {
    HapticUtils.mediumImpact();
    final refresh = widget.feed.refresh();
    // The outline of the posts shows the progress of an empty feed.
    if (widget.feed.hasPosts) await refresh;
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.feed;
    final padding = pagePadding(context).copyWith(top: 0);
    final gutter = padding.copyWith(bottom: 0);
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        final posts = feed.visiblePosts;
        WidgetsBinding.instance.addPostFrameCallback(_measureHeader);
        return RefreshIndicator(
          onRefresh: _refresh,
          // Starts the indicator below the header, so it covers no action. A
          // tall header must not push it off the screen.
          edgeOffset: math.min(
            FloatingTabsInset.heightOf(context) + _headerHeight,
            MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: PageScroll.slivers(
            key: const PageStorageKey('community-feed-scroll'),
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              const FloatingTabsInset(),
              SliverPadding(
                padding: gutter,
                sliver: SliverToBoxAdapter(
                  child: KeyedSubtree(
                    key: _header,
                    child: _FeedHeader(feed: feed),
                  ),
                ),
              ),
              if (posts.isEmpty)
                SliverPadding(
                  padding: gutter,
                  sliver: SliverToBoxAdapter(child: _EmptyFeed(feed: feed)),
                )
              else
                SliverPadding(
                  padding: gutter,
                  sliver: SliverList.separated(
                    itemCount: posts.length,
                    separatorBuilder: (context, _) =>
                        Divider(height: 1, color: context.colors.divider),
                    itemBuilder: (context, index) => CommunityPostTile(
                      key: ValueKey(posts[index].id),
                      post: posts[index],
                      feed: feed,
                    ),
                  ),
                ),
              SliverPadding(
                padding: padding,
                sliver: SliverToBoxAdapter(
                  child: feed.hasMore
                      ? _LoadMore(feed: feed)
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Loads the next page, and says so when that failed.
class _LoadMore extends StatelessWidget {
  final CommunityFeedController feed;

  const _LoadMore({required this.feed});

  @override
  Widget build(BuildContext context) {
    final error = feed.olderError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 20),
        if (error != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              feed.isOnline ? error : "You're offline. $error",
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: AppSpace.s3),
        ],
        ModernButton(
          text: error != null
              ? 'Try again'
              : feed.sort == FeedSort.oldest || feed.hidesPosts
              ? 'View more posts'
              : 'View older posts',
          isOutlined: true,
          isLoading: feed.isLoadingOlder,
          onPressed: feed.loadOlder,
        ),
      ],
    );
  }
}

/// The compose action, the way to search, and the state of the feed.
class _FeedHeader extends StatelessWidget {
  final CommunityFeedController feed;

  const _FeedHeader({required this.feed});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final draft = feed.draft;
    // What is set, with the action that takes it away.
    final filters = <(String, VoidCallback)>[
      if (feed.query.trim() case final query when query.isNotEmpty)
        ('"$query"', () => feed.search('')),
      if (feed.topic case final topic?)
        (topicLabel(topic), () => feed.filterByTopic(null)),
      if (feed.onlyMine) ('My posts', () => feed.showOnlyMine(false)),
      if (feed.sort != FeedSort.newest)
        (feed.sort.label, () => feed.sortBy(FeedSort.newest)),
    ];

    // The orders by likes and comments compare only what is loaded.
    final note = feed.isSearching
        ? (feed.visiblePosts.isEmpty ? null : 'Searching all posts…')
        : feed.searchedLoadedOnly && feed.visiblePosts.isNotEmpty
        ? feed.isOnline
              ? "Couldn't search all posts. Showing matches from the posts "
                    'that are already loaded.'
              : "You're offline. Showing matches from saved posts only."
        : feed.hasMore &&
              (feed.sort == FeedSort.mostLiked ||
                  feed.sort == FeedSort.mostDiscussed)
        ? 'This order covers the posts loaded so far.'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ModernButton(
                text: draft.isEmpty ? 'Write a post' : 'Continue your draft',
                icon: AppIcons.edit,
                onPressed: () => openPostComposer(context, feed),
              ),
            ),
            const SizedBox(width: AppSpace.s3),
            GlassIconButton(
              icon: AppIcons.search,
              tooltip: 'Search and filter',
              size: AppSpace.control,
              onPressed: () => showFeedFilterSheet(context, feed),
            ),
          ],
        ),
        if (draft.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s2),
            child: Text(
              'Draft: $draft',
              maxLines: usesLargeText(context) ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodyMedium,
            ),
          ),
        if (filters.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s4),
            child: Wrap(
              spacing: AppSpace.s2,
              runSpacing: AppSpace.s2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final (label, onRemove) in filters)
                  FilterPill(label: label, onRemove: onRemove),
                if (filters.length > 1)
                  TextActionButton(
                    text: 'Clear filters',
                    onPressed: () => feed
                      ..clearFilters()
                      ..sortBy(FeedSort.newest),
                  ),
              ],
            ),
          ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s2),
            child: Semantics(
              liveRegion: true,
              child: Text(note, style: textTheme.bodyMedium),
            ),
          ),
        if (feed.loadError != null && feed.hasPosts && !feed.hidesPosts)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s4),
            child: AdaptiveRow(
              trailing: TextActionButton(
                text: 'Try again',
                onPressed: feed.refresh,
              ),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      AppIcons.cloudOff,
                      size: scaledIconSize(context, 22),
                      color: colors.warning,
                    ),
                    const SizedBox(width: AppSpace.s2),
                    Expanded(
                      child: Text(
                        feed.isOnline
                            ? "Couldn't refresh the feed. Showing saved posts."
                            : "You're offline. Showing saved posts.",
                        style: textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// What the feed shows with no post to list: loading, failed, filtered to
/// nothing, or new.
class _EmptyFeed extends StatelessWidget {
  final CommunityFeedController feed;

  const _EmptyFeed({required this.feed});

  @override
  Widget build(BuildContext context) {
    if (feed.isSearching || feed.isLoading && !feed.hasPosts) {
      return const _FeedSkeleton();
    }

    final (title, message, action) = switch (feed) {
      _ when feed.searchedLoadedOnly && !feed.isOnline => (
        "You're offline",
        'None of the saved posts match. Connect to the internet to search all '
            'posts.',
        ('Try again', feed.refresh),
      ),
      _ when feed.searchedLoadedOnly => (
        "Couldn't search posts",
        'None of the loaded posts match, but others might. Try again.',
        ('Try again', feed.refresh),
      ),
      // Every post of this page is from a blocked member.
      _ when feed.hasMore => (
        'No posts to show here',
        'The posts on this page are from members you blocked.',
        null,
      ),
      _ when feed.hidesPosts => (
        'No matching posts',
        'Try a different search or topic.',
        ('Clear filters', feed.clearFilters),
      ),
      _ when feed.loadError != null && !feed.isOnline => (
        "You're offline",
        'Connect to the internet to load posts.',
        ('Try again', feed.refresh),
      ),
      _ when feed.loadError != null => (
        "Couldn't load posts",
        'Check your connection and try again.',
        ('Try again', feed.refresh),
      ),
      _ => (
        'No posts yet',
        'Ask a question or share an experience with the community.',
        null,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s6),
      child: Semantics(
        liveRegion: true,
        child: EmptyState(
          title: title,
          body: message,
          actionLabel: action?.$1,
          onAction: action?.$2,
          isPrimary: false,
        ),
      ),
    );
  }
}

/// The shape of three posts while the first load runs.
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = context.colors.surfaceVariant.blend(
      context.colors.primary,
      0.06,
    );
    Widget bar(double widthFactor, double height) => FractionallySizedBox(
      widthFactor: widthFactor,
      alignment: Alignment.centerLeft,
      child: Container(
        height: height,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(height / 2),
        ),
      ),
    );
    return Semantics(
      label: 'Loading posts',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < 3; i++) ...[
            const SizedBox(height: 28),
            Row(
              children: [
                CircleAvatar(radius: 20, backgroundColor: color),
                const SizedBox(width: 14),
                Expanded(child: bar(0.5, 16)),
              ],
            ),
            const SizedBox(height: 12),
            bar(1, 14),
            bar(0.9, 14),
            bar(0.6, 14),
          ],
        ],
      ),
    );
  }
}
