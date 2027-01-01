import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart' show TextActionButton;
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
    final topic = post.topic;
    // Large text needs the width of the mark.
    final showMark = !usesLargeText(context);

    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s6, bottom: AppSpace.s3),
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
                const SizedBox(width: AppSpace.s3),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MemberName(
                      post.authorName,
                      suffix: feed.isOwn(post) ? '(you)' : null,
                    ),
                    FactsLine([
                      (null, formatPostTime(post.createdAt)),
                      if (topic != null && topic.isNotEmpty)
                        (AppIcons.topic, topicLabel(topic)),
                    ], style: textTheme.bodySmall),
                  ],
                ),
              ),
              _PostMenu(post: post, feed: feed),
            ],
          ),
          const SizedBox(height: AppSpace.s3),
          Text(post.content, style: textTheme.bodyLarge),
          const SizedBox(height: AppSpace.s2),
          if (feed.isOwn(post) && feed.hasEditDraft(post))
            AdaptiveRow(
              stackedGap: 0,
              trailing: TextActionButton(
                text: 'Continue editing',
                onPressed: () => openPostComposer(context, feed, editing: post),
              ),
              child: Text(
                "Your latest changes haven't been published.",
                style: textTheme.bodyMedium,
              ),
            ),
          Transform.translate(
            // Lines the first glyph up with the text above it.
            offset: const Offset(-12, 0),
            child: Wrap(
              spacing: AppSpace.s2,
              children: [
                _PostAction(
                  icon: AppIcons.community,
                  label: switch (post.commentCount) {
                    0 => 'Comment',
                    1 => '1 comment',
                    final count => '$count comments',
                  },
                  note: feed.hasCommentDraft(post) ? 'Draft' : null,
                  color: colors.textSecondary,
                  onTap: () => showCommentsSheet(context, feed, post),
                ),
                _PostAction(
                  icon: post.isLiked ? AppIcons.likeFill : AppIcons.like,
                  label: switch (post.likes) {
                    0 => 'Like',
                    1 => '1 like',
                    final count => '$count likes',
                  },
                  semanticLabel:
                      '${post.isLiked ? 'Unlike' : 'Like'}, '
                      '${counted(post.likes, 'like')}',
                  color: post.isLiked ? colors.primary : colors.textSecondary,
                  bounce: post.isLiked,
                  isQuiet: true,
                  onTap: () => toggleLike(context, feed, post),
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
      padding: AppSpace.menuItem,
      value: action,
      height: AppSpace.control,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: color),
        ),
      ),
    );

    return PopupMenuButton<VoidCallback>(
      tooltip: 'Post options',
      icon: Icon(
        AppIcons.more,
        size: scaledIconSize(context, 24),
        color: context.colors.textSecondary,
      ),
      constraints: const BoxConstraints(minWidth: 220),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        item('Share post', () => sharePost(context, post)),
        if (feed.isOwn(post)) ...[
          item(
            'Edit post',
            () => openPostComposer(context, feed, editing: post),
          ),
          item(
            'Delete post',
            () => deletePost(context, feed, post),
            color: error,
          ),
        ] else ...[
          item('Report post', () => reportPost(context, feed, post)),
          item(
            'Block member',
            () => blockMember(
              context,
              feed,
              id: post.authorId,
              name: post.authorName,
            ),
          ),
        ],
      ],
    );
  }
}

class _PostAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? semanticLabel;

  /// Goes after the label, as in "2 comments · Draft".
  final String? note;
  final Color color;

  /// Swells the glyph once when it becomes true.
  final bool bounce;

  /// Sets the label in plain secondary text, whatever the color of the glyph.
  final bool isQuiet;
  final VoidCallback onTap;

  const _PostAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.semanticLabel,
    this.note,
    this.bounce = false,
    this.isQuiet = false,
  });

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: [semanticLabel ?? label, ?note].join(', '),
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
            Flexible(
              child: WholeWordText(
                [label, ?note].join(', '),
                style: isQuiet
                    ? Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.colors.textSecondary,
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
