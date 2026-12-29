import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'community_feed_controller.dart';
import 'community_filter_sheet.dart';
import 'community_models.dart';
import 'community_post_actions.dart';
import 'community_post_tile.dart';

/// The posts of the community, for a member.
class CommunityFeedView extends StatelessWidget {
  final CommunityFeedController feed;

  const CommunityFeedView({super.key, required this.feed});

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context).copyWith(top: 0);
    final gutter = padding.copyWith(bottom: 0);
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        final posts = feed.visiblePosts;
        return RefreshIndicator(
          onRefresh: () {
            HapticUtils.mediumImpact();
            return feed.refresh();
          },
          // Starts the indicator below the floating bars.
          edgeOffset: MediaQuery.paddingOf(context).top + kSegmentedTabsHeight,
          child: CustomScrollView(
            key: const PageStorageKey('community-feed-scroll'),
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              const FloatingTabsInset(),
              SliverPadding(
                padding: gutter,
                sliver: SliverToBoxAdapter(child: _FeedHeader(feed: feed)),
              ),
              if (posts.isEmpty)
                SliverPadding(
                  padding: padding,
                  sliver: SliverToBoxAdapter(child: _EmptyFeed(feed: feed)),
                )
              else ...[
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
                        ? Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: ModernButton(
                              text: 'Show older posts',
                              isOutlined: true,
                              isLoading: feed.isLoadingOlder,
                              onPressed: feed.loadOlder,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ],
            ],
          ),
        );
      },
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
    final filters = [
      if (feed.query.trim().isNotEmpty) '“${feed.query.trim()}”',
      ?feed.topic,
      if (feed.onlyMine) 'my posts',
      if (feed.sort != FeedSort.newest) feed.sort.label.toLowerCase(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ModernButton(
                text: 'Write a post',
                icon: AppIcons.edit,
                onPressed: () => openPostComposer(context, feed),
              ),
            ),
            const SizedBox(width: 12),
            GlassIconButton(
              icon: AppIcons.search,
              tooltip: 'Search and filter',
              size: AppSpace.control,
              onPressed: () => showFeedFilterSheet(context, feed),
            ),
          ],
        ),
        if (filters.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Showing ${filters.join(', ')}',
                    style: textTheme.bodyMedium,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    HapticUtils.selectionClick();
                    feed
                      ..clearFilters()
                      ..sortBy(FeedSort.newest);
                  },
                  child: const Text('Reset'),
                ),
              ],
            ),
          ),
        if (feed.loadError != null && feed.hasPosts)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(AppIcons.cloudOff, size: 22, color: colors.warning),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'These are saved posts. The feed could not refresh.',
                      style: textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: feed.refresh,
                    child: const Text('Try again'),
                  ),
                ],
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
    if (feed.isLoading && !feed.hasPosts) return const _FeedSkeleton();

    final (title, message, action) = switch (feed) {
      _ when feed.hasPosts => (
        'No posts match',
        'Try another word or topic.',
        ('Show all posts', feed.clearFilters),
      ),
      _ when feed.loadError != null => (
        'The feed could not load',
        'Check your connection and try again.',
        ('Try again', feed.refresh),
      ),
      _ => (
        'Start the conversation',
        'No one has posted yet. Ask a question, or share what helped you '
            'today.',
        null,
      ),
    };
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: textTheme.headlineSmall),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: textTheme.bodyLarge?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          if (action case (final label, final onPressed)) ...[
            const SizedBox(height: 24),
            ModernButton(text: label, isOutlined: true, onPressed: onPressed),
          ],
        ],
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
