import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import 'community_comments_sheet.dart';
import 'community_feed_controller.dart';
import 'community_models.dart';
import 'community_post_actions.dart';
import 'community_widgets.dart';

/// One post of the feed, set as text on the page with no surface of its own.
class CommunityPostTile extends StatelessWidget {
  final CommunityPost post;
  final CommunityFeedController feed;

  const CommunityPostTile({super.key, required this.post, required this.feed});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final time = formatPostTime(post.createdAt);
    final topic = post.topic;
    // At large text sizes the mark leaves the row, so the name keeps the
    // width to stay on one line.
    final showMark = MediaQuery.textScalerOf(context).scale(1) <= 1.3;

    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (showMark) ...[
                AuthorMark(
                  authorId: post.authorId,
                  imagePath: post.authorImage,
                  ownImagePath: feed.singleton.image,
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      feed.isOwn(post)
                          ? '${post.authorName} (you)'
                          : post.authorName,
                      style: textTheme.titleMedium,
                    ),
                    Text(
                      topic == null ? time : '$time in $topic',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              _PostMenu(post: post, feed: feed),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            post.content,
            style: textTheme.bodyLarge?.copyWith(fontSize: 18, height: 1.45),
          ),
          const SizedBox(height: 6),
          Transform.translate(
            // Lines the first glyph up with the text above it.
            offset: const Offset(-12, 0),
            child: Wrap(
              spacing: 12,
              children: [
                _PostAction(
                  icon: post.isLiked
                      ? AppIcons.recoveryFill
                      : AppIcons.recovery,
                  label: post.likes == 0 ? 'Like' : '${post.likes}',
                  semanticLabel:
                      '${post.isLiked ? 'Unlike' : 'Like'}, '
                      '${post.likes} ${post.likes == 1 ? 'like' : 'likes'}',
                  color: post.isLiked ? colors.primary : colors.textSecondary,
                  bounce: post.isLiked,
                  onTap: () => toggleLike(context, feed, post),
                ),
                _PostAction(
                  icon: AppIcons.community,
                  label: switch (post.commentCount) {
                    0 => 'Comment',
                    1 => '1 comment',
                    final count => '$count comments',
                  },
                  color: colors.textSecondary,
                  onTap: () => showCommentsSheet(context, feed, post),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PostMenu extends StatelessWidget {
  final CommunityPost post;
  final CommunityFeedController feed;

  const _PostMenu({required this.post, required this.feed});

  @override
  Widget build(BuildContext context) {
    final error = context.colors.error;
    PopupMenuItem<VoidCallback> item(
      String label,
      VoidCallback action, {
      Color? color,
    }) => PopupMenuItem(
      value: action,
      height: AppSpace.control,
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: color),
      ),
    );

    return PopupMenuButton<VoidCallback>(
      tooltip: 'Post options',
      icon: Icon(AppIcons.more, color: context.colors.textTertiary),
      constraints: const BoxConstraints(minWidth: 220),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        item('Share', () => sharePost(context, post)),
        if (feed.isOwn(post)) ...[
          item('Edit', () => openPostComposer(context, feed, editing: post)),
          item('Delete', () => deletePost(context, feed, post), color: error),
        ] else ...[
          item('Report post', () => reportPost(context, feed, post)),
          item('Block member', () => blockAuthor(context, feed, post)),
        ],
      ],
    );
  }
}

class _PostAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final Color color;

  /// Swells the glyph once when it becomes true.
  final bool bounce;
  final VoidCallback onTap;

  const _PostAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.semanticLabel,
    this.bounce = false,
  });

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      onTap: onTap,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: color,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              switchInCurve: bounce ? Curves.easeOutBack : Curves.easeOut,
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: Icon(
                icon,
                key: ValueKey(icon),
                size: scaledIconSize(context, 24),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}
